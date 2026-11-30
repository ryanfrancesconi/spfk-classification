// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Cuts a tokenizer file's added tokens out of text before byte-pair encoding, longest match
/// first at each position, as Hugging Face `tokenizers` does.
struct AddedTokenSplitter: Sendable {
    enum Piece: Equatable {
        /// Scalars to encode, by index into the text's scalars.
        case text(Range<Int>)
        case token(Int32)
    }

    /// By first scalar, longest first.
    private let tokens: [UInt32: [TokenizerFile.AddedToken]]

    init(_ tokens: [TokenizerFile.AddedToken]) {
        self.tokens = Dictionary(grouping: tokens.filter { !$0.scalars.isEmpty }) { $0.scalars[0] }
            .mapValues { $0.sorted { $0.scalars.count > $1.scalars.count } }
    }

    /// The text between added tokens, and the tokens, in order. An empty stretch of text is left out.
    func pieces(of scalars: [UInt32]) -> [Piece] {
        var pieces: [Piece] = []
        var pieceStart = 0
        var index = 0

        while index < scalars.count {
            guard let token = token(at: index, in: scalars) else {
                index += 1
                continue
            }

            var textEnd = index
            if token.stripsLeft {
                while textEnd > pieceStart, Self.isWhitespace(scalars[textEnd - 1]) { textEnd -= 1 }
            }
            if textEnd > pieceStart { pieces.append(.text(pieceStart ..< textEnd)) }
            pieces.append(.token(token.id))

            index += token.scalars.count
            if token.stripsRight {
                while index < scalars.count, Self.isWhitespace(scalars[index]) { index += 1 }
            }
            pieceStart = index
        }

        if scalars.count > pieceStart { pieces.append(.text(pieceStart ..< scalars.count)) }
        return pieces
    }

    private func token(at index: Int, in scalars: [UInt32]) -> TokenizerFile.AddedToken? {
        guard let candidates = tokens[scalars[index]] else { return nil }

        return candidates.first { token in
            index + token.scalars.count <= scalars.count && scalars[index ..< index + token.scalars.count].elementsEqual(token.scalars)
        }
    }

    static func isWhitespace(_ value: UInt32) -> Bool {
        Unicode.Scalar(value)?.properties.isWhitespace ?? false
    }
}
