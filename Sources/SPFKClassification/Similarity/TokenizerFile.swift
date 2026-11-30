// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// The byte-pair model and added tokens of a Hugging Face `tokenizer.json`, as ids.
struct TokenizerFile {
    struct AddedToken: Sendable {
        let scalars: [UInt32]
        let id: Int32
        /// Whether a match takes the whitespace before it, or after it.
        let stripsLeft: Bool
        let stripsRight: Bool
    }

    enum Failure: Error { case missing(String) }

    private(set) var vocabulary = TokenVocabularyTable()

    /// A pair of ids, left in the high half, to the pair's rank in the high half and merged id in the low.
    private(set) var merges: [UInt64: UInt64] = [:]

    private(set) var addedTokens: [AddedToken] = []
    private(set) var unknownToken: [UInt8]?

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)

        do {
            self = try data.withUnsafeBytes { try TokenizerFile(bytes: $0) }
        } catch let TokenizerFileScanner.Failure.malformed(offset) {
            throw TextEmbeddingError.unreadableTokenizer(url, "not the expected JSON at byte \(offset)")
        } catch let Failure.missing(what) {
            throw TextEmbeddingError.unreadableTokenizer(url, what)
        }
    }

    init(bytes: UnsafeRawBufferPointer) throws {
        var mergesStart: Int?
        var sawVocabulary = false
        var sawAddedTokens = false

        var scanner = TokenizerFileScanner(bytes)
        try scanner.members { scanner, key in
            if key == Array("added_tokens".utf8) {
                sawAddedTokens = true
                try scanner.elements { try addedTokens.append(Self.addedToken(&$0)) }
            } else if key == Array("model".utf8) {
                try scanner.members { scanner, key in
                    if key == Array("vocab".utf8) {
                        sawVocabulary = true
                        try Self.readVocabulary(&scanner, into: &vocabulary)
                    } else if key == Array("merges".utf8) {
                        mergesStart = scanner.position
                        try scanner.skipValue()
                    } else if key == Array("unk_token".utf8), try scanner.peek() == UInt8(ascii: "\"") {
                        var token: [UInt8] = []
                        try scanner.string(into: &token)
                        unknownToken = token
                    } else {
                        try scanner.skipValue()
                    }
                }
            } else {
                try scanner.skipValue()
            }
        }

        guard sawAddedTokens else { throw Failure.missing("no added_tokens") }
        guard sawVocabulary, vocabulary.count > 0 else { throw Failure.missing("no model.vocab") }
        guard let mergesStart else { throw Failure.missing("no model.merges") }

        scanner.position = mergesStart
        merges = try Self.readMerges(&scanner, vocabulary: vocabulary)
    }

    private static func addedToken(_ scanner: inout TokenizerFileScanner) throws -> AddedToken {
        var id: Int?
        var content: [UInt8]?
        var stripsLeft = false
        var stripsRight = false

        try scanner.members { scanner, key in
            if key == Array("id".utf8) {
                id = try scanner.integer()
            } else if key == Array("content".utf8) {
                var bytes: [UInt8] = []
                try scanner.string(into: &bytes)
                content = bytes
            } else if key == Array("lstrip".utf8) {
                stripsLeft = try scanner.boolean()
            } else if key == Array("rstrip".utf8) {
                stripsRight = try scanner.boolean()
            } else {
                try scanner.skipValue()
            }
        }

        guard let id, let content, let id32 = Int32(exactly: id) else { throw Failure.missing("an added token without id or content") }
        return AddedToken(
            scalars: String(decoding: content, as: UTF8.self).unicodeScalars.map(\.value),
            id: id32,
            stripsLeft: stripsLeft,
            stripsRight: stripsRight
        )
    }

    private static func readVocabulary(_ scanner: inout TokenizerFileScanner, into vocabulary: inout TokenVocabularyTable) throws {
        try scanner.members { scanner, key in
            guard let id = try Int32(exactly: scanner.integer()) else { throw Failure.missing("a vocabulary id out of range") }
            vocabulary.insert(key, id: id)
        }
    }

    /// Reads merges written as `["a", "b"]` or, in older files, as `"a b"`.
    private static func readMerges(_ scanner: inout TokenizerFileScanner, vocabulary: TokenVocabularyTable) throws -> [UInt64: UInt64] {
        var merges = [UInt64: UInt64](minimumCapacity: 1 << 16)
        var left: [UInt8] = []
        var right: [UInt8] = []
        var rank: UInt64 = 0

        try scanner.elements { scanner in
            left.removeAll(keepingCapacity: true)
            right.removeAll(keepingCapacity: true)

            if try scanner.peek() == UInt8(ascii: "\"") {
                try scanner.string(into: &left)
                guard let space = left.firstIndex(of: 0x20), !left[(space + 1)...].contains(0x20) else {
                    throw Failure.missing("merge \(rank) is not two tokens")
                }
                right.append(contentsOf: left[(space + 1)...])
                left.removeSubrange(space...)
            } else {
                try scanner.expect(UInt8(ascii: "["))
                try scanner.string(into: &left)
                try scanner.expect(UInt8(ascii: ","))
                try scanner.string(into: &right)
                try scanner.expect(UInt8(ascii: "]"))
            }

            guard let leftID = vocabulary.id(of: left), let rightID = vocabulary.id(of: right),
                  let merged = vocabulary.id(of: left, followedBy: right)
            else { throw Failure.missing("merge \(rank) names a token outside the vocabulary") }

            merges[BytePairWord.key(leftID, rightID)] = rank << 32 | UInt64(UInt32(bitPattern: merged))
            rank += 1
        }
        return merges
    }
}
