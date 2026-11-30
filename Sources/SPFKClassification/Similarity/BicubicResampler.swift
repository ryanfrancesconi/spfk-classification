// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation

/// Resizes 8-bit RGB pixels the way Pillow's `Image.resize(_, BICUBIC)` does: a separable cubic
/// (a = -0.5) widened by the scale factor when reducing, horizontal pass first, both passes in
/// 22-bit fixed point with an 8-bit image between them.
///
/// The image models were trained and checked on Pillow's resize, so their vectors depend on
/// reproducing it rather than on any good resize.
enum BicubicResampler {
    private static let precisionBits = 32 - 8 - 2

    /// `pixels` is `width * height * 3` bytes, RGB interleaved; the result is the same layout at the new size.
    static func resize(_ pixels: [UInt8], width: Int, height: Int, toWidth outWidth: Int, height outHeight: Int) -> [UInt8] {
        precondition(pixels.count == width * height * 3 && outWidth > 0 && outHeight > 0)

        let vertical = Coefficients(inSize: height, outSize: outHeight)

        guard outWidth != width else {
            return outHeight == height ? pixels : verticalPass(pixels, width: width, coefficients: vertical, rowOffset: 0)
        }

        // Only the rows the vertical pass reads are resized.
        let firstRow = vertical.bounds[0].start
        let lastRow = vertical.bounds[outHeight - 1].start + vertical.bounds[outHeight - 1].count
        let resized = horizontal(pixels, width: width, rows: firstRow ..< lastRow, outWidth: outWidth)

        return outHeight == height ? resized : verticalPass(resized, width: outWidth, coefficients: vertical, rowOffset: firstRow)
    }

    private static func horizontal(_ pixels: [UInt8], width: Int, rows: Range<Int>, outWidth: Int) -> [UInt8] {
        let coefficients = Coefficients(inSize: width, outSize: outWidth)
        var out = [UInt8](repeating: 0, count: outWidth * rows.count * 3)

        pixels.withUnsafeBufferPointer { input in
            out.withUnsafeMutableBufferPointer { output in
                for (row, y) in rows.enumerated() {
                    let inRow = y * width * 3
                    let outRow = row * outWidth * 3

                    for x in 0 ..< outWidth {
                        let bound = coefficients.bounds[x]
                        let k = x * coefficients.size
                        var r = 1 << (precisionBits - 1), g = r, b = r

                        for i in 0 ..< bound.count {
                            let weight = coefficients.weights[k + i]
                            let p = inRow + (bound.start + i) * 3
                            r += Int(input[p]) * weight
                            g += Int(input[p + 1]) * weight
                            b += Int(input[p + 2]) * weight
                        }

                        output[outRow + x * 3] = clip8(r)
                        output[outRow + x * 3 + 1] = clip8(g)
                        output[outRow + x * 3 + 2] = clip8(b)
                    }
                }
            }
        }
        return out
    }

    /// `rowOffset` is the source row that `pixels` begins at.
    private static func verticalPass(_ pixels: [UInt8], width: Int, coefficients: Coefficients, rowOffset: Int) -> [UInt8] {
        let outHeight = coefficients.bounds.count
        var out = [UInt8](repeating: 0, count: width * outHeight * 3)

        pixels.withUnsafeBufferPointer { input in
            out.withUnsafeMutableBufferPointer { output in
                for y in 0 ..< outHeight {
                    let bound = coefficients.bounds[y]
                    let k = y * coefficients.size

                    for x in 0 ..< width {
                        var r = 1 << (precisionBits - 1), g = r, b = r

                        for i in 0 ..< bound.count {
                            let weight = coefficients.weights[k + i]
                            let p = ((bound.start - rowOffset + i) * width + x) * 3
                            r += Int(input[p]) * weight
                            g += Int(input[p + 1]) * weight
                            b += Int(input[p + 2]) * weight
                        }

                        let o = (y * width + x) * 3
                        output[o] = clip8(r)
                        output[o + 1] = clip8(g)
                        output[o + 2] = clip8(b)
                    }
                }
            }
        }
        return out
    }

    private static func clip8(_ value: Int) -> UInt8 {
        let shifted = value >> precisionBits
        return UInt8(clamping: max(0, min(255, shifted)))
    }

    private static func cubic(_ value: Double) -> Double {
        let a = -0.5
        let x = abs(value)
        if x < 1 { return ((a + 2) * x - (a + 3)) * x * x + 1 }
        if x < 2 { return (((x - 5) * x + 8) * x - 4) * a }
        return 0
    }

    /// Per output pixel, the first source pixel and how many contribute, with their fixed-point weights.
    private struct Coefficients {
        let size: Int
        let bounds: [(start: Int, count: Int)]
        let weights: [Int]

        init(inSize: Int, outSize: Int) {
            let scale = Double(inSize) / Double(outSize)
            let filterScale = max(scale, 1)
            let support = 2 * filterScale
            size = Int(support.rounded(.up)) * 2 + 1

            var bounds: [(start: Int, count: Int)] = []
            var weights = [Int](repeating: 0, count: outSize * size)
            bounds.reserveCapacity(outSize)

            for out in 0 ..< outSize {
                let center = (Double(out) + 0.5) * scale
                let start = max(Int(center - support + 0.5), 0)
                let count = min(Int(center + support + 0.5), inSize) - start

                var kernel = (0 ..< count).map { cubic((Double($0 + start) - center + 0.5) / filterScale) }
                let total = kernel.reduce(0, +)
                if total != 0 { kernel = kernel.map { $0 / total } }

                for (i, weight) in kernel.enumerated() {
                    let fixed = weight * Double(1 << precisionBits)
                    weights[out * size + i] = Int(weight < 0 ? fixed - 0.5 : fixed + 0.5)
                }
                bounds.append((start, count))
            }

            self.bounds = bounds
            self.weights = weights
        }
    }
}
