// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import Testing

@testable import SPFKClassification

/// Token ids and text vectors from the reference (`ClapProcessor`'s tokenizer for
/// `laion/larger_clap_general` and PyTorch's text half), read from `CLAPTextFixtures.json`.
struct CLAPTextFixture: Decodable, Sendable {
    struct Phrase: Decodable, Sendable {
        let text: String
        /// Padded to the context length.
        let ids: [Int32]
        /// The ids that are not padding.
        let length: Int
    }

    struct Vector: Decodable, Sendable {
        let text: String
        let values: [Float]
    }

    let contextLength: Int
    let phrases: [Phrase]
    let vectors: [Vector]

    static let shared: CLAPTextFixture = {
        do {
            guard let url = Bundle.module.url(forResource: "CLAPTextFixtures", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try JSONDecoder().decode(CLAPTextFixture.self, from: Data(contentsOf: url))
        } catch {
            Issue.record("CLAPTextFixtures.json: \(error)")
            return CLAPTextFixture(contextLength: 0, phrases: [], vectors: [])
        }
    }()

    static var tokenizerURL: URL { TextEmbeddingModel.clap.tokenizerURL(in: CLAPAudioFixture.folder) }
    static var hasTokenizer: Bool { FileManager.default.fileExists(atPath: tokenizerURL.path) }
    static var isInstalled: Bool { TextEmbeddingModel.clap.isInstalled(in: CLAPAudioFixture.folder) }

    /// One tokenizer for the run, so the vocabulary loads once.
    static let tokenizer = Result { try ByteLevelBPETokenizer(contentsOf: tokenizerURL) }

    /// One encoder for the run, so the model loads once.
    static let embedder = TextEmbedder(model: .clap, folder: CLAPAudioFixture.folder)
}
