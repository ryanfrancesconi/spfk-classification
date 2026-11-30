// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Gemma's byte-pair tokenizer, read from the `tokenizer.json` that travels with a model.
///
/// Reproduces Hugging Face `tokenizers` for that file's configuration: added tokens are cut out of
/// the text first, each space becomes U+2581, a character outside the vocabulary becomes its UTF-8
/// bytes, and merges apply lowest rank first.
public struct GemmaTokenizer: Sendable {
    struct AddedToken: Sendable {
        let scalars: [UInt32]
        let id: Int32
    }

    /// The ids of the vocabulary's single-character tokens, by scalar value.
    let scalarIDs: [UInt32: Int32]

    /// The ids of the `<0xNN>` tokens, by byte; -1 where the vocabulary has none.
    let byteIDs: [Int32]

    /// A pair of ids, left in the high half, to the pair's rank in the high half and merged id in the low.
    let merges: [UInt64: UInt64]

    /// By first scalar, longest first.
    let addedTokens: [UInt32: [AddedToken]]

    let unknownID: Int32?

    /// Reads the vocabulary and merges. A SigLIP 2 file takes a fraction of a second and the
    /// result holds tens of megabytes, so load it off the main actor, on first use.
    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)

        do {
            self = try data.withUnsafeBytes { try GemmaTokenizer(bytes: $0) }
        } catch let TokenizerFileScanner.Failure.malformed(offset) {
            throw TextEmbeddingError.unreadableTokenizer(url, "not the expected JSON at byte \(offset)")
        } catch let FileFailure.missing(what) {
            throw TextEmbeddingError.unreadableTokenizer(url, what)
        }
    }

    /// `text`'s ids, with no end id and no limit on their number.
    public func encode(_ text: String) -> [Int32] {
        let scalars = text.unicodeScalars.map(\.value)
        var ids: [Int32] = []
        var pieceStart = 0
        var index = 0

        while index < scalars.count {
            if let token = addedToken(at: index, in: scalars) {
                var piece = BytePairWord(scalars[pieceStart ..< index], tokenizer: self)
                piece.mergedIDs(into: &ids, merges: merges)
                ids.append(token.id)
                index += token.scalars.count
                pieceStart = index
            } else {
                index += 1
            }
        }

        var piece = BytePairWord(scalars[pieceStart...], tokenizer: self)
        piece.mergedIDs(into: &ids, merges: merges)
        return ids
    }

    private func addedToken(at index: Int, in scalars: [UInt32]) -> AddedToken? {
        guard let candidates = addedTokens[scalars[index]] else { return nil }

        return candidates.first { token in
            index + token.scalars.count <= scalars.count && scalars[index ..< index + token.scalars.count].elementsEqual(token.scalars)
        }
    }
}

/// One stretch of text between added tokens, as the linked symbols byte-pair merging works on.
struct BytePairWord {
    private var ids: [Int32] = []
    private var previous: [Int32] = []
    private var next: [Int32] = []
    private var isLive: [Bool] = []

    init(_ scalars: ArraySlice<UInt32>, tokenizer: GemmaTokenizer) {
        ids.reserveCapacity(scalars.count)
        var lastWasUnknown = false

        for value in scalars {
            let scalar = value == 0x20 ? 0x2581 : value

            if let id = tokenizer.scalarIDs[scalar] {
                ids.append(id)
                lastWasUnknown = false
                continue
            }

            let bytes = Unicode.Scalar(scalar).map { Array(String($0).utf8) } ?? []
            let byteIDs = bytes.map { tokenizer.byteIDs[Int($0)] }

            if !byteIDs.isEmpty, !byteIDs.contains(-1) {
                ids.append(contentsOf: byteIDs)
                lastWasUnknown = false
            } else if let unknown = tokenizer.unknownID, !lastWasUnknown {
                ids.append(unknown)
                lastWasUnknown = true
            }
        }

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
