// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The Swift tokenizer and CLAP's converted text half reproduce PyTorch's text vectors.
@Suite(.tags(.file), .serialized, .enabled(if: CLAPTextFixture.isInstalled, "no CLAP text model installed"))
final class CLAPTextEmbedderTests {
    @Test func phrasesMatchReferenceVectors() async throws {
        let vectors = CLAPTextFixture.shared.vectors
        #expect(vectors.count == 10)

        for reference in vectors {
            let vector = try await CLAPTextFixture.embedder.encode(reference.text)
            let cosine = SimilarityModelFixture.cosine(vector.values, reference.values)
            #expect(cosine >= 0.99, "\(reference.text): cosine \(cosine)")
        }
    }

    @Test func vectorIsUnitLengthInTheAudioModelsSpace() async throws {
        let vector = try await CLAPTextFixture.embedder.encode("dog barking")

        #expect(CLAPTextFixture.embedder.id == AudioEmbeddingModel.clap.id)
        #expect(vector.dimension == AudioEmbeddingModel.clap.dimension)
        let length = vector.values.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
        #expect(abs(length - 1) < 1e-4)
    }

    @Test func releaseDropsTheModelAndTheNextEncodeReloads() async throws {
        let embedder = TextEmbedder(model: .clap, folder: CLAPAudioFixture.folder)
        let before = try await embedder.encode("heavy rain")
        #expect(await embedder.isLoaded)

        await embedder.release()
        #expect(await !embedder.isLoaded)

        let after = try await embedder.encode("heavy rain")
        #expect(SimilarityModelFixture.cosine(before.values, after.values) > 0.9999)
    }
}

@Suite(.tags(.file))
final class CLAPTextEmbedderFailureTests: BinTestCase {
    @Test func packageWithoutTokenizerIsNotInstalled() async throws {
        let model = TextEmbeddingModel.clap
        try FileManager.default.createDirectory(at: model.packageURL(in: bin), withIntermediateDirectories: true)
        #expect(!model.isInstalled(in: bin))

        await #expect(throws: TextEmbeddingError.self) {
            _ = try await TextEmbedder(model: model, folder: bin).encode("a dog")
        }
    }
}
