// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKSearch
import Testing

@testable import SPFKClassification

/// How an excerpt of any length becomes the ten seconds the model reads.
struct AudioEmbeddingModelTests {
    private let model = AudioEmbeddingModel.clap
    private var second: Int { Int(model.sampleRate) }

    private func ramp(_ count: Int) -> [Float] {
        (0 ..< count).map { Float($0 % 1000) / 1000 + 0.001 }
    }

    @Test func fiveSecondsRepeatsTwice() {
        let excerpt = ramp(5 * second)

        let window = model.window(of: excerpt)

        #expect(window == excerpt + excerpt)
    }

    @Test func excerptRepeatsWholeTimesAndTheRestIsSilent() {
        let excerpt = ramp(4 * second + 1234)

        let window = model.window(of: excerpt)

        #expect(window.count == model.windowSampleCount)
        #expect(Array(window[..<excerpt.count]) == excerpt)
        #expect(Array(window[excerpt.count ..< 2 * excerpt.count]) == excerpt)
        #expect(window[(2 * excerpt.count)...].allSatisfy { $0 == 0 })
    }

    @Test func lessThanASecondIsPaddedToOneBeforeRepeating() {
        let excerpt = ramp(second / 4)

        let window = model.window(of: excerpt)

        #expect(window.count == model.windowSampleCount)
        for copy in 0 ..< model.windowSampleCount / second {
            let start = copy * second
            #expect(Array(window[start ..< start + excerpt.count]) == excerpt, "copy \(copy)")
            #expect(window[(start + excerpt.count) ..< start + second].allSatisfy { $0 == 0 }, "copy \(copy)")
        }
    }

    @Test func moreThanHalfTheWindowIsNotRepeated() {
        let excerpt = ramp(7 * second)

        let window = model.window(of: excerpt)

        #expect(Array(window[..<excerpt.count]) == excerpt)
        #expect(window[excerpt.count...].allSatisfy { $0 == 0 })
        #expect(window.count == model.windowSampleCount)
    }

    @Test func exactlyTheWindowIsUnchanged() {
        let excerpt = ramp(model.windowSampleCount)

        #expect(model.window(of: excerpt) == excerpt)
    }

    @Test func moreThanTheWindowKeepsItsMiddle() {
        let excerpt = ramp(13 * second + 1)

        let window = model.window(of: excerpt)

        let start = (excerpt.count - model.windowSampleCount) / 2
        #expect(window == Array(excerpt[start ..< start + model.windowSampleCount]))
    }

    /// The window is what gives the model's fixed input: 1001 frames of 64 bands.
    @Test func windowGivesTheModelsFrameCount() {
        #expect(model.spectrogram.frameCount(forSampleCount: model.windowSampleCount) == 1001)
        #expect(model.spectrogram.bands.count == 64)
    }

    /// The download catalog (`spfk-playlist-ui`, which cannot see this type) installs the model
    /// into a folder of this name and stamps vectors with it.
    @Test func identityIsTheCatalogItems() {
        #expect(model.id.stamp == "clap-1")
    }
}
