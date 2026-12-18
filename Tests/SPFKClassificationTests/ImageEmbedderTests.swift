// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreGraphics
import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The Swift preprocessing and the converted model reproduce PyTorch's vectors.
@Suite(.tags(.file), .serialized, .enabled(if: SimilarityModelFixture.isInstalled, "no SigLIP 2 model installed"))
final class ImageEmbedderTests {
    @Test(arguments: SimilarityModelFixture.stills)
    func fullDecodeMatchesReference(still: SimilarityModelFixture.Still) async throws {
        let image = try SimilarityModelFixture.fullDecode(still.url)
        let vector = try await SimilarityModelFixture.embedder.vector(for: image)

        let cosine = SimilarityModelFixture.cosine(vector.values, still.reference)
        #expect(cosine >= 0.99, "cosine \(cosine)")
    }

    @Test(arguments: SimilarityModelFixture.stillsWithoutEmbeddedThumbnails)
    func productionDecodeMatchesReference(still: SimilarityModelFixture.Still) async throws {
        let image = try SimilarityModelFixture.productionDecode(still.url)
        let vector = try await SimilarityModelFixture.embedder.vector(for: image)

        let cosine = SimilarityModelFixture.cosine(vector.values, still.reference)
        #expect(cosine >= 0.99, "cosine \(cosine) from \(image.width) x \(image.height)")
    }

    @Test func vectorIsUnitLengthAtTheModelsDimension() async throws {
        let image = try SimilarityModelFixture.fullDecode(TestBundleResources.shared.songbird)
        let vector = try await SimilarityModelFixture.embedder.vector(for: image)

        #expect(vector.dimension == ImageEmbeddingModel.siglip2.dimension)
        let length = vector.values.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
        #expect(abs(length - 1) < 1e-4)
    }

    @Test(arguments: [TestBundleResources.shared.sample_mov, TestBundleResources.shared.sample_mkv])
    func videoYieldsOneVector(url: URL) async throws {
        let vector = try await SimilarityModelFixture.embedder.videoVector(url: url, maximumPixelSize: 512)

        #expect(vector.dimension == ImageEmbeddingModel.siglip2.dimension)
    }

    /// Overlapping predictions through one model give each picture its own vector.
    @Test func concurrentVectorsEqualSerialOnes() async throws {
        let images = try SimilarityModelFixture.stills.map { try SimilarityModelFixture.fullDecode($0.url) }
        var serial: [SimilarityVector] = []
        for image in images {
            try await serial.append(SimilarityModelFixture.embedder.vector(for: image))
        }

        let concurrent = try await withThrowingTaskGroup(of: (Int, SimilarityVector).self) { group in
            for round in 0 ..< 4 {
                for (index, image) in images.enumerated() {
                    group.addTask { try await (index + round * images.count, SimilarityModelFixture.embedder.vector(for: image)) }
                }
            }
            return try await group.reduce(into: [Int: SimilarityVector]()) { $0[$1.0] = $1.1 }
        }

        for (key, vector) in concurrent {
            let cosine = SimilarityModelFixture.cosine(vector.values, serial[key % images.count].values)
            #expect(cosine > 0.9999, "item \(key): \(cosine)")
        }
    }
}

@Suite(.tags(.file))
final class ImageEmbedderFailureTests: BinTestCase {
    @Test func missingModelThrows() async throws {
        let embedder = ImageEmbedder(folder: bin)
        let image = try SimilarityModelFixture.fullDecode(TestBundleResources.shared.sharksandwich)

        await #expect(throws: ImageEmbeddingError.self) {
            _ = try await embedder.vector(for: image)
        }
    }

    @Test func stillAsVideoThrows() async throws {
        let embedder = ImageEmbedder(folder: bin)

        await #expect(throws: ImageEmbeddingError.self) {
            _ = try await embedder.videoVector(url: TestBundleResources.shared.songbird, maximumPixelSize: 512)
        }
    }
}
