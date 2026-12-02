// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Why Detect Keywords left a file alone.
public enum KeywordDetectionError: Error, Equatable {
    /// No classification met the confidence settings, and the file had no keywords to keep.
    case noKeywordsDetected
}
