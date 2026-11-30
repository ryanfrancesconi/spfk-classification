// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Reads JSON a value at a time from UTF-8 bytes, keeping strings as bytes.
///
/// `tokenizer.json` holds vocabulary entries that differ only in Unicode normalization, which
/// `String` compares as equal, so its keys cannot pass through `String` or `JSONSerialization`.
struct TokenizerFileScanner {
    enum Failure: Error { case malformed(Int) }

    let bytes: UnsafeRawBufferPointer
    var position = 0

    init(_ bytes: UnsafeRawBufferPointer) {
        self.bytes = bytes
    }

    mutating func skipWhitespace() {
        while position < bytes.count {
            switch bytes[position] {
            case 0x20, 0x0A, 0x0D, 0x09: position += 1
            default: return
            }
        }
    }

    mutating func peek() throws -> UInt8 {
        skipWhitespace()
        guard position < bytes.count else { throw Failure.malformed(position) }
        return bytes[position]
    }

    /// Consumes `byte` if it is next, after whitespace.
    mutating func consume(_ byte: UInt8) throws -> Bool {
        guard try peek() == byte else { return false }
        position += 1
        return true
    }

    mutating func expect(_ byte: UInt8) throws {
        guard try consume(byte) else { throw Failure.malformed(position) }
    }

    /// Appends the next string's bytes, unescaped, to `out`.
    mutating func string(into out: inout [UInt8]) throws {
        try expect(UInt8(ascii: "\""))

        while position < bytes.count {
            let byte = bytes[position]
            position += 1

            switch byte {
            case UInt8(ascii: "\""):
                return
            case UInt8(ascii: "\\"):
                try escape(into: &out)
            default:
                out.append(byte)
            }
        }
        throw Failure.malformed(position)
    }

    private mutating func escape(into out: inout [UInt8]) throws {
        guard position < bytes.count else { throw Failure.malformed(position) }
        let byte = bytes[position]
        position += 1

        switch byte {
        case UInt8(ascii: "n"): out.append(0x0A)
        case UInt8(ascii: "t"): out.append(0x09)
        case UInt8(ascii: "r"): out.append(0x0D)
        case UInt8(ascii: "b"): out.append(0x08)
        case UInt8(ascii: "f"): out.append(0x0C)
        case UInt8(ascii: "u"):
            var value = try hexQuad()
            if (0xD800 ... 0xDBFF).contains(value), position + 1 < bytes.count,
               bytes[position] == UInt8(ascii: "\\"), bytes[position + 1] == UInt8(ascii: "u") {
                position += 2
                let low = try hexQuad()
                guard (0xDC00 ... 0xDFFF).contains(low) else { throw Failure.malformed(position) }
                value = 0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00)
            }
            guard let scalar = Unicode.Scalar(value) else { throw Failure.malformed(position) }
            out.append(contentsOf: String(scalar).utf8)
        default:
            out.append(byte)
        }
    }

    private mutating func hexQuad() throws -> UInt32 {
        guard position + 4 <= bytes.count else { throw Failure.malformed(position) }
        var value: UInt32 = 0

        for _ in 0 ..< 4 {
            guard let digit = Character(Unicode.Scalar(bytes[position])).hexDigitValue else { throw Failure.malformed(position) }
            value = value << 4 | UInt32(digit)
            position += 1
        }
        return value
    }

    mutating func integer() throws -> Int {
        let negative = try consume(UInt8(ascii: "-"))
        let start = position
        var value = 0

        while position < bytes.count, (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(bytes[position]) {
            value = value * 10 + Int(bytes[position] - UInt8(ascii: "0"))
            position += 1
        }
        guard position > start, position - start < 18 else { throw Failure.malformed(position) }
        return negative ? -value : value
    }

    mutating func boolean() throws -> Bool {
        let word: [UInt8] = try peek() == UInt8(ascii: "t") ? Array("true".utf8) : Array("false".utf8)
        guard position + word.count <= bytes.count, word.indices.allSatisfy({ bytes[position + $0] == word[$0] }) else {
            throw Failure.malformed(position)
        }
        position += word.count
        return word.count == 4
    }

    /// Skips the next value, whatever it is.
    mutating func skipValue() throws {
        switch try peek() {
        case UInt8(ascii: "\""):
            try skipString()
        case UInt8(ascii: "{"), UInt8(ascii: "["):
            var depth = 0
            repeat {
                switch try peek() {
                case UInt8(ascii: "\""):
                    try skipString()
                    continue
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
                default: break
                }
                position += 1
            } while depth > 0
        default:
            while position < bytes.count {
                switch bytes[position] {
                case UInt8(ascii: ","), UInt8(ascii: "}"), UInt8(ascii: "]"), 0x20, 0x0A, 0x0D, 0x09: return
                default: position += 1
                }
            }
        }
    }

    private mutating func skipString() throws {
        try expect(UInt8(ascii: "\""))

        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            if byte == UInt8(ascii: "\\") { position += 1 }
            if byte == UInt8(ascii: "\"") { return }
        }
        throw Failure.malformed(position)
    }

    /// Calls `body` with each key of the next object, positioned at the key's value, which `body` consumes.
    mutating func members(_ body: (inout TokenizerFileScanner, [UInt8]) throws -> Void) throws {
        try expect(UInt8(ascii: "{"))
        if try consume(UInt8(ascii: "}")) { return }
        var key: [UInt8] = []

        repeat {
            key.removeAll(keepingCapacity: true)
            try string(into: &key)
            try expect(UInt8(ascii: ":"))
            try body(&self, key)
        } while try consume(UInt8(ascii: ","))

        try expect(UInt8(ascii: "}"))
    }

    /// Calls `body` positioned at each element of the next array, which `body` consumes.
    mutating func elements(_ body: (inout TokenizerFileScanner) throws -> Void) throws {
        try expect(UInt8(ascii: "["))
        if try consume(UInt8(ascii: "]")) { return }

        repeat {
            try body(&self)
        } while try consume(UInt8(ascii: ","))

        try expect(UInt8(ascii: "]"))
    }
}
