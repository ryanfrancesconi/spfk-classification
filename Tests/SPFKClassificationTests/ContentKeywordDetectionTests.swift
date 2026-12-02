// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import os
import SPFKBase
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// A content source's words join Vision's for a still, and only for a still.
@Suite(.tags(.file, .keywordTools))
struct ContentKeywordDetectionTests {
    private let options = KeywordDetectionOptions(imageConfidence: 0.2, assignment: .replace)

    private func detect(_ url: URL, content: (any ContentKeywordSource)?, existing: [String] = []) async throws -> [String] {
        try await KeywordDetection.detect(
            url: url,
            source: .image,
            existingKeywords: existing,
            options: options,
            content: content
        )
    }

    @Test func noSourceIsVisionAlone() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let withNone = try await detect(url, content: nil)
        let withEmpty = try await detect(url, content: WordSource(words: []))

        #expect(withNone == withEmpty)
        #expect(withNone.contains("Clouds"))
        #expect(!withNone.contains { ["Structure", "Land", "Adult"].contains($0) })
    }

    @Test func sourceWordsAreOrganizedAndDeduplicatedWithVisions() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let vision = try await detect(url, content: nil)
        let keywords = try await detect(url, content: WordSource(words: ["clouds", "sky", "mountain"]))

        #expect(keywords.filter { $0 == "Clouds" }.count == 1)
        #expect(keywords.filter { $0 == "Sky" }.count == 1)
        #expect(keywords.contains("Mountain"))
        #expect(Set(vision).isSubset(of: Set(keywords)))
        #expect(keywords.count == vision.count + 1)
    }

    @Test func sourceWordsMergeWithTheFilesOwn() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let keywords = try await KeywordDetection.detect(
            url: url,
            source: .image,
            existingKeywords: ["Mountain", "Holiday"],
            options: KeywordDetectionOptions(imageConfidence: 0.2, assignment: .merge),
            content: WordSource(words: ["mountain"])
        )

        #expect(keywords.filter { $0 == "Mountain" }.count == 1)
        #expect(keywords.contains("Holiday"))
    }

    @Test func aThrowingSourceLeavesVisionsWords() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let vision = try await detect(url, content: nil)
        let keywords = try await detect(url, content: WordSource(words: ["mountain"], fails: true))

        #expect(keywords == vision)
        #expect(keywords.isNotEmpty)
    }

    @Test func noFloorNeverConsultsTheSource() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let vision = try await detect(url, content: nil)
        let source = WordSource(words: ["mountain"])

        var off = options
        off.contentKeywordFloor = nil
        let keywords = try await KeywordDetection.detect(url: url, source: .image, existingKeywords: [], options: off, content: source)

        #expect(source.calls == 0)
        #expect(keywords == vision)
    }

    @Test func aVideoNeverConsultsTheSource() async throws {
        let imageURL = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let videoURL = try await StillVideoFixture.make(showing: [imageURL], segmentDuration: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL) }

        let source = WordSource(words: ["mountain"])

        let keywords = try await KeywordDetection.detect(
            url: videoURL,
            source: .video,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: 0.2, assignment: .replace, videoSamplingStep: 1.0),
            content: source
        )

        #expect(source.calls == 0)
        #expect(!keywords.contains("Mountain"))
        #expect(keywords.contains("Clouds"))
    }
}

/// Answers `words` for every file, or throws, counting the calls.
private final class WordSource: ContentKeywordSource {
    struct Failure: Error {}

    let words: [String]
    let fails: Bool
    private let count = OSAllocatedUnfairLock(initialState: 0)

    init(words: [String], fails: Bool = false) {
        self.words = words
        self.fails = fails
    }

    var calls: Int { count.withLock { $0 } }

    func keywords(for url: URL) async throws -> [String] {
        count.withLock { $0 += 1 }
        if fails { throw Failure() }
        return words
    }
}
