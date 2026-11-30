// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// A vocabulary's token strings, as bytes, to their ids. Used while a tokenizer file is read.
struct TokenVocabularyTable {
    private(set) var arena: [UInt8] = []
    private(set) var offsets: [UInt32] = []
    private(set) var lengths: [UInt32] = []
    private(set) var ids: [Int32] = []
    private var slots: [Int32]

    init(minimumCapacity: Int = 1 << 19) {
        slots = [Int32](repeating: -1, count: max(16, (minimumCapacity * 2).nextPowerOfTwo))
        arena.reserveCapacity(minimumCapacity * 8)
    }

    var count: Int { ids.count }

    /// Adds `token`; a token already present keeps its first id.
    mutating func insert(_ token: [UInt8], id: Int32) {
        if (count + 1) * 2 > slots.count { grow() }

        let found = token.withUnsafeBufferPointer { slot(for: $0, UnsafeBufferPointer(start: nil, count: 0)) }
        guard slots[found] < 0 else { return }

        slots[found] = Int32(count)
        offsets.append(UInt32(arena.count))
        lengths.append(UInt32(token.count))
        ids.append(id)
        arena.append(contentsOf: token)
    }

    func id(of token: [UInt8]) -> Int32? {
        id(of: token, followedBy: [])
    }

    /// The id of the token spelled by `first` then `second`.
    func id(of first: [UInt8], followedBy second: [UInt8]) -> Int32? {
        first.withUnsafeBufferPointer { first in
            second.withUnsafeBufferPointer { second in
                let entry = slots[slot(for: first, second)]
                return entry < 0 ? nil : ids[Int(entry)]
            }
        }
    }

    /// The bytes of entry `index`, in insertion order.
    func withToken<T>(at index: Int, _ body: (UnsafeBufferPointer<UInt8>) throws -> T) rethrows -> T {
        try arena.withUnsafeBufferPointer { arena in
            try body(UnsafeBufferPointer(rebasing: arena[Int(offsets[index]) ..< Int(offsets[index]) + Int(lengths[index])]))
        }
    }

    /// The slot holding the token, or the empty slot where it would go.
    private func slot(for first: UnsafeBufferPointer<UInt8>, _ second: UnsafeBufferPointer<UInt8>) -> Int {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in first { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
        for byte in second { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }

        let mask = slots.count - 1
        let length = first.count + second.count
        var slot = Int(truncatingIfNeeded: hash ^ (hash >> 29)) & mask

        return arena.withUnsafeBufferPointer { arena in
            while true {
                let entry = Int(slots[slot])
                if entry < 0 { return slot }

                if Int(lengths[entry]) == length {
                    let start = Int(offsets[entry])
                    var equal = true
                    for index in 0 ..< first.count where arena[start + index] != first[index] { equal = false; break }
                    if equal {
                        for index in 0 ..< second.count where arena[start + first.count + index] != second[index] { equal = false; break }
                    }
                    if equal { return slot }
                }
                slot = (slot + 1) & mask
            }
        }
    }

    private mutating func grow() {
        let empty = UnsafeBufferPointer<UInt8>(start: nil, count: 0)
        slots = [Int32](repeating: -1, count: slots.count * 2)

        for index in 0 ..< count {
            let found = withToken(at: index) { slot(for: $0, empty) }
            slots[found] = Int32(index)
        }
    }
}

private extension Int {
    var nextPowerOfTwo: Int {
        var value = 1
        while value < self { value <<= 1 }
        return value
    }
}
