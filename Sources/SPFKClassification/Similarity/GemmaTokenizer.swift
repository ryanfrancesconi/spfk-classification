// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Gemma's byte-pair tokenizer, read from the `tokenizer.json` that travels with a model.
///
/// Reproduces Hugging Face `tokenizers` for that file's configuration: added tokens are cut out of
/// the text first, each space becomes U+2581, a character outside the vocabulary becomes its UTF-8
/// bytes, and merges apply lowest rank first.
public struct GemmaTokenizer: TextTokenizer {
    /// The ids of the vocabulary's single-character tokens, by scalar value.
    let scalarIDs: [UInt32: Int32]

    /// The ids of the `<0xNN>` tokens, by byte; -1 where the vocabulary has none.
    let byteIDs: [Int32]

    /// A pair of ids, left in the high half, to the pair's rank in the high half and merged id in the low.
    let merges: [UInt64: UInt64]

    let addedTokens: AddedTokenSplitter

    let unknownID: Int32?

    /// Reads the vocabulary and merges. A SigLIP 2 file takes a fraction of a second and the
    /// result holds tens of megabytes, so load it off the main actor, on first use.
    public init(contentsOf url: URL) throws {
        try self.init(file: TokenizerFile(contentsOf: url))
    }

    /// `text`'s ids, with no end id and no limit on their number.
    public func encode(_ text: String) -> [Int32] {
        let scalars = text.unicodeScalars.map(\.value)
        var ids: [Int32] = []

        for piece in addedTokens.pieces(of: scalars) {
            switch piece {
            case let .token(id):
                ids.append(id)
            case let .text(range):
                var word = BytePairWord(ids: symbolIDs(scalars[range]))
                word.mergedIDs(into: &ids, merges: merges)
            }
        }
        return ids
    }

    /// Each scalar's single-character id, its bytes' ids where it has none, else the unknown id
    /// once for a run of such scalars.
    func symbolIDs(_ scalars: ArraySlice<UInt32>) -> [Int32] {
        var ids: [Int32] = []
        ids.reserveCapacity(scalars.count)
        var lastWasUnknown = false

        for value in scalars {
            let scalar = value == 0x20 ? 0x2581 : value

            if let id = scalarIDs[scalar] {
                ids.append(id)
                lastWasUnknown = false
                continue
            }

            let bytes = Unicode.Scalar(scalar).map { Array(String($0).utf8) } ?? []
            let fallback = bytes.map { byteIDs[Int($0)] }

            if !fallback.isEmpty, !fallback.contains(-1) {
                ids.append(contentsOf: fallback)
                lastWasUnknown = false
            } else if let unknownID, !lastWasUnknown {
                ids.append(unknownID)
                lastWasUnknown = true
            }
        }
        return ids
    }
}

extension GemmaTokenizer {
    init(file: TokenizerFile) {
        let vocabulary = file.vocabulary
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
        merges = file.merges
        unknownID = file.unknownToken.flatMap { vocabulary.id(of: $0) }
        addedTokens = AddedTokenSplitter(file.addedTokens)
    }
}
