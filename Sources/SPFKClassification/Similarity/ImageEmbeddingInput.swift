// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Accelerate
import CoreGraphics
import CoreML
import Foundation

/// A picture as an image model's input tensor: 1 x 3 x side x side, normalized per channel.
enum ImageEmbeddingInput {
    /// `image`'s pixels as 8-bit RGB, interleaved, in its own color space when that is RGB, so no
    /// color conversion happens. Alpha is dropped after compositing on black.
    static func rgbPixels(of image: CGImage) throws -> (pixels: [UInt8], width: Int, height: Int) {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { throw ImageEmbeddingError.unreadableImage }

        let colorSpace = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let colorSpace else { throw ImageEmbeddingError.unreadableImage }

        var rgbx = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = rgbx.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }

            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw ImageEmbeddingError.unreadableImage }

        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for i in 0 ..< width * height {
            rgb[i * 3] = rgbx[i * 4]
            rgb[i * 3 + 1] = rgbx[i * 4 + 1]
            rgb[i * 3 + 2] = rgbx[i * 4 + 2]
        }
        return (rgb, width, height)
    }

    /// The normalized planar values, red plane first, before conversion to the model's type.
    static func tensorValues(of image: CGImage, for model: ImageEmbeddingModel) throws -> [Float] {
        let (pixels, width, height) = try rgbPixels(of: image)
        let side = model.inputSize
        let resized = BicubicResampler.resize(pixels, width: width, height: height, toWidth: side, height: side)

        let plane = side * side
        var values = [Float](repeating: 0, count: plane * 3)
        for channel in 0 ..< 3 {
            let mean = model.mean[channel], deviation = model.deviation[channel]
            for i in 0 ..< plane {
                values[channel * plane + i] = (Float(resized[i * 3 + channel]) / 255 - mean) / deviation
            }
        }
        return values
    }

    /// `values` as a 16-bit multi-array of `model`'s input shape, converted with vImage, since Swift's
    /// `Float16` does not exist on Intel Macs.
    static func multiArray(_ values: [Float], for model: ImageEmbeddingModel) throws -> MLMultiArray {
        let side = model.inputSize
        return try multiArray(values, shape: [1, 3, side, side])
    }

    /// `values` as a 16-bit multi-array of `shape`.
    static func multiArray(_ values: [Float], shape: [Int]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .float16)
        guard values.count == array.count else { throw ImageEmbeddingError.unexpectedOutput }

        try array.withUnsafeMutableBytes { pointer, _ in
            try convert(values, toHalfAt: pointer)
        }
        return array
    }

    /// The model's output as `Float`, whichever of the two float widths it holds.
    static func floats(of array: MLMultiArray) throws -> [Float] {
        guard array.strides.last?.intValue == 1 else { throw ImageEmbeddingError.unexpectedOutput }

        switch array.dataType {
        case .float32:
            return array.withUnsafeBytes { Array($0.bindMemory(to: Float.self).prefix(array.count)) }

        case .float16:
            var out = [Float](repeating: 0, count: array.count)
            try array.withUnsafeBytes { half in
                try out.withUnsafeMutableBytes { full in
                    var source = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: half.baseAddress), height: 1, width: vImagePixelCount(array.count), rowBytes: array.count * 2)
                    var destination = vImage_Buffer(data: full.baseAddress, height: 1, width: vImagePixelCount(array.count), rowBytes: array.count * 4)
                    guard vImageConvert_Planar16FtoPlanarF(&source, &destination, 0) == kvImageNoError else {
                        throw ImageEmbeddingError.unexpectedOutput
                    }
                }
            }
            return out

        default:
            throw ImageEmbeddingError.unexpectedOutput
        }
    }

    private static func convert(_ values: [Float], toHalfAt pointer: UnsafeMutableRawBufferPointer) throws {
        var values = values
        let count = values.count
        try values.withUnsafeMutableBytes { full in
            var source = vImage_Buffer(data: full.baseAddress, height: 1, width: vImagePixelCount(count), rowBytes: count * 4)
            var destination = vImage_Buffer(data: pointer.baseAddress, height: 1, width: vImagePixelCount(count), rowBytes: count * 2)
            guard vImageConvert_PlanarFtoPlanar16F(&source, &destination, 0) == kvImageNoError else {
                throw ImageEmbeddingError.unexpectedOutput
            }
        }
    }
}
