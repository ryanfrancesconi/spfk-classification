// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

extension GemmaTokenizer {
    enum FileFailure: Error { case missing(String) }

    init(bytes: UnsafeRawBufferPointer) throws {
        var vocabulary = TokenVocabularyTable()
        var added: [AddedToken] = []
        var mergesStart: Int?
        var unknown: [UInt8]?
        var sawVocabulary = false
        var sawAddedTokens = false

        var scanner = TokenizerFileScanner(bytes)
        try scanner.members { scanner, key in
            if key == Array("added_tokens".utf8) {
                sawAddedTokens = true
                try scanner.elements { try added.append(Self.addedToken(&$0)) }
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
                        unknown = token
                    } else {
                        try scanner.skipValue()
                    }
                }
            } else {
                try scanner.skipValue()
            }
        }

        guard sawAddedTokens else { throw FileFailure.missing("no added_tokens") }
        guard sawVocabulary, vocabulary.count > 0 else { throw FileFailure.missing("no model.vocab") }
        guard let mergesStart else { throw FileFailure.missing("no model.merges") }

        scanner.position = mergesStart
        merges = try Self.readMerges(&scanner, vocabulary: vocabulary)

        var scalarIDs: [UInt32: Int32] = [:]
        for index in 0 ..< vocabulary.count {
            vocabulary.withToken(at: index) { token in
                var iterator = token.makeIterator()
                var decoder = UTF8()
                guard case let .scalarValue(scalar) = decoder.decode(&iterator), iterator.next() == nil else { return }
                scalarIDs[scalar.value] = vocabulary.ids[index]
            }
        }
        self.scalarIDs = scalarIDs

        byteIDs = (0 ..< 256).map { vocabulary.id(of: Array(String(format: "<0x%02X>", $0).utf8)) ?? -1 }
        unknownID = unknown.flatMap { vocabulary.id(of: $0) }
        addedTokens = Dictionary(grouping: added.filter { !$0.scalars.isEmpty }) { $0.scalars[0] }
            .mapValues { $0.sorted { $0.scalars.count > $1.scalars.count } }
    }

    private static func addedToken(_ scanner: inout TokenizerFileScanner) throws -> AddedToken {
        var id: Int?
        var content: [UInt8]?

        try scanner.members { scanner, key in
            if key == Array("id".utf8) {
                id = try scanner.integer()
            } else if key == Array("content".utf8) {
                var bytes: [UInt8] = []
                try scanner.string(into: &bytes)
                content = bytes
            } else {
                try scanner.skipValue()
            }
        }

        guard let id, let content, let id32 = Int32(exactly: id) else { throw FileFailure.missing("an added token without id or content") }
        return AddedToken(scalars: String(decoding: content, as: UTF8.self).unicodeScalars.map(\.value), id: id32)
    }

    private static func readVocabulary(_ scanner: inout TokenizerFileScanner, into vocabulary: inout TokenVocabularyTable) throws {
        try scanner.members { scanner, key in
            guard let id = try Int32(exactly: scanner.integer()) else { throw FileFailure.missing("a vocabulary id out of range") }
            vocabulary.insert(key, id: id)
        }
    }

    private static func readMerges(_ scanner: inout TokenizerFileScanner, vocabulary: TokenVocabularyTable) throws -> [UInt64: UInt64] {
        var merges = [UInt64: UInt64](minimumCapacity: 600_000)
        var left: [UInt8] = []
        var right: [UInt8] = []
        var rank: UInt64 = 0

        try scanner.elements { scanner in
            left.removeAll(keepingCapacity: true)
            right.removeAll(keepingCapacity: true)
            try scanner.expect(UInt8(ascii: "["))
            try scanner.string(into: &left)
            try scanner.expect(UInt8(ascii: ","))
            try scanner.string(into: &right)
            try scanner.expect(UInt8(ascii: "]"))

            guard let leftID = vocabulary.id(of: left), let rightID = vocabulary.id(of: right),
                  let merged = vocabulary.id(of: left, followedBy: right)
            else { throw FileFailure.missing("merge \(rank) names a token outside the vocabulary") }

            merges[BytePairWord.key(leftID, rightID)] = rank << 32 | UInt64(UInt32(bitPattern: merged))
            rank += 1
        }
        return merges
    }
}
