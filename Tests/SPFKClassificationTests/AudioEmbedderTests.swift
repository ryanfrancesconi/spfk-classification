// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKSearch
import SPFKTesting
import Testing

@testable import SPFKClassification

/// The Swift spectrogram and the converted audio half reproduce PyTorch's audio vectors.
@Suite(.tags(.file, .exclusive), .serialized, .enabled(if: CLAPAudioFixture.isInstalled, "no CLAP audio model installed"))
final class AudioEmbedderTests {
    @Test func referencesWereRead() {
        #expect(CLAPAudioFixture.sounds.count == 2)
    }

    @Test(arguments: CLAPAudioFixture.sounds)
    func samplesMatchTheReferenceVector(sound: CLAPAudioFixture.Sound) async throws {
        let (samples, rate) = try CLAPAudioFixture.monoSamples(of: sound.url)
        try #require(rate == AudioEmbeddingModel.clap.sampleRate)

        let vector = try await CLAPAudioFixture.embedder.vector(forSamples: samples)

        let cosine = SimilarityModelFixture.cosine(vector.values, sound.reference)
        #expect(cosine >= 0.99, "cosine \(cosine)")
    }

    @Test func vectorIsUnitLengthOfTheModelsDimension() async throws {
        let (samples, _) = try CLAPAudioFixture.monoSamples(of: TestBundleResources.shared.tabla_wav)

        let vector = try await CLAPAudioFixture.embedder.vector(forSamples: samples)

        #expect(vector.dimension == AudioEmbeddingModel.clap.dimension)
        let length = vector.values.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
        #expect(abs(length - 1) < 1e-4)
    }

    /// A quarter of a second is padded and repeated rather than refused.
    @Test func aSoundUnderASecondHasAVector() async throws {
        let (samples, rate) = try CLAPAudioFixture.monoSamples(of: TestBundleResources.shared.tabla_wav)
        let short = Array(samples.prefix(Int(rate / 4)))

        let vector = try await CLAPAudioFixture.embedder.vector(forSamples: short)
        let whole = try await CLAPAudioFixture.embedder.vector(forSamples: samples)

        #expect(vector.dimension == AudioEmbeddingModel.clap.dimension)
        #expect(SimilarityModelFixture.cosine(vector.values, whole.values) < 0.9999)
    }

    @Test func excerptsAverageToTheMeanOfTheirVectors() async throws {
        let (tabla, _) = try CLAPAudioFixture.monoSamples(of: TestBundleResources.shared.tabla_wav)
        let (counting, _) = try CLAPAudioFixture.monoSamples(of: TestBundleResources.shared.counting_123456789bpm60_48k)
        let embedder = CLAPAudioFixture.embedder

        let mean = try await embedder.vector(forExcerpts: [tabla, counting])
        let expected = try await SimilarityVector(averaging: [embedder.vector(forSamples: tabla), embedder.vector(forSamples: counting)])

        #expect(SimilarityModelFixture.cosine(mean.values, expected.values) > 0.9999)
    }

    @Test func noSamplesThrows() async {
        await #expect(throws: AudioEmbeddingError.self) {
            _ = try await CLAPAudioFixture.embedder.vector(forSamples: [])
        }
        await #expect(throws: AudioEmbeddingError.self) {
            _ = try await CLAPAudioFixture.embedder.vector(forExcerpts: [])
        }
    }

    @Test func releaseDropsTheModelAndTheNextVectorReloads() async throws {
        let (samples, _) = try CLAPAudioFixture.monoSamples(of: TestBundleResources.shared.tabla_wav)
        let embedder = AudioEmbedder(folder: CLAPAudioFixture.folder)
        #expect(await !embedder.isLoaded)

        let before = try await embedder.vector(forSamples: samples)
        #expect(await embedder.isLoaded)

        await embedder.release()
        #expect(await !embedder.isLoaded)

        let after = try await embedder.vector(forSamples: samples)
        #expect(await embedder.isLoaded)
        #expect(SimilarityModelFixture.cosine(before.values, after.values) > 0.9999)
    }

    /// The load runs on and is kept, so the next call does not start a second one.
    @Test func aCancelledLoadThrowsAndKeepsTheModelLoading() async throws {
        let embedder = AudioEmbedder(folder: CLAPAudioFixture.folder)
        let loading = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await embedder.load()
        }

        await #expect(throws: CancellationError.self) { try await loading.value }
        #expect(await embedder.isLoaded)

        try await embedder.load()
    }

    @Test func concurrentVectorsEqualSerialOnes() async throws {
        let (samples, rate) = try CLAPAudioFixture.monoSamples(of: TestBundleResources.shared.counting_123456789bpm60_48k)
        let excerpts = (0 ..< 6).map { Array(samples[($0 * Int(rate)) ..< (($0 + 3) * Int(rate))]) }
        let embedder = CLAPAudioFixture.embedder

        var serial: [SimilarityVector] = []
        for excerpt in excerpts {
            try await serial.append(embedder.vector(forSamples: excerpt))
        }

        let concurrent = try await withThrowingTaskGroup(of: (Int, SimilarityVector).self) { group in
            for (index, excerpt) in excerpts.enumerated() {
                group.addTask { try await (index, embedder.vector(forSamples: excerpt)) }
            }
            return try await group.reduce(into: [Int: SimilarityVector]()) { $0[$1.0] = $1.1 }
        }

        #expect(concurrent.count == excerpts.count)
        for (index, vector) in concurrent {
            #expect(SimilarityModelFixture.cosine(vector.values, serial[index].values) > 0.9999, "excerpt \(index)")
        }
    }
}

@Suite(.tags(.file))
final class AudioEmbedderFailureTests: BinTestCase {
    @Test func missingModelThrows() async {
        let embedder = AudioEmbedder(folder: bin)

        await #expect(throws: AudioEmbeddingError.self) {
            _ = try await embedder.vector(forSamples: [Float](repeating: 0.1, count: 48000))
        }
        #expect(await !embedder.isLoaded)
    }
}
