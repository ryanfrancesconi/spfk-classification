// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreML
import Foundation
import SPFKAudioBase
import SPFKBase
import SPFKSearch

/// Embeds sound with an audio model read from a model folder, for similarity search.
///
/// The model is compiled and loaded on the first call and held until ``release()``. Calls may
/// overlap: only the loading is serialized.
public actor AudioEmbedder {
    public nonisolated let model: AudioEmbeddingModel
    public nonisolated let folder: URL
    private let computeUnits: MLComputeUnits
    private var loading: Task<Loaded, Error>?

    /// Whether the model is held, or on its way to being.
    public var isLoaded: Bool { loading != nil }

    /// The audio half runs on the Neural Engine unless told otherwise: a prediction there costs
    /// a fraction of the processor time it does on the CPU alone, which matters beside audio
    /// playback. The first load in an app takes several seconds while the system prepares the
    /// model for it; a Mac without a Neural Engine uses the CPU.
    public init(model: AudioEmbeddingModel = .clap, folder: URL, computeUnits: MLComputeUnits = .cpuAndNeuralEngine) {
        self.model = model
        self.folder = folder
        self.computeUnits = computeUnits
    }

    /// The vector of one excerpt: mono `samples` at the model's rate, of any length.
    public nonisolated func vector(forSamples samples: [Float]) async throws -> SimilarityVector {
        guard samples.isEmpty == false else { throw AudioEmbeddingError.noSamples }

        let loaded = try await loadedModel()
        let spectrogram = try loaded.analyzer.spectrogram(of: model.window(of: samples))

        return try await Self.vector(forSpectrogram: spectrogram, model: model, loaded: loaded.model)
    }

    /// The normalized mean of the excerpts' vectors, a file's vector.
    public nonisolated func vector(forExcerpts excerpts: [[Float]]) async throws -> SimilarityVector {
        var vectors: [SimilarityVector] = []
        for excerpt in excerpts {
            try await vectors.append(vector(forSamples: excerpt))
        }

        guard vectors.isEmpty == false else { throw AudioEmbeddingError.noSamples }
        return try SimilarityVector(averaging: vectors)
    }

    /// The vector of an input already in the model's shape, frames by bands.
    nonisolated func vector(forSpectrogram spectrogram: Spectrogram) async throws -> SimilarityVector {
        try await Self.vector(forSpectrogram: spectrogram, model: model, loaded: loadedModel().model)
    }

    /// Compiles and loads the model now, rather than on the first vector.
    public func load() async throws {
        _ = try await loadedModel()
    }

    /// Drops the model. The next vector loads it again; one being computed finishes.
    public func release() {
        loading = nil
    }

    private static func vector(
        forSpectrogram spectrogram: Spectrogram,
        model: AudioEmbeddingModel,
        loaded: LoadedModel
    ) async throws -> SimilarityVector {
        do {
            let input = try ImageEmbeddingInput.multiArray(spectrogram.values, shape: [1, 1, spectrogram.frameCount, spectrogram.bandCount])
            let provider = try MLDictionaryFeatureProvider(dictionary: [model.inputName: MLFeatureValue(multiArray: input)])

            try Task.checkCancellation()
            let output = try await loaded.prediction(from: provider)

            guard let array = output.featureValue(for: model.outputName)?.multiArrayValue, array.count == model.dimension else {
                throw AudioEmbeddingError.unexpectedOutput
            }
            return try SimilarityVector(ImageEmbeddingInput.floats(of: array))
        } catch is ImageEmbeddingError {
            throw AudioEmbeddingError.unexpectedOutput
        }
    }

    private func loadedModel() async throws -> Loaded {
        if let loading { return try await value(of: loading) }

        guard model.isInstalled(in: folder) else { throw AudioEmbeddingError.modelNotInstalled(folder) }

        let package = model.packageURL(in: folder)
        let spectrogram = model.spectrogram
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits

        let task = Task {
            let analyzer = try SpectrogramAnalyzer(configuration: spectrogram)
            return try await Loaded(model: LoadedModel.load(package: package, configuration: configuration), analyzer: analyzer)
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
}

private struct Loaded: Sendable {
    let model: LoadedModel
    let analyzer: SpectrogramAnalyzer
}
