// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// One stretch of text, as the linked symbols byte-pair merging works on.
struct BytePairWord {
    private var ids: [Int32] = []
    private var previous: [Int32] = []
    private var next: [Int32] = []
    private var isLive: [Bool] = []

    /// A word of the given symbols, before any merge.
    init(ids: [Int32]) {
        self.ids = ids
        previous = (0 ..< ids.count).map { Int32($0) - 1 }
        next = (0 ..< ids.count).map { $0 + 1 < ids.count ? Int32($0) + 1 : -1 }
        isLive = [Bool](repeating: true, count: ids.count)
    }

    /// Merges pairs lowest rank first, leftmost first among equals, and appends what is left.
    ///
    /// A queued pair is checked against the symbols now at its position by merged id alone, as
    /// `tokenizers` does, so a pair queued for one spelling may merge another with the same result.
    mutating func mergedIDs(into out: inout [Int32], merges: [UInt64: UInt64]) {
        guard ids.count > 1 else {
            out.append(contentsOf: ids)
            return
        }

        var queue = MergeQueue()
        for position in 0 ..< ids.count - 1 {
            if let merge = merges[Self.key(ids[position], ids[position + 1])] {
                queue.push(rank: merge >> 32, position: position, mergedID: Int32(truncatingIfNeeded: merge))
            }
        }

        while let top = queue.pop() {
            let position = top.position
            guard isLive[position], next[position] >= 0 else { continue }

            let right = Int(next[position])
            guard let current = merges[Self.key(ids[position], ids[right])], Int32(truncatingIfNeeded: current) == top.mergedID else {
                continue
            }

            ids[position] = top.mergedID
            isLive[right] = false
            next[position] = next[right]
            if next[right] >= 0 { previous[Int(next[right])] = Int32(position) }

            if previous[position] >= 0 {
                let left = Int(previous[position])
                if let merge = merges[Self.key(ids[left], ids[position])] {
                    queue.push(rank: merge >> 32, position: left, mergedID: Int32(truncatingIfNeeded: merge))
                }
            }
            if next[position] >= 0 {
                if let merge = merges[Self.key(ids[position], ids[Int(next[position])])] {
                    queue.push(rank: merge >> 32, position: position, mergedID: Int32(truncatingIfNeeded: merge))
                }
            }
        }

        for position in 0 ..< ids.count where isLive[position] {
            out.append(ids[position])
        }
    }

    static func key(_ left: Int32, _ right: Int32) -> UInt64 {
        UInt64(UInt32(bitPattern: left)) << 32 | UInt64(UInt32(bitPattern: right))
    }
}

/// A binary heap of candidate merges, least rank first, then least position.
private struct MergeQueue {
    private var order: [UInt64] = []
    private var mergedIDs: [Int32] = []

    mutating func push(rank: UInt64, position: Int, mergedID: Int32) {
        order.append(rank << 32 | UInt64(position))
        mergedIDs.append(mergedID)
        var child = order.count - 1

        while child > 0 {
            let parent = (child - 1) / 2
            guard order[child] < order[parent] else { break }
            order.swapAt(child, parent)
            mergedIDs.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> (position: Int, mergedID: Int32)? {
        guard let first = order.first, let firstID = mergedIDs.first else { return nil }

        let last = order.removeLast()
        let lastID = mergedIDs.removeLast()

        if !order.isEmpty {
            order[0] = last
            mergedIDs[0] = lastID
            var parent = 0

            while true {
                let left = parent * 2 + 1, right = left + 1
                var least = parent
                if left < order.count, order[left] < order[least] { least = left }
                if right < order.count, order[right] < order[least] { least = right }
                if least == parent { break }
                order.swapAt(parent, least)
                mergedIDs.swapAt(parent, least)
                parent = least
            }
        }
        return (Int(first & 0xFFFF_FFFF), firstID)
    }
}
