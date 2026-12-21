import Foundation
import SPFKBase
@testable import SPFKClassification
import SPFKTesting
import Testing

@Suite(.tags(.file, .keywordTools))
struct KeywordDetectionTests {
    /// Vision throws on an SVG URL, so one is refused before a run reaches it.
    @Test func anImageFormatImageIOCannotReadCannotBeDetected() {
        #expect(KeywordDetection.canDetect(url: URL(fileURLWithPath: "/tmp/a.jpg"), source: .image))
        #expect(KeywordDetection.canDetect(url: URL(fileURLWithPath: "/tmp/a.HEIC"), source: .image))
        #expect(KeywordDetection.canDetect(url: URL(fileURLWithPath: "/tmp/a.svg"), source: .image) == false)
        #expect(KeywordDetection.canDetect(url: URL(fileURLWithPath: "/tmp/a"), source: .image) == false)
    }

    @Test func soundAndVideoAreNotGatedByFormat() {
        #expect(KeywordDetection.canDetect(url: URL(fileURLWithPath: "/tmp/a.wav"), source: .audio))
        #expect(KeywordDetection.canDetect(url: URL(fileURLWithPath: "/tmp/a.mkv"), source: .video))
    }

    @Test func audioReturnsSoundKeywords() async throws {
        let keywords = try await KeywordDetection.detect(
            url: TestBundleResources.shared.tabla_wav,
            source: .audio,
            existingKeywords: [],
            options: .default
        )

        #expect(keywords.contains("Tabla"))
    }

    /// A JPEG's preview loses about half of Vision's words, so Fast reads only HEIC and HEIF from one.
    @Test func onlyHEIFIsReadFromItsPreviewAndOnlyWhenFast() {
        for name in ["a.heic", "a.HEIC", "a.heif"] {
            let url = URL(fileURLWithPath: "/tmp/" + name)
            #expect(ImageClassification.readsPreview(of: url, at: .fast), "\(name)")
            #expect(ImageClassification.readsPreview(of: url, at: .detailed) == false, "\(name)")
        }
        for name in ["a.jpg", "a.png", "a.tif", "a"] {
            #expect(ImageClassification.readsPreview(of: URL(fileURLWithPath: "/tmp/" + name), at: .fast) == false, "\(name)")
        }
    }

    @Test func aHEICReadFromItsPreviewGetsKeywords() async throws {
        let url = TestBundleResources.shared.sharksandwich_heic
        #expect(ImageClassification.preview(of: url) != nil)

        let keywords = try await KeywordDetection.detect(
            url: url,
            source: .image,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageQuality: .fast)
        )

        #expect(keywords.isNotEmpty)
    }

    @Test func imageMergesWithExisting() async throws {
        let keywords = try await KeywordDetection.detect(
            url: TestBundleResources.shared.songbird,
            source: .image,
            existingKeywords: ["Existing Tag"],
            options: KeywordDetectionOptions(assignment: .merge)
        )

        #expect(keywords.contains("Plant"))
        #expect(keywords.contains("Existing Tag"))
    }

    /// The fixture has no audio track, so the soundtrack half fails and the frames still answer.
    @Test func videoWithoutAudioReturnsFrameKeywords() async throws {
        let videoURL = try await StillVideoFixture.make(
            showing: [TestBundleResources.shared.songbird],
            segmentDuration: 2.0
        )
        defer { try? FileManager.default.removeItem(at: videoURL) }

        let keywords = try await KeywordDetection.detect(
            url: videoURL,
            source: .video,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: 0.1, soundConfidence: 0.1, videoSamplingStep: 1.0)
        )

        #expect(keywords.contains("Plant"))
    }

    @Test func videoKeywordsComeFromItsSoundAndItsFrames() async throws {
        let videoURL = try await StillVideoFixture.make(
            showing: [TestBundleResources.shared.songbird],
            segmentDuration: 4.0,
            soundtrack: TestBundleResources.shared.tabla_wav
        )
        defer { try? FileManager.default.removeItem(at: videoURL) }

        let keywords = try await KeywordDetection.detect(
            url: videoURL,
            source: .video,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: 0.1, soundConfidence: 0.1, videoSamplingStep: 1.0)
        )

        #expect(keywords.contains("Tabla"))
        #expect(keywords.contains("Plant"))
    }

    @Test func videoSoundtrackUsesTheSoundConfidence() async throws {
        let keywords = try await soundAndFramesKeywords(imageConfidence: 1.01, soundConfidence: 0.1)

        #expect(keywords.contains("Tabla"))
        #expect(!keywords.contains("Plant"))
    }

    @Test func videoFramesUseTheImageConfidence() async throws {
        let keywords = try await soundAndFramesKeywords(imageConfidence: 0.1, soundConfidence: 1.01)

        #expect(keywords.contains("Plant"))
        #expect(!keywords.contains("Tabla"))
    }

    private func soundAndFramesKeywords(imageConfidence: Double, soundConfidence: Double) async throws -> [String] {
        let videoURL = try await StillVideoFixture.make(
            showing: [TestBundleResources.shared.songbird],
            segmentDuration: 4.0,
            soundtrack: TestBundleResources.shared.tabla_wav
        )
        defer { try? FileManager.default.removeItem(at: videoURL) }

        return try await KeywordDetection.detect(
            url: videoURL,
            source: .video,
            existingKeywords: [],
            options: KeywordDetectionOptions(
                imageConfidence: imageConfidence,
                soundConfidence: soundConfidence,
                videoSamplingStep: 1.0
            )
        )
    }

    /// The sound classifier will not open Matroska; the frames come from the demuxer.
    @Test func matroskaVideoReturnsFrameKeywords() async throws {
        let keywords = try await KeywordDetection.detect(
            url: TestBundleResources.shared.sample_mkv,
            source: .video,
            existingKeywords: [],
            options: KeywordDetectionOptions(imageConfidence: 0.1, soundConfidence: 0.1, videoSamplingStep: 0.5)
        )

        #expect(!keywords.isEmpty)
    }

    /// An empty list written under Replace would clear the file's keywords.
    @Test func nothingAboveTheConfidenceThrowsRatherThanReturnEmpty() async throws {
        await #expect(throws: KeywordDetectionError.noKeywordsDetected) {
            _ = try await KeywordDetection.detect(
                url: TestBundleResources.shared.songbird,
                source: .image,
                existingKeywords: ["Holiday"],
                options: KeywordDetectionOptions(imageConfidence: 1.01, assignment: .replace)
            )
        }
    }

    @Test func everyWordExcludedThrows() async throws {
        let url = TestBundleResources.shared.tabla_wav
        let found = try await KeywordDetection.detect(url: url, source: .audio, existingKeywords: [], options: .default)

        await #expect(throws: KeywordDetectionError.noKeywordsDetected) {
            _ = try await KeywordDetection.detect(
                url: url,
                source: .audio,
                existingKeywords: [],
                options: KeywordDetectionOptions(assignment: .replace, excludedKeywords: found)
            )
        }
    }

    @Test func mergeWithNothingDetectedReturnsTheExistingKeywords() async throws {
        let keywords = try await KeywordDetection.detect(
            url: TestBundleResources.shared.songbird,
            source: .image,
            existingKeywords: ["Holiday"],
            options: KeywordDetectionOptions(imageConfidence: 1.01, assignment: .merge)
        )

        #expect(keywords == ["Holiday"])
    }

    @Test func videoNothingCanReadThrows() async throws {
        await #expect(throws: (any Error).self) {
            _ = try await KeywordDetection.detect(
                url: TestBundleResources.shared.sample_avi,
                source: .video,
                existingKeywords: [],
                options: .default
            )
        }
    }

    // MARK: - assemble

    @Test func assembleMergeDedupesAndTitleCases() {
        let result = KeywordDetection.assemble(
            identifiers: ["dog_bark", "bird", "bird"],
            existingKeywords: ["Cat"],
            options: KeywordDetectionOptions(assignment: .merge)
        )

        #expect(result == ["Bird", "Cat", "Dog Bark"])
    }

    @Test func assembleReplaceDropsExisting() {
        let result = KeywordDetection.assemble(
            identifiers: ["dog_bark"],
            existingKeywords: ["Cat"],
            options: KeywordDetectionOptions(assignment: .replace)
        )

        #expect(result == ["Dog Bark"])
    }

    @Test func assembleFollowsTheOrganizeOptions() {
        let result = KeywordDetection.assemble(
            identifiers: ["sky", "dog_bark", "Sky"],
            existingKeywords: ["Cat"],
            options: KeywordDetectionOptions(
                assignment: .merge,
                organize: OrganizeKeywordsOptions(keywordCase: .lower, sortsAlphabetically: false)
            )
        )

        #expect(result == ["sky", "dog bark", "cat"])
    }
}
