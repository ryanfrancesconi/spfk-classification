// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import SPFKTesting
import Synchronization
import Testing

@testable import SPFKClassification

/// Quitting cancels a pass that may be waiting on a model load of minutes.
struct TaskValueUnlessCancelledTests {
    /// Fails at the deadline when the caller waits for the task instead of leaving.
    @Test func aCancelledCallerLeavesWhileTheTaskRunsOnForTheOthers() async throws {
        let (gate, opener) = AsyncStream.makeStream(of: Void.self)
        defer { opener.finish() }
        let load = Task<Int, any Error> {
            for await _ in gate {}
            return 7
        }
        let outcome = Mutex<Result<Int, any Error>?>(nil)

        let cancelled = Task {
            let result: Result<Int, any Error>
            do { result = try await .success(load.valueUnlessCancelled()) } catch { result = .failure(error) }
            outcome.withLock { $0 = result }
        }
        let other = Task { try await load.valueUnlessCancelled() }

        cancelled.cancel()
        try await waitUntil("the cancelled caller leaves") { outcome.withLock { $0 != nil } }
        #expect(throws: CancellationError.self) { try outcome.withLock { $0 }?.get() }

        opener.finish()
        #expect(try await other.value == 7)
    }

    @Test func theTasksOwnFailureReachesTheCaller() async {
        let load = Task<Int, any Error> { throw CocoaError(.fileReadCorruptFile) }
        await #expect(throws: CocoaError.self) { try await load.valueUnlessCancelled() }
    }
}
