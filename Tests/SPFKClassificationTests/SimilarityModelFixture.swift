// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreGraphics
import Foundation
import ImageIO
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The installed SigLIP 2 model the model tests run against, and the fixtures with their references.
///
/// The folder is the shared one the apps install into, or `SPFK_SIMILARITY_MODEL_FOLDER`
/// (`TEST_RUNNER_SPFK_SIMILARITY_MODEL_FOLDER` through `xcodebuild`). Without a model there the
/// model tests are skipped.
enum SimilarityModelFixture {
    static let folder = modelFolder(named: "siglip2-b16-1")

    /// The override when it is set, else `name` in the shared folder.
    static func modelFolder(named name: String) -> URL {
        if let path = ProcessInfo.processInfo.environment["SPFK_SIMILARITY_MODEL_FOLDER"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library/Application Support/Spongefork/Models/\(name)", isDirectory: true)
    }

    static var isInstalled: Bool { ImageEmbeddingModel.siglip2.isInstalled(in: folder) }

    /// One embedder for the run, so the model loads once.
    static let embedder = ImageEmbedder(folder: folder)

    struct Still: Sendable, CustomTestStringConvertible {
        let url: URL
        let reference: [Float]

        var testDescription: String { url.lastPathComponent }
    }

    static let stills: [Still] = {
        let resources = TestBundleResources.shared
        return [
            Still(url: resources.sharksandwich, reference: SigLIP2ReferenceVectors.sharksandwich),
            Still(url: resources.sharksandwich_heic, reference: SigLIP2ReferenceVectors.sharksandwichHEIC),
            Still(url: resources.sharksandwich_webp, reference: SigLIP2ReferenceVectors.sharksandwichWebP),
            Still(url: resources.songbird, reference: SigLIP2ReferenceVectors.songbird),
            Still(url: resources.songbird_exif_thumbnail, reference: SigLIP2ReferenceVectors.songbirdEXIFThumbnail),
            Still(url: resources.orientation_8_avif, reference: SigLIP2ReferenceVectors.orientation8AVIF),
        ]
    }()

    /// The stills whose production decode is the picture itself. `songbird_exif_thumbnail`'s is
    /// its 160 x 90 EXIF thumbnail, which ImageIO returns whatever size is asked for.
    static var stillsWithoutEmbeddedThumbnails: [Still] {
        stills.filter { $0.url != TestBundleResources.shared.songbird_exif_thumbnail }
    }

    /// The picture upright at its full size, as the reference read it.
    static func fullDecode(_ url: URL) throws -> CGImage {
        let source = try requireSource(url)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary)
        else { throw ImageEmbeddingError.unreadableImage }
        return image
    }

    /// The decode TorchTag analyzes: 512 px, an embedded thumbnail where the file has one.
    static func productionDecode(_ url: URL) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = try CGImageSourceCreateThumbnailAtIndex(requireSource(url), 0, options as CFDictionary) else {
            throw ImageEmbeddingError.unreadableImage
        }
        return image
    }

    private static func requireSource(_ url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ImageEmbeddingError.unreadableImage }
        return source
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
    }
}
