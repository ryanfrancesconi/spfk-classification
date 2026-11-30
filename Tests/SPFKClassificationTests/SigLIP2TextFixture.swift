// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import Testing

@testable import SPFKClassification

/// Token ids and text vectors from the reference (open_clip's tokenizer for `ViT-B-16-SigLIP2` and
/// PyTorch's text half), read from `SigLIP2TextFixtures.json`.
struct SigLIP2TextFixture: Decodable, Sendable {
    struct Phrase: Decodable, Sendable {
        let text: String
        let cleaned: String
        let ids: [Int32]
    }

    struct Vector: Decodable, Sendable {
        let text: String
        let values: [Float]
    }

    let contextLength: Int
    let phrases: [Phrase]
    /// Phrases whose reference cleaning repairs mojibake or decodes HTML entities.
    let unported: [Phrase]
    let vectors: [Vector]

    static let shared: SigLIP2TextFixture = {
        do {
            guard let url = Bundle.module.url(forResource: "SigLIP2TextFixtures", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try JSONDecoder().decode(SigLIP2TextFixture.self, from: Data(contentsOf: url))
        } catch {
            Issue.record("SigLIP2TextFixtures.json: \(error)")
            return SigLIP2TextFixture(contextLength: 0, phrases: [], unported: [], vectors: [])
        }
    }()

    static var tokenizerURL: URL { TextEmbeddingModel.siglip2.tokenizerURL(in: SimilarityModelFixture.folder) }
    static var hasTokenizer: Bool { FileManager.default.fileExists(atPath: tokenizerURL.path) }
    static var isInstalled: Bool { TextEmbeddingModel.siglip2.isInstalled(in: SimilarityModelFixture.folder) }

    /// One tokenizer for the run, so the vocabulary loads once.
    static let tokenizer = Result { try GemmaTokenizer(contentsOf: tokenizerURL) }

    /// The scalars as `U+XXXX`, since many phrases differ only in characters that print alike or not at all.
    static func scalars(_ text: String) -> String {
        text.unicodeScalars.map { String($0.value, radix: 16, uppercase: true) }.joined(separator: " ")
    }
}
