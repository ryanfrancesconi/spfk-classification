// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKSearch

/// Options for Detect Keywords, shared by every source ``KeywordDetection`` classifies.
public struct KeywordDetectionOptions: Sendable, Equatable {
    /// The image classifier's cutoff, range 0...1: images, and a video's frames.
    public var imageConfidence: Double

    /// How a photo is read for the image classifier.
    public var imageQuality: KeywordDetectionQuality

    /// The sound classifier's cutoff, range 0...1: audio, and a video's soundtrack.
    public var soundConfidence: Double

    public var assignment: KeywordAssignment

    /// How the resulting keyword list is cleaned up - the same choices Organize Keywords offers.
    public var organize: OrganizeKeywordsOptions

    /// Seconds between the frames sampled from a video. Unused for audio and images.
    public var videoSamplingStep: TimeInterval

    /// Words never written, from any classifier, compared ignoring case in the form ``organize``
    /// stores them. A keyword the file already has is kept.
    public var excludedKeywords: [String]

    /// The floor on the image model's calibrated logit for its words, or `nil` for none of them.
    /// ``KeywordDetection`` only reads whether it is set: the content source applies it.
    public var contentKeywordFloor: Float?

    /// Vision labels too vague to be useful keywords.
    public static let defaultExcludedKeywords = ["Structure", "Land", "Adult"]

    public static let `default` = KeywordDetectionOptions()

    public init(
        imageConfidence: Double = ImageClassification.defaultConfidence,
        imageQuality: KeywordDetectionQuality = .fast,
        soundConfidence: Double = SoundClassification.defaultConfidence,
        assignment: KeywordAssignment = .merge,
        organize: OrganizeKeywordsOptions = .default,
        videoSamplingStep: TimeInterval = 2.0,
        excludedKeywords: [String] = Self.defaultExcludedKeywords,
        contentKeywordFloor: Float? = ContentKeywordRule.defaultFloor
    ) {
        self.imageConfidence = imageConfidence
        self.imageQuality = imageQuality
        self.soundConfidence = soundConfidence
        self.assignment = assignment
        self.organize = organize
        self.videoSamplingStep = videoSamplingStep
        self.excludedKeywords = excludedKeywords
        self.contentKeywordFloor = contentKeywordFloor
    }
}
