import Foundation
import SPFKBase
@testable import SPFKClassification
import SPFKTesting
import Testing

@Suite(.tags(.file, .keywordTools))
struct RenamedIdentifierTests {
    private let confidence = 0.2

    @Test func imageDetectionWritesCloudyAsClouds() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let vision = try #require(try await ImageClassification.analyze(url: url, minimumConfidence: confidence))
        #expect(vision.map(\.identifier).contains("cloudy"))

        let keywords = try await KeywordDetection.detect(
            url: url,
            source: .image,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: confidence, assignment: .replace)
        )

        #expect(keywords.contains("Clouds"))
        #expect(!keywords.contains("Cloudy"))
        #expect(keywords.contains("Sky"))
    }

    @Test func frameDetectionWritesCloudyAsClouds() async throws {
        let imageURL = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: imageURL) }

        let videoURL = try await StillVideoFixture.make(showing: [imageURL], segmentDuration: 2.0)
        defer { try? FileManager.default.removeItem(at: videoURL) }

        let frames = try #require(try await ImageClassification.analyzeVideo(
            url: videoURL,
            sampling: .fixedInterval(step: 1.0),
            minimumConfidence: confidence
        ))
        #expect(frames.map(\.identifier).contains("cloudy"))

        let keywords = try await KeywordDetection.detect(
            url: videoURL,
            source: .video,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: confidence, assignment: .replace, videoSamplingStep: 1.0)
        )

        #expect(keywords.contains("Clouds"))
        #expect(!keywords.contains("Cloudy"))
    }

    @Test func mergeKeepsCloudyTheFileAlreadyHas() async throws {
        let url = try CloudySkyFixture.write()
        defer { try? FileManager.default.removeItem(at: url) }

        let keywords = try await KeywordDetection.detect(
            url: url,
            source: .image,
            existingKeywords: ["Cloudy"],
            options: KeywordDetectionOptions(imageConfidence: confidence, assignment: .merge)
        )

        #expect(keywords.contains("Cloudy"))
        #expect(keywords.contains("Clouds"))
    }
}
