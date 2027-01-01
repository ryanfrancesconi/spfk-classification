// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import AVFoundation
import Foundation
import SoundAnalysis
import SPFKBase
import SPFKVideo

public enum SoundClassification {
    public static let defaultOverlap: Double = 0.5
    /// Default minimum confidence. Measured against real `SNClassifySoundRequest` output; the
    /// image classifier's default does not transfer, the two being calibrated independently.
    public static let defaultConfidence: Double = 0.6

    public static func knownClassificationsForVersion1() throws -> [String] {
        try SNClassifySoundRequest(classifierIdentifier: .version1).knownClassifications
    }

    public static func analyze(
        using mlModel: sending MLModel? = nil,
        url: URL,
        overlapFactor: Double = defaultOverlap,
        minimumConfidence: Double = defaultConfidence
    ) async throws -> [SNClassification]? {
        guard let mlModel else {
            return try await processDefault(
                url: url,
                overlapFactor: overlapFactor,
                minimumConfidence: minimumConfidence
            )
        }

        let request = try SNClassifySoundRequest(mlModel: mlModel)

        return try await process(
            request: request,
            url: url,
            overlapFactor: overlapFactor,
            minimumConfidence: minimumConfidence
        )
    }
}

extension SoundClassification {
    /// process audio using Apple's default `.version1` classifier
    fileprivate static func processDefault(
        url: URL,
        overlapFactor: Double = defaultOverlap,
        minimumConfidence: Double = defaultConfidence
    ) async throws -> [SNClassification]? {
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)

        return try await process(
            request: request,
            url: url,
            overlapFactor: overlapFactor,
            minimumConfidence: minimumConfidence
        )
    }

    fileprivate static func process(
        request: sending SNClassifySoundRequest,
        url: URL,
        overlapFactor: Double = defaultOverlap,
        minimumConfidence: Double = defaultConfidence
    ) async throws -> [SNClassification]? {
        request.overlapFactor = overlapFactor

        let observer = SoundClassificationResultObserver(minimumConfidence: minimumConfidence)

        // Ahead of `verifyDecodable` too: either one leaves a QuickTime movie open until the app quits,
        // and its disk can't be ejected. See ``QuickTimeSoundAnalysis``.
        if await AudioTrackReader.quickTimeFormat(of: url) != nil {
            try await QuickTimeSoundAnalysis().analyze(url: url, request: request, observer: observer)
            return observer.classifications
        }

        try verifyDecodable(url: url)

        let analyzer = try SNAudioFileAnalyzer(url: url)
        try analyzer.add(request, withObserver: observer)

        try Task.checkCancellation()

        // nonisolated(unsafe) needed because SNAudioFileAnalyzer is not Sendable
        // but is safe to use here as we await completion before accessing results
        nonisolated(unsafe) let sendableAnalyzer = analyzer

        let result = await withTaskCancellationHandler {
            await sendableAnalyzer.analyze()
        } onCancel: {
            sendableAnalyzer.cancelAnalysis()
        }

        // `analyze()` reports false for both a cancel and a failed read, so the enclosing task
        // is what distinguishes them.
        try Task.checkCancellation()

        guard result else {
            throw NSError(description: "Failed to analyze audio")
        }

        return observer.classifications
    }

    /// Throws for a file whose audio opens but cannot be decoded, such as QDesign in an old `.mov`.
    ///
    /// `SNAudioFileAnalyzer` raises an Objective-C exception for one on its own queue, where nothing
    /// can catch it; reading here raises it on this thread instead.
    static func verifyDecodable(url: URL) throws {
        try ExceptionTrap.withThrowing {
            let file = try AVAudioFile(forReading: url)
            _ = file.framePosition

            let frameCount: AVAudioFrameCount = 1024
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount) else {
                throw NSError(description: "Couldn't allocate a buffer to read \(url.lastPathComponent)")
            }
            try file.read(into: buffer, frameCount: min(frameCount, AVAudioFrameCount(clamping: file.length)))
        }
    }
}
