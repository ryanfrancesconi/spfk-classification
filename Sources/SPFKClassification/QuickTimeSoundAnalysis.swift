// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import AVFoundation
import SoundAnalysis
import SPFKBase
import SPFKVideo

/// Classifies a QuickTime movie's sound without opening the movie through Core Audio.
///
/// Works around a macOS bug (seen on 27.2): after `AVAudioFile`, `ExtAudioFile` or `AudioFile` closes a
/// QuickTime file, the process keeps it open, up to the last 100, until it quits. A disk holding
/// one can't be ejected. `SNAudioFileAnalyzer` opens its file that way, so a movie is read with
/// `AVAssetReader`, which does close it, and passed to the stream analyzer instead. Other containers
/// aren't affected.
actor QuickTimeSoundAnalysis: OwnThreadActor {
    nonisolated let ownThread = OwnThreadExecutor(name: "QuickTime sound analysis", qualityOfService: .userInitiated)

    /// Analyzes the first audio track, reporting to `observer`. A cancelled task throws `CancellationError`.
    func analyze(
        url: URL,
        request: sending SNClassifySoundRequest,
        observer: SoundClassificationResultObserver
    ) async throws {
        let asset = AVURLAsset(url: url)

        guard let track = try await asset.loadTracks(withMediaType: .audio).first,
              let trackFormat = await AudioTrackReader.format(of: track),
              // The classifier mixes to mono, and a layout is required above two channels.
              let format = AVAudioFormat(
                  standardFormatWithSampleRate: trackFormat.sampleRate,
                  channels: min(trackFormat.channelCount, 2)
              )
        else {
            throw NSError(description: "Couldn't read the sound of \(url.lastPathComponent)")
        }

        let reader = try AVAssetReader(asset: asset)
        // Without an end, AVAssetReader can finish before the last partial packet.
        let end = try await track.load(.timeRange).end + CMTime(value: 1, timescale: 1)
        reader.timeRange = CMTimeRange(start: .zero, end: end)

        let output = AVAssetReaderTrackOutput(track: track, outputSettings: format.settings)
        output.alwaysCopiesSampleData = false
        reader.add(output)

        let analyzer = SNAudioStreamAnalyzer(format: format)
        try analyzer.add(request, withObserver: observer)

        try await admitted {
            guard reader.startReading() else {
                throw reader.error ?? NSError(description: "Couldn't read the sound of \(url.lastPathComponent)")
            }
            defer { reader.cancelReading() }

            var position: AVAudioFramePosition = 0

            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()

                try autoreleasepool {
                    guard let buffer = try Self.pcmBuffer(from: sample, format: format) else { return }
                    analyzer.analyze(buffer, atAudioFramePosition: position)
                    position += AVAudioFramePosition(buffer.frameLength)
                }
            }

            if reader.status == .failed, let error = reader.error { throw error }

            analyzer.completeAnalysis()
        }
    }

    private static func pcmBuffer(from sample: CMSampleBuffer, format: AVAudioFormat) throws -> AVAudioPCMBuffer? {
        let frameCount = CMSampleBufferGetNumSamples(sample)

        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount))
        else { return nil }

        buffer.frameLength = AVAudioFrameCount(frameCount)

        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sample, at: 0, frameCount: Int32(frameCount), into: buffer.mutableAudioBufferList
        )
        guard status == noErr else { throw NSError(description: "Couldn't copy decoded sound (\(status))") }

        return buffer
    }
}
