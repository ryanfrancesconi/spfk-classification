// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

public enum AudioEmbeddingError: Error, LocalizedError {
    /// The model folder does not hold the model's package.
    case modelNotInstalled(URL)
    /// There are no samples to embed.
    case noSamples
    /// The model's output is not a vector of the expected length.
    case unexpectedOutput

    public var errorDescription: String? {
        switch self {
        case let .modelNotInstalled(url): "No audio model at \(url.path)"
        case .noSamples: "There is no audio to analyze"
        case .unexpectedOutput: "The audio model returned an unexpected result"
        }
    }
}
