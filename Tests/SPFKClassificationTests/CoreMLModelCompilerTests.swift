// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreML
import Foundation
import SPFKBase
import SPFKBaseTesting
import SPFKTesting
import Testing

@testable import SPFKClassification

/// Compiling a model folder shared by two apps leaves one compiled model and nothing else.
@Suite(.tags(.file), .serialized, .enabled(if: SimilarityModelFixture.isInstalled, "no SigLIP 2 model installed"))
final class CoreMLModelCompilerTests: BinTestCase {
    /// A copy of the installed package in `bin`; a clone on APFS, so no 185 MB is written.
    private func copiedPackage() throws -> URL {
        let source = ImageEmbeddingModel.siglip2.packageURL(in: SimilarityModelFixture.folder)
        let copy = bin.appendingPathComponent(source.lastPathComponent, isDirectory: true)
        try FileManager.default.copyItem(at: source, to: copy)
        return copy
    }

    private func entries() throws -> Set<String> {
        try Set(FileManager.default.contentsOfDirectory(atPath: bin.path))
    }

    @Test func twoConcurrentCompilesLeaveOneCompiledModel() async throws {
        let package = try copiedPackage()

        async let first = CoreMLModelCompiler.compiledModel(for: package)
        async let second = CoreMLModelCompiler.compiledModel(for: package)
        let urls = try await [first, second]

        let compiled = CoreMLModelCompiler.compiledURL(for: package)
        #expect(urls == [compiled, compiled])
        #expect(try entries() == [package.lastPathComponent, compiled.lastPathComponent])
        _ = try await MLModel.load(contentsOf: compiled)
    }

    @Test func aCompiledModelIsReused() async throws {
        let package = try copiedPackage()
        let compiled = try await CoreMLModelCompiler.compiledModel(for: package)
        let created = try FileManager.default.attributesOfItem(atPath: compiled.path)[.creationDate] as? Date

        let again = try await CoreMLModelCompiler.compiledModel(for: package)
        let createdAgain = try FileManager.default.attributesOfItem(atPath: again.path)[.creationDate] as? Date

        #expect(again == compiled)
        #expect(created != nil && created == createdAgain)
    }

    /// Staging folders an interrupted compile left behind are removed once a day old.
    @Test func aCompileSweepsOnlyOldStagingFolders() async throws {
        let package = try copiedPackage()
        let compiled = CoreMLModelCompiler.compiledURL(for: package)
        let old = ".\(compiled.lastPathComponent)-OLD"
        let fresh = ".\(compiled.lastPathComponent)-NEW"

        for (name, age) in [(old, CoreMLModelCompiler.leftoverAge + 3_600), (fresh, 60)] {
            let url = bin.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: url.path)
        }

        _ = try await CoreMLModelCompiler.compiledModel(for: package)

        #expect(try entries() == [package.lastPathComponent, compiled.lastPathComponent, fresh])
    }

    @Test func aDamagedCompiledModelIsCompiledAgain() async throws {
        let package = try copiedPackage()
        let compiled = CoreMLModelCompiler.compiledURL(for: package)
        try FileManager.default.createDirectory(at: compiled, withIntermediateDirectories: false)

        let embedder = ImageEmbedder(folder: bin)
        try await embedder.load()

        #expect(FileManager.default.fileExists(atPath: compiled.appendingPathComponent("coremldata.bin").path))
        #expect(try entries() == [package.lastPathComponent, compiled.lastPathComponent])
    }
}
