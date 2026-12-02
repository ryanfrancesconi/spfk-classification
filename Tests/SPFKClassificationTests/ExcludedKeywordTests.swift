// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKBase
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// An excluded word is never written, whichever classifier found it and however it is cased, and
/// a keyword the file already has stays.
@Suite(.tags(.file, .keywordTools))
struct ExcludedKeywordTests {
    @Test func aVisionWordIsDroppedWhateverItsCase() async throws {
        let url = TestBundleResources.shared.sharksandwich
        let options = KeywordDetectionOptions(imageConfidence: 0.2, assignment: .replace)
        let kept = try await KeywordDetection.detect(url: url, source: .image, existingKeywords: [], options: options)
        #expect(kept.contains("Art"))

        var excluding = options
        excluding.excludedKeywords.append("aRT")
        let keywords = try await KeywordDetection.detect(url: url, source: .image, existingKeywords: [], options: excluding)

        #expect(!keywords.contains("Art"))
        #expect(keywords.count == kept.count - 1)
    }

    @Test func aSoundWordIsDropped() async throws {
        let url = TestBundleResources.shared.tabla_wav
        let kept = try await KeywordDetection.detect(url: url, source: .audio, existingKeywords: [], options: .default)
        #expect(kept.contains("Tabla"))

        let keywords = try await KeywordDetection.detect(
            url: url,
            source: .audio,
            existingKeywords: [],
            options: KeywordDetectionOptions(excludedKeywords: ["tabla"])
        )

        #expect(!keywords.contains("Tabla"))
    }

    @Test func aContentSourceWordIsDropped() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let keywords = try await KeywordDetection.detect(
            url: url,
            source: .image,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: 0.2, assignment: .replace, excludedKeywords: ["MOUNTAIN"]),
            content: FixedWordSource(words: ["mountain", "valley"])
        )

        #expect(!keywords.contains("Mountain"))
        #expect(keywords.contains("Valley"))
    }

    @Test func aKeywordTheFileHasIsKept() async throws {
        let keywords = try await KeywordDetection.detect(
            url: TestBundleResources.shared.tabla_wav,
            source: .audio,
            existingKeywords: ["Tabla"],
            options: KeywordDetectionOptions(assignment: .merge, excludedKeywords: ["Tabla"])
        )

        #expect(keywords.contains("Tabla"))
    }

    // MARK: - assemble

    /// `bass_drum` is stored as "Bass Drum", so that is the spelling that excludes it.
    @Test func comparisonIsInTheStoredForm() {
        let options = KeywordDetectionOptions(assignment: .replace, excludedKeywords: [" bass drum ", "Sky"])

        let result = KeywordDetection.assemble(identifiers: ["bass_drum", "sky", "tree"], existingKeywords: [], options: options)

        #expect(result == ["Tree"])
    }

    @Test func noExclusionsKeepsEveryWord() {
        let options = KeywordDetectionOptions(assignment: .replace, excludedKeywords: [])

        let result = KeywordDetection.assemble(identifiers: ["structure", "land", "adult"], existingKeywords: [], options: options)

        #expect(result == ["Adult", "Land", "Structure"])
    }

    @Test func theDefaultsAreTheThreeVagueLabels() {
        #expect(KeywordDetectionOptions.default.excludedKeywords == ["Structure", "Land", "Adult"])
    }
}

/// Answers `words` for every file.
private struct FixedWordSource: ContentKeywordSource {
    let words: [String]

    func keywords(for url: URL) async throws -> [String] {
        words
    }
}
