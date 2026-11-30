// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import CoreML
import Foundation
import SPFKBase

/// Compiles a downloaded `.mlpackage` once, beside itself, for every app that shares the folder.
public enum CoreMLModelCompiler {
    /// `<name>.mlmodelc` beside `packageURL`, compiled on first use.
    ///
    /// The compiled model is built under a temporary name in the same folder and renamed into
    /// place, so a partial one is never visible, and two processes compiling at once both end with
    /// the one that was renamed first.
    public static func compiledModel(for packageURL: URL) async throws -> URL {
        let destination = compiledURL(for: packageURL)
        if FileManager.default.fileExists(atPath: destination.path) { return destination }

        return try await compile(packageURL, to: destination)
    }

    /// Removes a compiled model that failed to load, then compiles it again.
    public static func recompiledModel(for packageURL: URL) async throws -> URL {
        let destination = compiledURL(for: packageURL)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        return try await compile(packageURL, to: destination)
    }

    public static func compiledURL(for packageURL: URL) -> URL {
        packageURL.deletingPathExtension().appendingPathExtension("mlmodelc")
    }

    private static func compile(_ packageURL: URL, to destination: URL) async throws -> URL {
        let compiled = try await MLModel.compileModel(at: packageURL)
        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent)-\(UUID().uuidString)", isDirectory: true)

        defer {
            for leftover in [compiled, staging] where FileManager.default.fileExists(atPath: leftover.path) {
                do {
                    try FileManager.default.removeItem(at: leftover)
                } catch {
                    Log.error("Couldn't remove \(leftover.path): \(error)")
                }
            }
        }

        // The compiler writes to the temporary directory, which may be another volume.
        try FileManager.default.moveItem(at: compiled, to: staging)

        do {
            try FileManager.default.moveItem(at: staging, to: destination)
        } catch where FileManager.default.fileExists(atPath: destination.path) {
            // Another process renamed its copy first.
        }
        return destination
    }
}
