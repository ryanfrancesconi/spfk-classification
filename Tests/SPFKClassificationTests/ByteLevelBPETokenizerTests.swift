// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The Swift tokenizer yields CLAP's reference tokenizer's ids, exactly.
@Suite(.tags(.file), .enabled(if: CLAPTextFixture.hasTokenizer, "no CLAP tokenizer.json installed"))
struct ByteLevelBPETokenizerTests {
    private let model = TextEmbeddingModel.clap

    @Test func everyPhraseHasTheReferenceIDs() throws {
        let tokenizer = try CLAPTextFixture.tokenizer.get()
        let fixture = CLAPTextFixture.shared
        #expect(fixture.contextLength == model.contextLength)
        #expect(fixture.phrases.count >= 60)

        for (index, phrase) in fixture.phrases.enumerated() {
            let ids = model.inputIDs(for: phrase.text, tokenizer: tokenizer)
            #expect(ids == phrase.ids, "phrase \(index) (\(SigLIP2TextFixture.scalars(String(phrase.text.prefix(24))))): \(ids)")
        }
    }

    /// The attention mask covers exactly the ids before padding.
    @Test func tokenCountIsTheReferenceAttentionLength() throws {
        let tokenizer = try CLAPTextFixture.tokenizer.get()

        for (index, phrase) in CLAPTextFixture.shared.phrases.enumerated() {
            #expect(model.tokenIDs(for: phrase.text, tokenizer: tokenizer).count == phrase.length, "phrase \(index)")
        }
    }

    @Test func overlongTextIsCutBetweenTheStartAndEndIDs() throws {
        let tokenizer = try CLAPTextFixture.tokenizer.get()
        let ids = model.inputIDs(for: String(repeating: "dog ", count: 500), tokenizer: tokenizer)

        #expect(ids.count == model.contextLength)
        #expect(ids.first == model.startID)
        #expect(ids.last == model.endID)
        #expect(!ids.contains(model.padID))
    }
}

@Suite(.tags(.file))
final class ByteLevelBPETokenizerFailureTests: BinTestCase {
    @Test func missingFileThrows() {
        #expect(throws: (any Error).self) {
            _ = try ByteLevelBPETokenizer(contentsOf: bin.appendingPathComponent("tokenizer.json"))
        }
    }

    @Test(arguments: [
        "", "{", #"{"model": {"vocab": {"a": 0}}}"#,
        #"{"added_tokens": [], "model": {"vocab": {"a": 0, "b": 1, "ab": 2}, "merges": ["ab"]}}"#,
        #"{"added_tokens": [], "model": {"vocab": {"a": 0, "b": 1, "ab": 2}, "merges": ["a b c"]}}"#,
        #"{"added_tokens": [], "model": {"vocab": {"a": 0, "b": 1}, "merges": ["a b"]}}"#,
        #"{"added_tokens": [{"id": 0, "content": "a", "lstrip": 1}], "model": {"vocab": {"a": 0}, "merges": []}}"#,
    ])
    func malformedFileThrows(contents: String) throws {
        let url = bin.appendingPathComponent("tokenizer-\(UUID().uuidString).json")
        try Data(contents.utf8).write(to: url)

        #expect(throws: TextEmbeddingError.self) {
            _ = try ByteLevelBPETokenizer(contentsOf: url)
        }
    }

    /// Merges apply by rank within each piece of the split, and a token marked `lstrip` takes the
    /// whitespace before it. A space is U+0120 in the vocabulary, as in every byte-level file.
    @Test func smallVocabularyMergesByRankWithinPieces() throws {
        let json = #"""
        {"added_tokens": [{"id": 6, "content": "<m>", "lstrip": true, "rstrip": false}],
         "model": {"vocab": {"a": 0, "b": 1, "c": 2, "Ġ": 3, "ab": 4, "Ġa": 5, "<m>": 6},
                   "merges": ["a b", "Ġ a"]}}
        """#
        let url = bin.appendingPathComponent("tokenizer.json")
        try Data(json.utf8).write(to: url)
        let tokenizer = try ByteLevelBPETokenizer(contentsOf: url)

        #expect(tokenizer.encode("ab a") == [4, 5])
        #expect(tokenizer.encode("c ab") == [2, 3, 4])
        #expect(tokenizer.encode("ab  <m>c") == [4, 6, 2])
        #expect(tokenizer.encode("abc") == [4, 2])
        #expect(tokenizer.encode("").isEmpty)
    }
}

/// The split before merging reproduces GPT-2's pattern as `tokenizers` runs it
/// (`'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+`).
@Suite
struct ByteLevelPreTokenizerTests {
    @Test(arguments: [
        ("it's  a\tb", ["it", "'s", " ", " a", "\t", "b"]),
        ("a  ", ["a", "  "]),
        ("123abc", ["123", "abc"]),
        ("hello, world!", ["hello", ",", " world", "!"]),
        (" !!", [" !!"]),
        ("e\u{301}", ["e", "\u{301}"]),
        ("IT'S", ["IT", "'", "S"]),
        ("a \tb", ["a", " ", "\t", "b"]),
        ("x's's", ["x", "'s", "'s"]),
        ("a\u{A0} b", ["a", "\u{A0}", " b"]),
        ("", []),
    ])
    func splitsAsTheReference(text: String, expected: [String]) {
        let scalars = text.unicodeScalars.map(\.value)
        let pieces = ByteLevelPreTokenizer.split(scalars[...]).map { range in
            String(String.UnicodeScalarView(scalars[range].compactMap(Unicode.Scalar.init)))
        }
        #expect(pieces == expected)
    }
}
