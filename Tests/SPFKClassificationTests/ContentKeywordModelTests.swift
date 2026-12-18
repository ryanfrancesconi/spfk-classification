// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// Ten Open Images photos' vectors and the words the reference gives them: PyTorch's text vectors
/// of the bundled list, scored by the default rule. Read from `ContentKeywordFixtures.json`.
struct ContentKeywordFixture: Decodable, Sendable {
    struct Photo: Decodable, Sendable {
        let photo: String
        let vector: [Float]
        let words: [String]
    }

    let floor: Float
    let limit: Int
    let photos: [Photo]

    static func load() throws -> ContentKeywordFixture {
        guard let url = Bundle.module.url(forResource: "ContentKeywordFixtures", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(ContentKeywordFixture.self, from: Data(contentsOf: url))
    }
}

@Suite(.tags(.file, .keywordTools), .serialized, .enabled(if: SigLIP2TextFixture.isInstalled, "no SigLIP 2 text model installed"))
final class ContentKeywordModelTests: BinTestCase {
    @Test func encodedListReproducesTheReferenceKeywords() async throws {
        let fixture = try ContentKeywordFixture.load()
        let rule = ImageEmbeddingModel.siglip2.contentKeywordRule
        #expect(rule.floor == fixture.floor)
        #expect(rule.limit == fixture.limit)

        let encoder = TextEmbedder(model: .siglip2, folder: SimilarityModelFixture.folder)
        try await encoder.load()

        let clock = ContinuousClock()
        let start = clock.now
        let vocabulary = try await ContentKeywordVocabulary.load(encoder: encoder, cacheFolder: bin)
        let elapsed = clock.now - start

        let sizes = try FileManager.default.contentsOfDirectory(at: bin, includingPropertiesForKeys: [.fileSizeKey])
            .map { try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
        print("ContentKeywordModelTests: encoded \(vocabulary.words.count) words in \(elapsed); cache \(sizes) bytes")

        let scorer = ContentKeywordScorer(vocabulary: vocabulary, rule: rule)
        #expect(fixture.photos.count == 10)

        for photo in fixture.photos {
            let keywords = try scorer.keywords(for: SimilarityVector(photo.vector))
            #expect(keywords == photo.words, "\(photo.photo)")
        }
    }
}
