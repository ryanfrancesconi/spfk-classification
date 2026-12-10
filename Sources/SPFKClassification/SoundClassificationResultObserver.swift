// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
// `SNClassification` is immutable but not marked `Sendable`; this lets it cross the lock.
@preconcurrency import SoundAnalysis
import Synchronization

/// Result for SoundAnalysis processing.
/// Aggregates classifications across all analysis windows,
/// keeping the highest confidence seen for each identifier.
///
/// SoundAnalysis calls ``request(_:didProduce:)`` on a thread of its own, so the aggregate is kept
/// in a lock and may be read from any thread.
public final class SoundClassificationResultObserver: NSObject, SNResultsObserving, Sendable {
    private struct State {
        var classifications: [SNClassification]?

        /// The best confidence seen per identifier across all windows
        var bestByIdentifier: [String: SNClassification] = [:]
    }

    private let state = Mutex(State())

    public var classifications: [SNClassification]? {
        state.withLock { $0.classifications }
    }

    public let minimumConfidence: Double

    public init(minimumConfidence: Double = SoundClassification.defaultConfidence) {
        self.minimumConfidence = minimumConfidence
    }

    public func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else {
            return
        }

        let passing = result.classifications.filter { $0.confidence >= minimumConfidence }

        state.withLock { state in
            for classification in passing {
                let id = classification.identifier

                if let existing = state.bestByIdentifier[id], classification.confidence < existing.confidence {
                    continue
                }

                state.bestByIdentifier[id] = classification
            }

            state.classifications = state.bestByIdentifier.values
                .sorted { $0.confidence > $1.confidence }
        }
    }
}
