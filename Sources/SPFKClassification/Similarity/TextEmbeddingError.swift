// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

public enum TextEmbeddingError: Error, LocalizedError {
    /// The model folder does not hold the text model's package and its tokenizer file.
    case modelNotInstalled(URL)
    /// The tokenizer file is not the JSON this tokenizer reads; the string says what was missing.
    case unreadableTokenizer(URL, String)
    /// The model's output is not a vector of the expected length.
    case unexpectedOutput

    public var errorDescription: String? {
        switch self {
        case let .modelNotInstalled(url): "No text model at \(url.path)"
        case let .unreadableTokenizer(url, reason): "\(url.lastPathComponent) could not be read: \(reason)"
        case .unexpectedOutput: "The text model returned an unexpected result"
        }
    }
}
