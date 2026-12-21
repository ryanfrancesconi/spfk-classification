// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// How ``KeywordDetection`` reads a photo for the image classifier. The raw value is stored.
public enum KeywordDetectionQuality: String, Sendable, CaseIterable {
    /// A HEIC or HEIF from its embedded preview, about four times faster, with somewhat fewer
    /// words. Other formats are read in full, since their previews are too small to classify.
    case fast
    /// Every photo in full.
    case detailed
}
