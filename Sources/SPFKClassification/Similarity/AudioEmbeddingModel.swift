// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKAudioBase
import SPFKSearch

/// An audio model's half that embeds sound, and the spectrogram input it was trained on.
public struct AudioEmbeddingModel: Sendable, Hashable {
    public let id: SimilarityProviderID

    /// The `.mlpackage`'s name inside the model folder, without its extension.
    public let packageName: String

    /// The spectrogram the model reads, of mono samples at its ``sampleRate``.
    public let spectrogram: SpectrogramConfiguration

    /// The samples one input covers.
    public let windowSampleCount: Int

    public let dimension: Int

    let inputName: String
    let outputName: String

    public var sampleRate: Double { spectrogram.sampleRate }

    /// CLAP `laion/larger_clap_general`, converted to 16-bit: ten seconds at 48 kHz as 1001 frames
    /// of 64 mel bands.
    public static let clap = AudioEmbeddingModel(
        id: SimilarityProviderID(identifier: "clap", version: "1"),
        packageName: "clap-audio-fp16",
        spectrogram: SpectrogramConfiguration(
            sampleRate: 48000,
            fftSize: 1024,
            hopSize: 480,
            window: .hann,
            bands: .mel(count: 64, minimumFrequency: 50, maximumFrequency: 14000),
            scaling: .decibels(reference: 1, floor: 1e-10)
        ),
        windowSampleCount: 480_000,
        dimension: 512,
        inputName: "input_features",
        outputName: "embedding"
    )

    /// The package inside `folder`.
    public func packageURL(in folder: URL) -> URL {
        folder.appendingPathComponent(packageName + ".mlpackage", isDirectory: true)
    }

    /// Whether `folder` holds this model's package. Says nothing about its checksums, which are
    /// the installer's.
    public func isInstalled(in folder: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: packageURL(in: folder).path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// One input's worth of `samples`, which are mono at ``sampleRate``.
    ///
    /// Less than a second is padded with silence to one. Less than the window is repeated as many
    /// whole times as fit and the rest left silent. More than the window keeps its middle.
    public func window(of samples: [Float]) -> [Float] {
        let length = windowSampleCount
        let second = Int(sampleRate)

        if samples.count > length {
            let start = (samples.count - length) / 2
            return Array(samples[start ..< start + length])
        }

        var excerpt = samples
        if excerpt.count < second {
            excerpt.append(contentsOf: repeatElement(0, count: second - excerpt.count))
        }

        var window: [Float] = []
        window.reserveCapacity(length)
        for _ in 0 ..< length / excerpt.count {
            window.append(contentsOf: excerpt)
        }
        window.append(contentsOf: repeatElement(0, count: length - window.count))
        return window
    }
}
