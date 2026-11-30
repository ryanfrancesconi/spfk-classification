// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKSearch

/// An image model's half that embeds pictures, and the input it was trained on.
public struct ImageEmbeddingModel: Sendable, Hashable {
    public let id: SimilarityProviderID

    /// The `.mlpackage`'s name inside the model folder, without its extension.
    public let packageName: String

    /// The square side the picture is resized to, ignoring its aspect.
    public let inputSize: Int

    /// Per channel, red, green, blue, applied to values in 0...1.
    public let mean: [Float]
    public let deviation: [Float]

    public let dimension: Int

    let inputName: String
    let outputName: String

    /// SigLIP 2 base, `ViT-B-16-SigLIP2` `webli`, converted to 16-bit.
    public static let siglip2 = ImageEmbeddingModel(
        id: SimilarityProviderID(identifier: "siglip2-b16", version: "1"),
        packageName: "siglip2_b16-image-fp16",
        inputSize: 224,
        mean: [0.5, 0.5, 0.5],
        deviation: [0.5, 0.5, 0.5],
        dimension: 768,
        inputName: "pixel_values",
        outputName: "embedding"
    )

    /// The package inside `folder`.
    public func packageURL(in folder: URL) -> URL {
        folder.appendingPathComponent(packageName + ".mlpackage", isDirectory: true)
    }

    /// Whether `folder` holds this model's package. Says nothing about its checksums, which are
    /// the installer's.
    public func isInstalled(in folder: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: packageURL(in: folder).path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
