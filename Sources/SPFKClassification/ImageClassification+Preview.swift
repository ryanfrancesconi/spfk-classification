// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension ImageClassification {
    /// The long edge a preview is read at, at most. HEIC previews are smaller than this.
    static let previewPixelSize = 512

    /// Whether `url` is classified from its embedded preview at `quality`: a HEIC or HEIF at
    /// ``KeywordDetectionQuality/fast``, whose full decode is what makes it slow.
    public static func readsPreview(of url: URL, at quality: KeywordDetectionQuality) -> Bool {
        guard quality == .fast, let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .heic) || type.conforms(to: .heif)
    }

    /// The file's embedded preview, orientation applied, or a decode of the full picture when it
    /// has none. Blocks its thread.
    static func preview(of url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceThumbnailMaxPixelSize: previewPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
