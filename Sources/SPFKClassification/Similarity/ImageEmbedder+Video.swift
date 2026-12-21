// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreGraphics
import Foundation
import SPFKMatroska
import SPFKSearch
import SPFKVideo

extension ImageEmbedder {
    /// Where in a video's duration its frames are taken.
    public static let videoFramePositions: [Double] = [1.0 / 6, 3.0 / 6, 5.0 / 6]

    /// A video's vector: the mean of its frames' at ``videoFramePositions``, decoded with their long
    /// edge at most `maximumPixelSize`. Reads any container `spfk-matroska` reads.
    ///
    /// - Throws: ``ImageEmbeddingError/noFrames(_:)`` when no reader finds a video track with a
    ///   duration, or no frame decodes.
    @concurrent
    public nonisolated func videoVector(url: URL, maximumPixelSize: Int) async throws -> SimilarityVector {
        guard let duration = await VideoTrackReader.readAnyContainer(from: url).videoTrack?.duration,
              duration.isFinite, duration > 0
        else { throw ImageEmbeddingError.noFrames(url) }

        try Task.checkCancellation()

        let side = CGFloat(maximumPixelSize)
        let frames = await VideoFrameExtractor.framesForAnyContainer(
            from: url,
            at: Self.videoFramePositions.map { $0 * duration },
            maximumSize: CGSize(width: side, height: side)
        )
        guard frames.isEmpty == false else { throw ImageEmbeddingError.noFrames(url) }

        var vectors: [SimilarityVector] = []
        for time in frames.keys.sorted() {
            guard let frame = frames[time] else { continue }
            vectors.append(try await vector(for: frame))
        }
        return try SimilarityVector(averaging: vectors)
    }
}
