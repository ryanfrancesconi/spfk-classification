// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreML
import Foundation
import SPFKBase
import SPFKSearch

/// Embeds described phrases with a model's text half, read from a model folder, in the vector
/// space of the model's media half.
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

    /// Runs on the model's own ``TextEmbeddingModel/computeUnits`` unless told otherwise.
    public init(model: TextEmbeddingModel, folder: URL, computeUnits: MLComputeUnits? = nil) {
        self.model = model
        self.folder = folder
        self.computeUnits = computeUnits ?? model.computeUnits
    }

    /// `text`'s vector. Empty text has one too, the model's for no words.
    public func encode(_ text: String) async throws -> SimilarityVector {
        let loaded = try await loadedModel()
        let tokens = model.tokenIDs(for: text, tokenizer: loaded.tokenizer)

        var features = try [model.inputName: Self.feature(model.padded(tokens))]
        if let maskName = model.attentionMaskName {
            let mask = [Int32](repeating: 1, count: tokens.count) + [Int32](repeating: 0, count: model.contextLength - tokens.count)
            features[maskName] = try Self.feature(mask)
        }
        let provider = try MLDictionaryFeatureProvider(dictionary: features)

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
        if let loading { return try await value(of: loading) }

        guard model.isInstalled(in: folder) else { throw TextEmbeddingError.modelNotInstalled(folder) }

        let model = model, folder = folder
        let package = model.packageURL(in: folder)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits

        let task = Task {
            async let tokenizer = Self.tokenizer(of: model, in: folder)
            let loaded = try await LoadedModel.load(package: package, configuration: configuration)
            return try await Loaded(model: loaded, tokenizer: tokenizer)
        }
        loading = task

        return try await value(of: task)
    }

    /// A cancelled caller leaves at once and the load runs on, since Core ML cannot end one early
    /// and it can take minutes. A failed load is dropped, so the next call tries again.
    private func value(of task: Task<Loaded, Error>) async throws -> Loaded {
        do {
            return try await task.valueUnlessCancelled()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if loading == task { loading = nil }
            throw error
        }
    }

    /// Off the actor, since reading the vocabulary is a fraction of a second of synchronous work.
    private nonisolated static func tokenizer(of model: TextEmbeddingModel, in folder: URL) async throws -> any TextTokenizer {
        try model.loadTokenizer(in: folder)
    }

    private static func feature(_ values: [Int32]) throws -> MLFeatureValue {
        let array = try MLMultiArray(shape: [1, NSNumber(value: values.count)], dataType: .int32)
        array.withUnsafeMutableBytes { pointer, _ in
            _ = pointer.bindMemory(to: Int32.self).update(fromContentsOf: values)
        }
        return MLFeatureValue(multiArray: array)
    }
}

private struct Loaded: Sendable {
    let model: LoadedModel
    let tokenizer: any TextTokenizer
}
