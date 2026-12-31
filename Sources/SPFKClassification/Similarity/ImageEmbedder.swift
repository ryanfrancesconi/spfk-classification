// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreGraphics
import CoreML
import Foundation
import SPFKBase
import SPFKSearch

/// Embeds pictures with an image model read from a model folder, for similarity search.
///
/// The model is compiled and loaded on the first call and held after it. Calls may overlap, and
/// only the model's loading is on the actor.
public actor ImageEmbedder {
    public nonisolated let model: ImageEmbeddingModel
    public nonisolated let folder: URL
    private let computeUnits: MLComputeUnits
    private var loading: Task<LoadedModel, Error>?

    public init(model: ImageEmbeddingModel = .siglip2, folder: URL, computeUnits: MLComputeUnits = .all) {
        self.model = model
        self.folder = folder
        self.computeUnits = computeUnits
    }

    /// `image`'s vector.
    @concurrent
    public nonisolated func vector(for image: CGImage) async throws -> SimilarityVector {
        var trace = PhaseTrace("SIMILARITYTRACE")
        let values = try ImageEmbeddingInput.tensorValues(of: image, for: model)
        trace.mark("tensor")
        let vector = try await vector(forTensor: values)
        trace.mark("predicted")
        return vector
    }

    /// The vector of an input already normalized to `model`'s tensor, planar and red first.
    @concurrent
    nonisolated func vector(forTensor values: [Float]) async throws -> SimilarityVector {
        let input = try ImageEmbeddingInput.multiArray(values, for: model)
        let provider = try MLDictionaryFeatureProvider(dictionary: [model.inputName: MLFeatureValue(multiArray: input)])
        let loaded = try await loadedModel()

        try Task.checkCancellation()
        let output = try await loaded.prediction(from: provider)

        guard let array = output.featureValue(for: model.outputName)?.multiArrayValue else {
            throw ImageEmbeddingError.unexpectedOutput
        }
        let floats = try ImageEmbeddingInput.floats(of: array)
        guard floats.count == model.dimension else { throw ImageEmbeddingError.unexpectedOutput }

        return try SimilarityVector(floats)
    }

    /// Compiles and loads the model now, rather than on the first vector.
    public func load() async throws {
        _ = try await loadedModel()
    }

    private func loadedModel() async throws -> LoadedModel {
        if let loading { return try await value(of: loading) }

        let package = model.packageURL(in: folder)
        guard model.isInstalled(in: folder) else { throw ImageEmbeddingError.modelNotInstalled(folder) }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits

        let task = Task { try await LoadedModel.load(package: package, configuration: configuration) }
        loading = task

        return try await value(of: task)
    }

    /// A cancelled caller leaves at once and the load runs on, since Core ML cannot end one early
    /// and it can take minutes. A failed load is dropped, so the next call tries again.
    private func value(of task: Task<LoadedModel, Error>) async throws -> LoadedModel {
        do {
            return try await task.valueUnlessCancelled()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if loading == task { loading = nil }
            throw error
        }
    }
}

/// `MLModel` is not marked `Sendable`, but its async prediction is thread safe and may run concurrently on one
/// instance (WWDC23 "Improve Core ML integration with async prediction",
/// https://developer.apple.com/videos/play/wwdc2023/10049/). The synchronous prediction is not: call only the async one.
struct LoadedModel: @unchecked Sendable {
    let model: MLModel

    static func load(package: URL, configuration: MLModelConfiguration) async throws -> LoadedModel {
        var trace = PhaseTrace("MODELTRACE")
        let compiled = try await CoreMLModelCompiler.compiledModel(for: package)
        trace.mark("compiled \(package.lastPathComponent)")

        do {
            let loaded = try await LoadedModel(model: MLModel.load(contentsOf: compiled, configuration: configuration))
            trace.mark("loaded \(package.lastPathComponent)")
            return loaded
        } catch {
            Log.error("Couldn't load \(compiled.lastPathComponent), compiling it again: \(error)")
            let recompiled = try await CoreMLModelCompiler.recompiledModel(for: package)
            return try await LoadedModel(model: MLModel.load(contentsOf: recompiled, configuration: configuration))
        }
    }

    func prediction(from provider: MLFeatureProvider) async throws -> MLFeatureProvider {
        try await model.prediction(from: provider)
    }
}
