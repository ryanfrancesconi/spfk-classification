import AVFoundation
import Foundation
import SPFKAudioBase
import SPFKBase
@testable import SPFKClassification
import SPFKBaseTesting
import SoundAnalysis
import SPFKTesting
import Testing

@Suite(.tags(.file))
final class SoundClassificationTests: TestCaseModel {
    @Test func analyze() async throws {
        let url = TestBundleResources.shared.tabla_wav

        let results = try await SoundClassification.analyze(url: url)

        let identifiers = results?.compactMap { $0.identifier } ?? []

        // Tabla should be classified as music with percussion-related identifiers
        #expect(identifiers.contains("music"))
        #expect(identifiers.contains("tabla"))
        #expect(identifiers.contains("drum"))
    }

    // if a file is too short then there isn't enough chance for the analysis to succeed, so loop it a few time
    // and process that file
    @Test func duplicateInsufficientDataAndAnalyze() async throws {
        let url = TestBundleResources.shared.cowbell_wav

        let tmp = try await AudioTools.createLoopedAudio(input: url, minimumDuration: 20)

        let results = try await SoundClassification.analyze(url: tmp, overlapFactor: 0.5, minimumConfidence: 0.1) ?? []
        let identifiers = results.map { $0.identifier }

        #expect(identifiers.contains("music"))
        #expect(identifiers.contains("cowbell"))
        #expect(identifiers.contains("bell"))
    }

    @Test func knownClassificationsForVersion1() throws {
        let list = try SoundClassification.knownClassificationsForVersion1()

        #expect(!list.isEmpty)
        // Version 1 classifier has over 300 known classifications
        #expect(list.count > 300)
        // Spot check a few known identifiers
        #expect(list.contains("speech"))
        #expect(list.contains("music"))
        #expect(list.contains("laughter"))
    }

    @Test func highConfidenceFiltersResults() async throws {
        let url = TestBundleResources.shared.tabla_wav

        // With very high confidence threshold, fewer results should pass
        let highConfResults = try await SoundClassification.analyze(
            url: url,
            minimumConfidence: 0.9
        ) ?? []

        let defaultResults = try await SoundClassification.analyze(
            url: url,
            minimumConfidence: 0.1
        ) ?? []

        // Higher confidence threshold should produce fewer or equal results
        #expect(highConfResults.count <= defaultResults.count)

        // All returned results should meet the confidence threshold
        for result in highConfResults {
            #expect(result.confidence >= 0.9)
        }
    }

    @Test func invalidURLThrows() async throws {
        let url = URL(fileURLWithPath: "/nonexistent/path/to/audio.wav")

        await #expect(throws: (any Error).self) {
            _ = try await SoundClassification.analyze(url: url)
        }
    }

    @Test func resultsSortedByConfidence() async throws {
        let url = TestBundleResources.shared.tabla_wav

        let results = try await SoundClassification.analyze(
            url: url,
            minimumConfidence: 0.1
        ) ?? []

        // Verify results are sorted by descending confidence
        for i in 0 ..< results.count - 1 {
            #expect(results[i].confidence >= results[i + 1].confidence)
        }
    }

    /// Windows are aggregated per identifier, keeping only the most confident one.
    @Test func eachIdentifierAppearsOnce() async throws {
        let results = try await SoundClassification.analyze(
            url: TestBundleResources.shared.tabla_wav,
            minimumConfidence: 0.1
        ) ?? []

        let identifiers = results.map(\.identifier)

        #expect(identifiers.isNotEmpty)
        #expect(Set(identifiers).count == identifiers.count)
    }

    @Test func concurrentAnalysesAgreeWithASingleOne() async throws {
        let url = TestBundleResources.shared.tabla_wav

        let expected = try await Self.identifierSet(url: url)

        let sets = try await withThrowingTaskGroup(of: Set<String>.self) { group in
            for _ in 0 ..< 4 {
                group.addTask { try await Self.identifierSet(url: url) }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }

        #expect(sets.count == 4)
        #expect(sets.allSatisfy { $0 == expected })
    }

    /// The same sound as an MPEG-4 file and as a QuickTime movie, which is analyzed by another route:
    /// Core Audio would leave the movie open, and its disk impossible to eject.
    @Test func quickTimeMovieMatchesAndIsClosed() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("sound-\(UUID().uuidString)")
        let m4a = base.appendingPathExtension("m4a")
        let mov = base.appendingPathExtension("mov")
        defer { for url in [m4a, mov] { try? FileManager.default.removeItem(at: url) } }

        let encode = try #require(AVAssetExportSession(
            asset: AVURLAsset(url: TestBundleResources.shared.tabla_wav), presetName: AVAssetExportPresetAppleM4A
        ))
        try await encode.export(to: m4a, as: .m4a)

        let wrap = try #require(AVAssetExportSession(
            asset: AVURLAsset(url: m4a), presetName: AVAssetExportPresetPassthrough
        ))
        try await wrap.export(to: mov, as: .mov)

        let expected = try await SoundClassification.analyze(url: m4a) ?? []
        let results = try await SoundClassification.analyze(url: mov) ?? []

        #expect(expected.isNotEmpty)
        #expect(Set(results.map(\.identifier)) == Set(expected.map(\.identifier)))

        for result in results {
            let match = try #require(expected.first { $0.identifier == result.identifier })
            #expect(abs(result.confidence - match.confidence) < 0.05, "\(result.identifier)")
        }

        try await waitUntil("the movie is closed") { OpenFileDescriptors.suffixesHeld(for: mov).isEmpty }
    }

    private static func identifierSet(url: URL) async throws -> Set<String> {
        let results = try await SoundClassification.analyze(url: url, minimumConfidence: 0.1) ?? []
        return Set(results.map(\.identifier))
    }
}
