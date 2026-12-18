// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The Swift tokenizer and the converted text half reproduce PyTorch's text vectors.
@Suite(.tags(.file), .serialized, .enabled(if: SigLIP2TextFixture.isInstalled, "no SigLIP 2 text model installed"))
final class TextEmbedderTests {
    @Test func phrasesMatchReferenceVectors() async throws {
        let vectors = SigLIP2TextFixture.shared.vectors
        #expect(vectors.count == 10)

        for reference in vectors {
            let vector = try await SigLIP2TextFixture.embedder.encode(reference.text)
            let cosine = SimilarityModelFixture.cosine(vector.values, reference.values)
            #expect(cosine >= 0.99, "\(reference.text): cosine \(cosine)")
        }
    }

    @Test func vectorIsUnitLengthInTheImageModelsSpace() async throws {
        let vector = try await SigLIP2TextFixture.embedder.encode("a dog in the snow")

        #expect(SigLIP2TextFixture.embedder.id == ImageEmbeddingModel.siglip2.id)
        #expect(vector.dimension == ImageEmbeddingModel.siglip2.dimension)
        let length = vector.values.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
        #expect(abs(length - 1) < 1e-4)
    }

    /// A phrase lands nearer its own picture than an unrelated one.
    @Test func phraseRanksItsPictureFirst() async throws {
        let bird = try await SimilarityModelFixture.embedder.vector(for: SimilarityModelFixture.fullDecode(TestBundleResources.shared.songbird))
        let shark = try await SimilarityModelFixture.embedder.vector(for: SimilarityModelFixture.fullDecode(TestBundleResources.shared.sharksandwich))
        let phrase = try await SigLIP2TextFixture.embedder.encode("a small bird")

        #expect(SimilarityModelFixture.cosine(phrase.values, bird.values) > SimilarityModelFixture.cosine(phrase.values, shark.values))
    }

    @Test func releaseDropsTheModelAndTheNextEncodeReloads() async throws {
        let embedder = TextEmbedder(model: .siglip2, folder: SimilarityModelFixture.folder)
        #expect(await !embedder.isLoaded)

        let before = try await embedder.encode("sunset over the ocean")
        #expect(await embedder.isLoaded)

        await embedder.release()
        #expect(await !embedder.isLoaded)

        let after = try await embedder.encode("sunset over the ocean")
        #expect(await embedder.isLoaded)
        #expect(SimilarityModelFixture.cosine(before.values, after.values) > 0.9999)
    }

    @Test func concurrentEncodesEqualSerialOnes() async throws {
        let phrases = SigLIP2TextFixture.shared.vectors.map(\.text)
        var serial: [SimilarityVector] = []
        for phrase in phrases {
            try await serial.append(SigLIP2TextFixture.embedder.encode(phrase))
        }

        let concurrent = try await withThrowingTaskGroup(of: (Int, SimilarityVector).self) { group in
            for (index, phrase) in phrases.enumerated() {
                group.addTask { try await (index, SigLIP2TextFixture.embedder.encode(phrase)) }
            }
            return try await group.reduce(into: [Int: SimilarityVector]()) { $0[$1.0] = $1.1 }
        }

        #expect(concurrent.count == phrases.count)
        for (index, vector) in concurrent {
            #expect(SimilarityModelFixture.cosine(vector.values, serial[index].values) > 0.9999, "phrase \(index)")
        }
    }
}

extension SigLIP2TextFixture {
    /// One encoder for the run, so the model loads once.
    static let embedder = TextEmbedder(model: .siglip2, folder: SimilarityModelFixture.folder)
}

@Suite(.tags(.file))
final class TextEmbedderFailureTests: BinTestCase {
    @Test func missingModelThrows() async {
        let embedder = TextEmbedder(model: .siglip2, folder: bin)

        await #expect(throws: TextEmbeddingError.self) {
            _ = try await embedder.encode("a dog")
        }
        #expect(await !embedder.isLoaded)
    }

    @Test func packageWithoutTokenizerIsNotInstalled() throws {
        let model = TextEmbeddingModel.siglip2
        try FileManager.default.createDirectory(at: model.packageURL(in: bin), withIntermediateDirectories: true)
        #expect(!model.isInstalled(in: bin))

        try Data("{}".utf8).write(to: model.tokenizerURL(in: bin))
        #expect(model.isInstalled(in: bin))
    }
}
