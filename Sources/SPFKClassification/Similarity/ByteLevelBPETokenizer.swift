// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// RoBERTa's byte-level byte-pair tokenizer, read from the `tokenizer.json` that travels with a model.
///
/// Reproduces Hugging Face `tokenizers` for a file with a `ByteLevel` pre-tokenizer, no
/// normalizer and no prefix space: added tokens are cut out of the text first, the rest is split
/// by GPT-2's pattern, and each piece's UTF-8 bytes are merged lowest rank first.
public struct ByteLevelBPETokenizer: TextTokenizer {
    /// The id of each byte's single-character token; -1 where the vocabulary has none.
    let byteIDs: [Int32]

    let merges: [UInt64: UInt64]

    let addedTokens: AddedTokenSplitter

    /// Reads the vocabulary and merges, a few tens of milliseconds for RoBERTa's.
    public init(contentsOf url: URL) throws {
        let file = try TokenizerFile(contentsOf: url)
        let vocabulary = file.vocabulary

        byteIDs = Self.byteCharacters.map { vocabulary.id(of: Array(String($0).utf8)) ?? -1 }
        merges = file.merges
        addedTokens = AddedTokenSplitter(file.addedTokens)
    }

    /// `text`'s ids, with no start or end id and no limit on their number. A byte the vocabulary
    /// lacks is dropped, as `tokenizers` does with no unknown token.
    public func encode(_ text: String) -> [Int32] {
        let scalars = text.unicodeScalars.map(\.value)
        var ids: [Int32] = []
        var bytes: [UInt8] = []

        for piece in addedTokens.pieces(of: scalars) {
            switch piece {
            case let .token(id):
                ids.append(id)

            case let .text(range):
                for word in ByteLevelPreTokenizer.split(scalars[range]) {
                    bytes.removeAll(keepingCapacity: true)
                    for value in scalars[word] {
                        if let scalar = Unicode.Scalar(value) { bytes.append(contentsOf: String(scalar).utf8) }
                    }

                    var pair = BytePairWord(ids: bytes.map { byteIDs[Int($0)] }.filter { $0 >= 0 })
                    pair.mergedIDs(into: &ids, merges: merges)
                }
            }
        }
        return ids
    }

    /// GPT-2's printable stand-in for each byte: printable Latin-1 bytes stand for themselves and
    /// the rest take the characters from U+0100 on, in byte order.
    static let byteCharacters: [Unicode.Scalar] = {
        let printable = Set<UInt32>(Array(0x21 ... 0x7E) + Array(0xA1 ... 0xAC) + Array(0xAE ... 0xFF))
        var next: UInt32 = 0x100

        return (0 ..< 256).map { (byte: UInt32) -> Unicode.Scalar in
            if printable.contains(byte) { return Unicode.Scalar(byte) ?? "?" }
            defer { next += 1 }
            return Unicode.Scalar(next) ?? "?"
        }
    }()
}
