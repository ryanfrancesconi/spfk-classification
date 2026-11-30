// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreML
import Foundation
import SPFKBase
import SPFKSearch

/// Embeds described phrases with a model's text half, read from a model folder, in the vector
/// space of the model's image half.
///
/// The model and the tokenizer's vocabulary are loaded on the first call and held until
/// ``release()``. Calls may overlap.
public actor TextEmbedder: SimilarityTextEncoder {
    public nonisolated let model: TextEmbeddingModel
    public nonisolated let folder: URL
    private let computeUnits: MLComputeUnits
    private var loading: Task<Loaded, Error>?

    public nonisolated var id: SimilarityProviderID { model.id }

    /// Whether the model is held, or on its way to being.
    public var isLoaded: Bool { loading != nil }

    /// The text half runs on the CPU unless told otherwise: it does not compile for the Neural
    /// Engine, and on the GPU it loads several times slower and holds its weights a second time.
    public init(model: TextEmbeddingModel = .siglip2, folder: URL, computeUnits: MLComputeUnits = .cpuOnly) {
        self.model = model
        self.folder = folder
        self.computeUnits = computeUnits
    }

    /// `text`'s vector. Empty text has one too, the model's for no words.
    public func encode(_ text: String) async throws -> SimilarityVector {
        let loaded = try await loadedModel()
        let ids = model.inputIDs(for: text, tokenizer: loaded.tokenizer)

        let input = try MLMultiArray(shape: [1, NSNumber(value: model.contextLength)], dataType: .int32)
        input.withUnsafeMutableBytes { pointer, _ in
            _ = pointer.bindMemory(to: Int32.self).update(fromContentsOf: ids)
        }
        let provider = try MLDictionaryFeatureProvider(dictionary: [model.inputName: MLFeatureValue(multiArray: input)])

        try Task.checkCancellation()
        let output = try await loaded.model.prediction(from: provider)

        guard let array = output.featureValue(for: model.outputName)?.multiArrayValue, array.count == model.dimension else {
            throw TextEmbeddingError.unexpectedOutput
        }

        do {
            return try SimilarityVector(ImageEmbeddingInput.floats(of: array))
        } catch is ImageEmbeddingError {
            throw TextEmbeddingError.unexpectedOutput
        }
    }

    /// Compiles and loads the model and reads the vocabulary now, rather than on the first phrase.
    public func load() async throws {
        _ = try await loadedModel()
    }

    /// Drops the model and the vocabulary. The next phrase loads them again; one being encoded finishes.
    public func release() {
        loading = nil
    }

    private func loadedModel() async throws -> Loaded {
        if let loading { return try await loading.value }

        guard model.isInstalled(in: folder) else { throw TextEmbeddingError.modelNotInstalled(folder) }

        let package = model.packageURL(in: folder)
        let tokenizerURL = model.tokenizerURL(in: folder)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits

        let task = Task {
            async let tokenizer = Self.tokenizer(at: tokenizerURL)
            let loaded = try await LoadedModel.load(package: package, configuration: configuration)
            return try await Loaded(model: loaded, tokenizer: tokenizer)
        }
        loading = task

        do {
            return try await task.value
        } catch {
            if loading == task { loading = nil }
            throw error
        }
    }

    /// Off the actor, since reading the vocabulary is a fraction of a second of synchronous work.
    private nonisolated static func tokenizer(at url: URL) async throws -> GemmaTokenizer {
        try GemmaTokenizer(contentsOf: url)
    }
}

private struct Loaded: Sendable {
    let model: LoadedModel
    let tokenizer: GemmaTokenizer
}
