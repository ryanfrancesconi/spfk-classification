import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A blue gradient under soft white ellipses, which Vision labels "cloudy" (about 0.48).
/// Drawn from a fixed seed, so every run is the same image.
enum CloudySkyFixture {
    enum Error: Swift.Error { case render }

    /// Writes the image as a PNG in the temporary directory. The caller removes it.
    static func write() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")

        guard let image = render(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw Error.render }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Error.render }

        return url
    }

    private static func render() -> CGImage? {
        let width = 512, height = 384

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let gradient = CGGradient(
                  colorsSpace: space,
                  colors: [
                      CGColor(red: 0.25, green: 0.5, blue: 0.9, alpha: 1),
                      CGColor(red: 0.6, green: 0.8, blue: 1, alpha: 1),
                  ] as CFArray,
                  locations: [0, 1]
              )
        else { return nil }

        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: .zero, options: [])

        var seed: UInt64 = 42
        func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / Double(1 << 53)
        }

        for _ in 0 ..< 500 {
            let x = random() * Double(width), y = random() * Double(height)
            let radius = 15 + random() * 50
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.12 + random() * 0.25))
            context.fillEllipse(in: CGRect(x: x - radius * 1.6, y: y - radius * 0.7, width: radius * 3.2, height: radius * 1.4))
        }

        return context.makeImage()
    }
}
