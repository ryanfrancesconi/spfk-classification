import Foundation
import SPFKBase
@testable import SPFKClassification
import SPFKTesting
import Testing

/// Vision scores "structure" at about 0.26 on `sharksandwich`, so a 0.2 cutoff carries it.
@Suite(.tags(.file, .keywordTools))
struct VagueIdentifierTests {
    private let confidence = 0.2

    private func visionIdentifiers(_ url: URL) async throws -> [String] {
        try #require(try await ImageClassification.analyze(url: url, minimumConfidence: confidence)).map(\.identifier)
    }

    @Test func imageDetectionDropsTheVagueLabels() async throws {
        let url = TestBundleResources.shared.sharksandwich
        #expect(try await visionIdentifiers(url).contains("structure"))

        let keywords = try await KeywordDetection.detect(
            url: url,
            source: .image,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: confidence, assignment: .replace)
        )

        #expect(!keywords.contains("Structure"))
        #expect(keywords.contains("Art"))
    }

    @Test func imageDetectionKeepsEveryOtherLabel() async throws {
        let url = TestBundleResources.shared.sharksandwich
        let options = KeywordDetectionOptions(imageConfidence: confidence, assignment: .replace)
        let vague = Set(KeywordDetectionOptions.default.excludedKeywords.map { $0.lowercased() })
        let others = try await visionIdentifiers(url).filter { !vague.contains($0) }

        let keywords = try await KeywordDetection.detect(url: url, source: .image, existingKeywords: [], options: options)

        #expect(!others.isEmpty)
        #expect(keywords == KeywordDetection.assemble(identifiers: others, existingKeywords: [], options: options))
    }

    @Test func frameDetectionDropsTheVagueLabels() async throws {
        let videoURL = try await StillVideoFixture.make(
            showing: [TestBundleResources.shared.sharksandwich],
            segmentDuration: 2.0
        )
        defer { try? FileManager.default.removeItem(at: videoURL) }

        let frames = try #require(try await ImageClassification.analyzeVideo(
            url: videoURL,
            sampling: .fixedInterval(step: 1.0),
            minimumConfidence: confidence
        ))
        #expect(frames.map(\.identifier).contains("structure"))

        let keywords = try await KeywordDetection.detect(
            url: videoURL,
            source: .video,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: confidence, assignment: .replace, videoSamplingStep: 1.0)
        )

        #expect(!keywords.contains("Structure"))
        #expect(keywords.contains("Art"))
    }

    @Test func mergeKeepsAVagueWordTheFileAlreadyHas() async throws {
        let keywords = try await KeywordDetection.detect(
            url: TestBundleResources.shared.sharksandwich,
            source: .image,
            existingKeywords: ["Structure", "Land", "Adult"],
            options: KeywordDetectionOptions(imageConfidence: confidence, assignment: .merge)
        )

        #expect(keywords.contains("Structure"))
        #expect(keywords.contains("Land"))
        #expect(keywords.contains("Adult"))
        #expect(keywords.contains("Art"))
    }
}
