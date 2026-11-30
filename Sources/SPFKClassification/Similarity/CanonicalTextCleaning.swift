// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// The text cleaning SigLIP's text half was trained behind: open_clip's `canonicalize`, which is
/// `ftfy.fix_text`, then lowercase with ASCII punctuation removed and whitespace collapsed.
///
/// Two of the reference's steps are not carried: ftfy's repair of mojibake, and HTML entity
/// decoding. Text holding either cleans differently here than in the reference.
public enum CanonicalTextCleaning {
    public static func clean(_ text: String) -> String {
        var scalars = Array(text.unicodeScalars)

        while true {
            let fixed = fixedOnce(scalars)
            if fixed == scalars { break }
            scalars = fixed
        }

        scalars = canonicalized(trimmed(scalars[...]))

        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    // MARK: - ftfy's fixes, in its order

    private static func fixedOnce(_ input: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(input.count)

        for scalar in input {
            let value = scalar.value

            if (0x80 ... 0x9F).contains(value), let mapped = Unicode.Scalar(windows1252[Int(value - 0x80)]) {
                out.append(mapped)
            } else if let letters = ligatures[value] {
                out.append(contentsOf: letters.unicodeScalars)
            } else if hasWidthForm(value) {
                out.append(contentsOf: String(scalar).precomposedStringWithCompatibilityMapping.unicodeScalars)
            } else {
                out.append(scalar)
            }
        }

        out = out.map { scalar in
            switch scalar.value {
            case 0x02BC, 0x2018 ... 0x201B: "'"
            case 0x201C ... 0x201F: "\""
            default: scalar
            }
        }

        out = withUnixLineBreaks(out)
        out = withoutTerminalEscapes(out)
        out.removeAll { isRemovedControl($0.value) }

        var view = String.UnicodeScalarView()
        view.append(contentsOf: out)
        return Array(String(view).precomposedStringWithCanonicalMapping.unicodeScalars)
    }

    /// C1 controls read as the Windows-1252 characters at the same bytes; the five it leaves
    /// undefined stay as they are.
    private static let windows1252: [UInt32] = [
        0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
        0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
    ]

    private static let ligatures: [UInt32: String] = [
        0x0132: "IJ", 0x0133: "ij", 0x0149: "\u{02BC}n", 0x01C4: "D\u{017D}", 0x01C5: "D\u{017E}", 0x01C6: "d\u{017E}",
        0x01C7: "LJ", 0x01C8: "Lj", 0x01C9: "lj", 0x01CA: "NJ", 0x01CB: "Nj", 0x01CC: "nj", 0x01F1: "DZ", 0x01F2: "Dz",
        0x01F3: "dz", 0xFB00: "ff", 0xFB01: "fi", 0xFB02: "fl", 0xFB03: "ffi", 0xFB04: "ffl", 0xFB05: "\u{017F}t", 0xFB06: "st",
    ]

    /// The ideographic space and the fullwidth and halfwidth forms, each replaced by its
    /// compatibility mapping.
    private static func hasWidthForm(_ value: UInt32) -> Bool {
        switch value {
        case 0x3000, 0xFF01 ... 0xFFBE, 0xFFC2 ... 0xFFC7, 0xFFCA ... 0xFFCF, 0xFFD2 ... 0xFFD7, 0xFFDA ... 0xFFDC,
             0xFFE0 ... 0xFFE6, 0xFFE8 ... 0xFFEE:
            true
        default:
            false
        }
    }

    private static func withUnixLineBreaks(_ input: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(input.count)
        var index = 0

        while index < input.count {
            switch input[index].value {
            case 0x0D:
                out.append("\n")
                if index + 1 < input.count, input[index + 1].value == 0x0A { index += 1 }
            case 0x2028, 0x2029, 0x85:
                out.append("\n")
            default:
                out.append(input[index])
            }
            index += 1
        }
        return out
    }

    /// Removes `ESC [`, any digits and semicolons, and the letter that ends the sequence.
    private static func withoutTerminalEscapes(_ input: [Unicode.Scalar]) -> [Unicode.Scalar] {
        guard input.contains(where: { $0.value == 0x1B }) else { return input }

        var out: [Unicode.Scalar] = []
        var index = 0

        while index < input.count {
            if input[index].value == 0x1B, index + 1 < input.count, input[index + 1] == "[" {
                var end = index + 2
                while end < input.count, ("0" ... "9").contains(input[end]) || input[end] == ";" { end += 1 }

                if end < input.count, ("a" ... "z").contains(input[end]) || ("A" ... "Z").contains(input[end]) {
                    index = end + 1
                    continue
                }
            }
            out.append(input[index])
            index += 1
        }
        return out
    }

    private static func isRemovedControl(_ value: UInt32) -> Bool {
        switch value {
        case 0x00 ... 0x08, 0x0B, 0x0E ... 0x1F, 0x7F, 0x206A ... 0x206F, 0xFEFF, 0xFFF9 ... 0xFFFC: true
        default: false
        }
    }

    // MARK: - canonicalize

    /// Python's `str.isspace`, which `split` and `strip` use.
    private static func isSpace(_ value: UInt32) -> Bool {
        switch value {
        case 0x09 ... 0x0D, 0x1C ... 0x20, 0x85, 0xA0, 0x1680, 0x2000 ... 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: true
        default: false
        }
    }

    /// Python's `string.punctuation`.
    private static func isPunctuation(_ value: UInt32) -> Bool {
        switch value {
        case 0x21 ... 0x2F, 0x3A ... 0x40, 0x5B ... 0x60, 0x7B ... 0x7E: true
        default: false
        }
    }

    private static func trimmed(_ scalars: ArraySlice<Unicode.Scalar>) -> ArraySlice<Unicode.Scalar> {
        var slice = scalars
        while let first = slice.first, isSpace(first.value) { slice = slice.dropFirst() }
        while let last = slice.last, isSpace(last.value) { slice = slice.dropLast() }
        return slice
    }

    private static func canonicalized(_ input: ArraySlice<Unicode.Scalar>) -> [Unicode.Scalar] {
        let kept = input.compactMap { scalar -> Unicode.Scalar? in
            if scalar == "_" { return " " }
            return isPunctuation(scalar.value) ? nil : scalar
        }

        var out: [Unicode.Scalar] = []
        out.reserveCapacity(kept.count)
        var pendingSpace = false

        for scalar in lowercased(kept) {
            if isSpace(scalar.value) {
                pendingSpace = !out.isEmpty
                continue
            }
            if pendingSpace { out.append(" ") }
            pendingSpace = false
            out.append(scalar)
        }
        return out
    }

    /// Each scalar's full lowercase mapping, with a capital sigma that ends a word becoming the
    /// final form, as Python's `str.lower` does.
    private static func lowercased(_ input: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(input.count)

        for (index, scalar) in input.enumerated() {
            if scalar.value == 0x03A3 {
                out.append(isFinalSigma(at: index, in: input) ? "\u{03C2}" : "\u{03C3}")
            } else if scalar.isASCII {
                out.append(("A" ... "Z").contains(scalar) ? Unicode.Scalar(UInt8(scalar.value) + 32) : scalar)
            } else {
                out.append(contentsOf: scalar.properties.lowercaseMapping.unicodeScalars)
            }
        }
        return out
    }

    private static func isFinalSigma(at index: Int, in scalars: [Unicode.Scalar]) -> Bool {
        guard let before = scalars[..<index].last(where: { !$0.properties.isCaseIgnorable }), before.properties.isCased else {
            return false
        }
        guard let after = scalars[(index + 1)...].first(where: { !$0.properties.isCaseIgnorable }) else { return true }
        return !after.properties.isCased
    }
}
