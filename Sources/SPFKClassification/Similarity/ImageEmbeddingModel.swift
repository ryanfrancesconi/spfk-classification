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

    /// The trained calibration of a cosine to a logit, `logitScale × cosine + logitBias`:
    /// `exp(logit_scale)` and `logit_bias` of the checkpoint.
    public let logitScale: Float
    public let logitBias: Float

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
        logitScale: 112.6689,
        logitBias: -16.771725,
        inputName: "pixel_values",
        outputName: "embedding"
    )

    /// The rule Detect Keywords applies to this model's words: the default floor and limit on its
    /// calibrated logit.
    public var contentKeywordRule: ContentKeywordRule {
        ContentKeywordRule(scale: logitScale, bias: logitBias)
    }

    /// The least cosine a typed search's content match keeps: the calibrated logit -6. Rated blind on
    /// a 55,000-photo library, 31 of the 32 matches below it were wrong.
    public var typedSearchFloor: Float {
        cosine(atLogit: -6)
    }

    /// The cosine whose calibrated logit is `logit`.
    public func cosine(atLogit logit: Float) -> Float {
        (logit - logitBias) / logitScale
    }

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
