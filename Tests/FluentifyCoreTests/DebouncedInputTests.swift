import Foundation
import XCTest
@testable import FluentifyCore

@MainActor
final class DebouncedInputTests: XCTestCase {

    /// A single `update(text:)` followed by enough wall-clock idle time triggers
    /// `onStable(text:)` exactly once with that text.
    func test_firesOnStableAfterDebounceWindow() async throws {
        let observed = Box<[String]>([])
        let debouncer = DebouncedInput(debounce: .milliseconds(30)) { text in
            observed.value.append(text)
        }

        debouncer.update(text: "a")
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(observed.value, ["a"])
    }

    /// A burst of `update(text:)` calls inside the debounce window collapses into a
    /// single `onStable` call with the **latest** text only — earlier values are dropped.
    func test_collapsesRapidUpdatesIntoSingleFireWithLatestText() async throws {
        let observed = Box<[String]>([])
        let debouncer = DebouncedInput(debounce: .milliseconds(30)) { text in
            observed.value.append(text)
        }

        debouncer.update(text: "a")
        debouncer.update(text: "ab")
        debouncer.update(text: "abc")
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(observed.value, ["abc"])
    }

    /// `flush()` fires `onStable` synchronously with the latest text, bypassing the
    /// debounce window — used for paste-translate so the user doesn't wait 200ms.
    func test_flushFiresImmediatelyWithLatestText() async throws {
        let observed = Box<[String]>([])
        let debouncer = DebouncedInput(debounce: .milliseconds(30)) { text in
            observed.value.append(text)
        }

        debouncer.update(text: "pasted")
        debouncer.flush()

        XCTAssertEqual(observed.value, ["pasted"], "flush must fire synchronously")

        // Wait past the debounce window — there must NOT be a second fire from the
        // task that was scheduled by `update`.
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(observed.value, ["pasted"], "flush must cancel the pending fire")
    }

    /// `cancel()` discards a pending fire — `onStable` is never called.
    func test_cancelDiscardsPendingFire() async throws {
        let observed = Box<[String]>([])
        let debouncer = DebouncedInput(debounce: .milliseconds(30)) { text in
            observed.value.append(text)
        }

        debouncer.update(text: "x")
        debouncer.cancel()
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(observed.value, [])
    }
}

// MARK: - Helpers

/// Reference-type wrapper so the test can capture-by-reference inside the @Sendable
/// callback without warnings. The whole test is @MainActor so concurrent mutation
/// isn't a real concern.
private final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
