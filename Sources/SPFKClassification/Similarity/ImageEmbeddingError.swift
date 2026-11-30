// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

public enum ImageEmbeddingError: Error, LocalizedError {
    /// The model folder does not hold the model's package.
    case modelNotInstalled(URL)
    /// The picture has no pixels, or could not be drawn.
    case unreadableImage
    /// A video gave no frames to embed.
    case noFrames(URL)
    /// The model's output is not a vector of the expected length.
    case unexpectedOutput

    public var errorDescription: String? {
        switch self {
        case let .modelNotInstalled(url): "No image model at \(url.path)"
        case .unreadableImage: "The picture could not be read"
        case let .noFrames(url): "No frames could be read from \(url.lastPathComponent)"
        case .unexpectedOutput: "The image model returned an unexpected result"
        }
    }
}
