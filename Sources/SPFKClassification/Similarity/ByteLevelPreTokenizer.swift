// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Splits text by GPT-2's pattern, as `tokenizers`' `ByteLevel` pre-tokenizer runs it:
/// `'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+`.
///
/// The alternatives are tried in that order at each position, so a run of whitespace before a
/// word leaves its last character to the word, or to stand alone when it is not a space.
enum ByteLevelPreTokenizer {
    private enum Kind { case letter, number, space, other }

    /// The pieces of `scalars`, as ranges of its indexes.
    static func split(_ scalars: ArraySlice<UInt32>) -> [Range<Int>] {
        let kinds = scalars.map(kind)
        let base = scalars.startIndex
        var pieces: [Range<Int>] = []
        var index = 0

        func run(from start: Int, while kind: Kind) -> Int {
            var end = start
            while end < kinds.count, kinds[end] == kind { end += 1 }
            return end
        }

        while index < kinds.count {
            var end: Int

            if let contraction = contractionLength(at: base + index, in: scalars) {
                end = index + contraction
            } else if kinds[index] != .space {
                end = run(from: index, while: kinds[index])
            } else if scalars[base + index] == 0x20, index + 1 < kinds.count, kinds[index + 1] != .space {
                end = run(from: index + 1, while: kinds[index + 1])
            } else {
                end = run(from: index, while: .space)
                if end < kinds.count, end - index > 1 { end -= 1 }
            }

            pieces.append(base + index ..< base + end)
            index = end
        }
        return pieces
    }

    /// The length of `'s`, `'t`, `'re`, `'ve`, `'m`, `'ll` or `'d` at `index`, matched case-sensitively.
    private static func contractionLength(at index: Int, in scalars: ArraySlice<UInt32>) -> Int? {
        guard scalars[index] == 0x27, index + 1 < scalars.endIndex else { return nil }

        switch Unicode.Scalar(scalars[index + 1]).map(Character.init) {
        case "s", "t", "m", "d":
            return 2
        case "r", "v", "l":
            let second: Character = scalars[index + 1] == 0x6C ? "l" : "e"
            guard index + 2 < scalars.endIndex, Unicode.Scalar(scalars[index + 2]).map(Character.init) == second else { return nil }
            return 3
        default:
            return nil
        }
    }

    private static func kind(_ value: UInt32) -> Kind {
        guard let scalar = Unicode.Scalar(value) else { return .other }
        if scalar.properties.isWhitespace { return .space }

        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            return .letter
        case .decimalNumber, .letterNumber, .otherNumber:
            return .number
        default:
            return .other
        }
    }
}
