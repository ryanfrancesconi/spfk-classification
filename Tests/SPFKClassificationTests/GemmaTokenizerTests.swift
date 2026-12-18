// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The Swift tokenizer yields the reference tokenizer's ids, exactly.
@Suite(.tags(.file), .enabled(if: SigLIP2TextFixture.hasTokenizer, "no SigLIP 2 tokenizer.json installed"))
struct GemmaTokenizerTests {
    private let model = TextEmbeddingModel.siglip2

    @Test func everyPhraseHasTheReferenceIDs() throws {
        let tokenizer = try SigLIP2TextFixture.tokenizer.get()
        let fixture = SigLIP2TextFixture.shared
        #expect(fixture.contextLength == model.contextLength)
        #expect(fixture.phrases.count >= 60)

        for (index, phrase) in fixture.phrases.enumerated() {
            let ids = model.inputIDs(for: phrase.text, tokenizer: tokenizer)
            #expect(ids == phrase.ids, "phrase \(index) (\(SigLIP2TextFixture.scalars(String(phrase.text.prefix(24))))): \(ids)")
        }
    }

    /// The fixture's own cleaned text gives the same ids, so a miss above is the cleaning's or the merges'.
    @Test func referenceCleanedTextHasTheReferenceIDs() throws {
        let tokenizer = try SigLIP2TextFixture.tokenizer.get()

        for (index, phrase) in SigLIP2TextFixture.shared.phrases.enumerated() {
            let ids = model.inputIDs(forCleaned: phrase.cleaned, tokenizer: tokenizer)
            #expect(ids == phrase.ids, "phrase \(index): \(ids)")
        }
    }

    @Test func unportedPhrasesStillGiveWellFormedIDs() throws {
        let tokenizer = try SigLIP2TextFixture.tokenizer.get()

        for phrase in SigLIP2TextFixture.shared.unported {
            let ids = model.inputIDs(for: phrase.text, tokenizer: tokenizer)
            #expect(ids.count == model.contextLength)
            #expect(ids == model.inputIDs(for: phrase.text, tokenizer: tokenizer))

            let end = try #require(ids.firstIndex(of: model.endID))
            #expect(ids[(end + 1)...].allSatisfy { $0 == model.padID })
            #expect(ids[..<end].allSatisfy { $0 > model.endID })
        }
    }

    @Test func overlongTextEndsWithTheEndID() throws {
        let tokenizer = try SigLIP2TextFixture.tokenizer.get()
        let ids = model.inputIDs(for: String(repeating: "dog ", count: 500), tokenizer: tokenizer)

        #expect(ids.count == model.contextLength)
        #expect(ids.last == model.endID)
        #expect(!ids.contains(model.padID))
    }
}

@Suite(.tags(.file))
final class GemmaTokenizerFailureTests: BinTestCase {
    @Test func missingFileThrows() {
        #expect(throws: (any Error).self) {
            _ = try GemmaTokenizer(contentsOf: bin.appendingPathComponent("tokenizer.json"))
        }
    }

    @Test(arguments: [
        "", "{", "[1, 2]", #"{"model": {"vocab": {"a": 0}}}"#,
        #"{"added_tokens": [], "model": {"vocab": {"a": 0, "b": 1}, "merges": [["a", "b"]]}}"#,
        #"{"added_tokens": [], "model": {"vocab": {"a": "x"}, "merges": []}}"#,
    ])
    func malformedFileThrows(contents: String) throws {
        let url = bin.appendingPathComponent("tokenizer-\(UUID().uuidString).json")
        try Data(contents.utf8).write(to: url)

        #expect(throws: TextEmbeddingError.self) {
            _ = try GemmaTokenizer(contentsOf: url)
        }
    }

    /// Merges apply lowest rank first, and a character outside the vocabulary falls back to its bytes.
    @Test func smallVocabularyMergesByRank() throws {
        let json = #"""
        {"added_tokens": [{"id": 9, "content": "<x>"}],
         "model": {"unk_token": "<unk>", "vocab": {"<unk>": 0, "a": 1, "b": 2, "c": 3, "ab": 4, "bc": 5, "abc": 6,
                   "<0xC3>": 7, "<0xA9>": 8, "<x>": 9, "▁": 10},
                   "merges": [["b", "c"], ["a", "b"], ["a", "bc"]]}}
        """#
        let url = bin.appendingPathComponent("tokenizer.json")
        try Data(json.utf8).write(to: url)
        let tokenizer = try GemmaTokenizer(contentsOf: url)

        #expect(tokenizer.encode("abc") == [6])
        #expect(tokenizer.encode("abab") == [4, 4])
        #expect(tokenizer.encode("ab<x>c a") == [4, 9, 3, 10, 1])
        #expect(tokenizer.encode("\u{E9}") == [7, 8])
        #expect(tokenizer.encode("dd") == [0])
        #expect(tokenizer.encode("").isEmpty)
    }
}
