// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import ImageIO
import SPFKBase
import SPFKSearch
import UniformTypeIdentifiers

/// What ``KeywordDetection`` classifies a file as.
public enum KeywordDetectionSource: Sendable {
    /// The sound classifier.
    case audio
    /// The image classifier.
    case image
    /// The soundtrack and the sampled frames together.
    case video
}

/// Detects keywords for one file. Batch iteration belongs to each product's processor.
public enum KeywordDetection {
    /// The file's keywords: merged with or replacing `existingKeywords` per `options.assignment`,
    /// then organized. Throws ``KeywordDetectionError/noKeywordsDetected`` rather than return an
    /// empty list, so a caller never writes one over the file's keywords.
    ///
    /// A `.video` throws only when both halves fail, so a soundtrack that cannot be opened or a
    /// file with no audio stream still yields the frames' keywords.
    ///
    /// - Parameter content: adds its words to Vision's for an `.image` while
    ///   `options.contentKeywordFloor` is set. A source that throws is logged, and the file keeps
    ///   Vision's words.
    public static func detect(
        url: URL,
        source: KeywordDetectionSource,
        existingKeywords: [String],
        options: KeywordDetectionOptions,
        content: (any ContentKeywordSource)? = nil
    ) async throws -> [String] {
        let identifiers: [String] = switch source {
        case .audio:
            try await soundIdentifiers(url: url, options: options)
        case .image:
            try await imageAndContentIdentifiers(url: url, options: options, content: content)
        case .video:
            try await videoIdentifiers(url: url, options: options)
        }

        try Task.checkCancellation()

        let keywords = assemble(identifiers: identifiers, existingKeywords: existingKeywords, options: options)
        guard keywords.isNotEmpty else { throw KeywordDetectionError.noKeywordsDetected }

        return keywords
    }

    /// Whether ``detect(url:source:existingKeywords:options:)`` can read the file, from its
    /// extension. An image must be a format ImageIO decodes, since that is what Vision reads: SVG
    /// is a `public.image` it cannot open.
    public static func canDetect(url: URL, source: KeywordDetectionSource) -> Bool {
        guard source == .image else { return true }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }

        return imageIOReadableTypes.contains(type.identifier)
    }

    private static let imageIOReadableTypes = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])

    static func assemble(
        identifiers: [String],
        existingKeywords: [String],
        options: KeywordDetectionOptions
    ) -> [String] {
        var allKeywords = kept(identifiers, options: options)

        if options.assignment == .merge {
            allKeywords += existingKeywords
        }

        return options.organize.organize(allKeywords)
    }

    /// `identifiers` less the excluded words, each compared as `options.organize` would store it.
    private static func kept(_ identifiers: [String], options: KeywordDetectionOptions) -> [String] {
        let organize = options.organize
        let excluded = Set(organize.organize(options.excludedKeywords).map { $0.lowercased() })
        guard excluded.isNotEmpty else { return identifiers }

        return identifiers.filter { identifier in
            organize.organize([identifier]).first.map { !excluded.contains($0.lowercased()) } ?? false
        }
    }

    // MARK: - Sources

    private static func soundIdentifiers(url: URL, options: KeywordDetectionOptions) async throws -> [String] {
        let classifications = try await SoundClassification.analyze(
            url: url,
            minimumConfidence: options.soundConfidence
        )
        return classifications?.map(\.identifier) ?? []
    }

    private static func imageIdentifiers(url: URL, options: KeywordDetectionOptions) async throws -> [String] {
        guard let classifications = try await ImageClassification.analyze(
            url: url,
            minimumConfidence: options.imageConfidence,
            quality: options.imageQuality
        ) else {
            throw NSError(description: "Failed to classify \(url.lastPathComponent)")
        }
        return writtenIdentifiers(classifications.map(\.identifier))
    }

    private static func imageAndContentIdentifiers(
        url: URL,
        options: KeywordDetectionOptions,
        content: (any ContentKeywordSource)?
    ) async throws -> [String] {
        var trace = PhaseTrace("SIMILARITYTRACE")
        let vision = try await imageIdentifiers(url: url, options: options)
        trace.mark("keywords vision \(url.lastPathComponent)")
        let words = try await contentWords(url: url, content: options.contentKeywordFloor == nil ? nil : content)
        trace.mark("keywords content \(url.lastPathComponent)")
        return vision + words
    }

    private static func frameIdentifiers(url: URL, options: KeywordDetectionOptions) async throws -> [String] {
        guard let classifications = try await ImageClassification.analyzeVideo(
            url: url,
            sampling: .fixedInterval(step: options.videoSamplingStep),
            minimumConfidence: options.imageConfidence
        ) else {
            throw NSError(description: "Failed to classify the frames of \(url.lastPathComponent)")
        }
        return writtenIdentifiers(classifications.map(\.identifier))
    }

    private static func contentWords(url: URL, content: (any ContentKeywordSource)?) async throws -> [String] {
        guard let content else { return [] }

        do {
            return try await content.keywords(for: url)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Log.error("Couldn't describe \(url.lastPathComponent) by its content:", error)
            return []
        }
    }

    /// Vision's identifiers, the renamed ones under their new word.
    private static func writtenIdentifiers(_ identifiers: [String]) -> [String] {
        identifiers.map { ImageClassification.renamedIdentifiers[$0] ?? $0 }
    }

    /// Sound first, then frames, run one after the other.
    private static func videoIdentifiers(url: URL, options: KeywordDetectionOptions) async throws -> [String] {
        var sound: [String]?

        do {
            sound = try await soundIdentifiers(url: url, options: options)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Log.debug("No soundtrack keywords for \(url.lastPathComponent): \(error.localizedDescription)")
        }

        try Task.checkCancellation()

        do {
            return try await (sound ?? []) + frameIdentifiers(url: url, options: options)
        } catch {
            guard let sound, !(error is CancellationError) else { throw error }
            Log.debug("No frame keywords for \(url.lastPathComponent): \(error.localizedDescription)")
            return sound
        }
    }
}
