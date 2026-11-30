// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import AVFAudio
import Foundation
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The installed CLAP model the audio model tests run against, and fixtures with their references.
///
/// The folder is the shared one the apps install into, or `SPFK_SIMILARITY_MODEL_FOLDER`. Without
/// the audio half there the model tests are skipped.
enum CLAPAudioFixture {
    static let folder = SimilarityModelFixture.modelFolder(named: "clap-1")

    static var isInstalled: Bool { AudioEmbeddingModel.clap.isInstalled(in: folder) }

    /// One embedder for the run, so the model loads once.
    static let embedder = AudioEmbedder(folder: folder)

    struct Sound: Sendable, CustomTestStringConvertible {
        let url: URL
        /// PyTorch's vector (CPU, 32-bit) for the whole file as one excerpt, through
        /// `ClapProcessor`; unit length.
        let reference: [Float]

        var testDescription: String { url.lastPathComponent }
    }

    /// Fixtures already at the model's rate, so their samples are the reference's samples.
    static let sounds: [Sound] = {
        let urls = [TestBundleResources.shared.tabla_wav, TestBundleResources.shared.counting_123456789bpm60_48k]
        guard let file = Bundle.module.url(forResource: "CLAPAudioFixtureVectors", withExtension: "f32"),
              let data = try? Data(contentsOf: file)
        else { return [] }

        let values = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let dimension = AudioEmbeddingModel.clap.dimension
        guard values.count == urls.count * dimension else { return [] }

        return urls.enumerated().map { index, url in
            Sound(url: url, reference: Array(values[index * dimension ..< (index + 1) * dimension]))
        }
    }()

    /// `url`'s frames as mono, the mean of its channels, with its rate.
    static func monoSamples(of url: URL) throws -> (samples: [Float], sampleRate: Double) {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channels = try #require(buffer.floatChannelData)

        let count = Int(buffer.frameLength), channelCount = Int(buffer.format.channelCount)
        let samples = (0 ..< count).map { frame in
            (0 ..< channelCount).reduce(Float(0)) { $0 + channels[$1][frame] } / Float(channelCount)
        }
        return (samples, file.processingFormat.sampleRate)
    }
}
