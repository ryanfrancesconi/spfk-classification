// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import Testing

@testable import SPFKClassification

/// The resize gives Pillow 13's `Image.resize(_, BICUBIC)` bytes exactly.
@Suite
final class BicubicResamplerTests {
    /// 10 x 7, value `(x * 23 + y * 41 + channel * 67) % 256`.
    static let source: [UInt8] = {
        var pixels: [UInt8] = []
        for y in 0 ..< 7 {
            for x in 0 ..< 10 {
                for channel in 0 ..< 3 {
                    pixels.append(UInt8((x * 23 + y * 41 + channel * 67) % 256))
                }
            }
        }
        return pixels
    }()

    struct Case: Sendable, CustomTestStringConvertible {
        let width: Int
        let height: Int
        let pillow: [UInt8]

        var testDescription: String { "\(width) x \(height)" }
    }

    static let cases: [Case] = [
        Case(width: 4, height: 3, pillow: [
            47, 118, 184, 107, 179, 152, 172, 167, 74, 185, 90, 93, 150, 191, 78, 173, 101, 73, 114, 70, 135, 71, 119, 190, 175, 78, 105,
            80, 93, 172, 79, 162, 169, 147, 182, 94,
        ]),
        Case(width: 10, height: 3, pillow: [
            29, 97, 173, 52, 120, 196, 75, 152, 164, 99, 175, 187, 131, 198, 97, 154, 166, 120, 177, 189, 45, 200, 99, 68, 168, 122, 92,
            191, 47, 115, 123, 186, 75, 154, 209, 98, 177, 162, 51, 188, 77, 74, 141, 100, 85, 164, 53, 108, 79, 76, 147, 102, 87, 170,
            55, 110, 181, 78, 149, 204, 217, 73, 85, 142, 96, 108, 165, 64, 140, 75, 87, 163, 43, 110, 187, 66, 142, 210, 89, 165, 135,
            112, 189, 158, 144, 212, 68, 167, 137, 91,
        ]),
        Case(width: 4, height: 7, pillow: [
            18, 85, 152, 74, 141, 219, 133, 208, 112, 189, 166, 55, 59, 126, 205, 115, 189, 148, 174, 185, 41, 230, 37, 108, 100, 171,
            176, 156, 204, 33, 216, 45, 93, 73, 78, 149, 141, 212, 19, 208, 64, 75, 101, 60, 134, 44, 123, 190, 194, 191, 60, 137, 48,
            116, 30, 108, 175, 97, 164, 231, 227, 34, 101, 79, 90, 157, 75, 149, 217, 138, 205, 74, 98, 75, 142, 56, 131, 209, 123, 198,
            102, 179, 156, 45,
        ]),
    ]

    @Test(arguments: cases)
    func reducingMatchesPillow(expected: Case) {
        let resized = BicubicResampler.resize(Self.source, width: 10, height: 7, toWidth: expected.width, height: expected.height)
        #expect(resized == expected.pillow)
    }

    @Test func enlargingMatchesPillow() {
        let resized = BicubicResampler.resize(Self.source, width: 10, height: 7, toWidth: 13, height: 9)
        #expect(Array(resized.prefix(24)) == [0, 64, 131, 12, 79, 146, 31, 98, 165, 48, 115, 182, 66, 133, 200, 84, 151, 227, 102, 169, 255, 119, 186, 205])
        #expect(Array(resized.suffix(12)) == [149, 216, 10, 166, 252, 39, 185, 162, 64, 200, 0, 78])
        #expect(resized.count == 13 * 9 * 3)
    }

    @Test func theSameSizeIsUnchanged() {
        #expect(BicubicResampler.resize(Self.source, width: 10, height: 7, toWidth: 10, height: 7) == Self.source)
    }
}
