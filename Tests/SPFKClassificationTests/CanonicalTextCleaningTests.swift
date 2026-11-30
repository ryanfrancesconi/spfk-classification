// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import Testing

@testable import SPFKClassification

/// The Swift cleaning yields the reference's cleaned text, scalar for scalar.
@Suite
struct CanonicalTextCleaningTests {
    @Test func everyPhraseCleansAsTheReferenceDoes() {
        let fixture = SigLIP2TextFixture.shared
        #expect(fixture.phrases.count >= 60)

        for (index, phrase) in fixture.phrases.enumerated() {
            let cleaned = CanonicalTextCleaning.clean(phrase.text)
            #expect(
                Array(cleaned.unicodeScalars) == Array(phrase.cleaned.unicodeScalars),
                "phrase \(index): \(SigLIP2TextFixture.scalars(cleaned)) expected \(SigLIP2TextFixture.scalars(phrase.cleaned))"
            )
        }
    }

    @Test func cleaningIsIdempotent() {
        for phrase in SigLIP2TextFixture.shared.phrases {
            let once = CanonicalTextCleaning.clean(phrase.text)
            #expect(Array(CanonicalTextCleaning.clean(once).unicodeScalars) == Array(once.unicodeScalars))
        }
    }

    /// Mojibake repair and HTML entity decoding are not ported, so these differ from the reference.
    /// Pinned so that a change to either is seen.
    @Test func mojibakeAndEntitiesAreLeftAsTyped() {
        let expected = [
            "\u{E3}\u{A9}cole", "cutcopy", "rampd", "ltbgt", "cafeacute", "233txe9", "bbold amp italicb",
            "fish ampamp chips", "\u{E2}\u{20AC}\u{153}smart quotes\u{E2}\u{20AC}\u{9D}", "na\u{E3}\u{AF}ve",
        ]
        let unported = SigLIP2TextFixture.shared.unported
        #expect(unported.count == expected.count)

        for (phrase, expected) in zip(unported, expected) {
            let cleaned = CanonicalTextCleaning.clean(phrase.text)
            #expect(
                Array(cleaned.unicodeScalars) == Array(expected.unicodeScalars),
                "\(SigLIP2TextFixture.scalars(cleaned)) expected \(SigLIP2TextFixture.scalars(expected))"
            )
        }
    }
}
