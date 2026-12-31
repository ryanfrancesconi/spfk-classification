// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-classification

import Foundation
import Synchronization

extension Task where Failure == any Error {
    /// The task's value, or `CancellationError` as soon as the caller is cancelled, where `value`
    /// would wait for the task to end. The task runs on for its other callers.
    func valueUnlessCancelled() async throws -> Success {
        let waiter = Waiter<Success>()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiter.wait(with: continuation)
                Task<Void, Never> { await waiter.finish(with: result) }
            }
        } onCancel: {
            waiter.finish(with: .failure(_Concurrency.CancellationError()))
        }
    }
}

/// Resumes one continuation with whichever result arrives first, before or after it is set.
private final class Waiter<Success: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<Success, any Error>?
        var result: Result<Success, any Error>?
    }

    private let state = Mutex(State())

    func wait(with continuation: CheckedContinuation<Success, any Error>) {
        let result = state.withLock { state in
            if state.result == nil { state.continuation = continuation }
            return state.result
        }
        if let result { continuation.resume(with: result) }
    }

    func finish(with result: Result<Success, any Error>) {
        let continuation = state.withLock { state -> CheckedContinuation<Success, any Error>? in
            guard state.result == nil else { return nil }
            state.result = result
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume(with: result)
    }
}
