import Foundation
import XCTest
@testable import FluentifyCore

@MainActor
final class ColdStartGateTests: XCTestCase {

    /// A freshly-created gate is cold — Tower+ has not yet produced any token.
    func test_isInitiallyCold() {
        let gate = ColdStartGate()
        XCTAssertFalse(gate.isWarm)
    }

    /// `markRequestStarted` alone does NOT warm the gate — the model could still
    /// be loading from disk to RAM. We only consider it warm once it has actually
    /// emitted a token.
    func test_remainsCold_whenRequestStarted_butNoTokenYet() {
        let gate = ColdStartGate()
        gate.markRequestStarted()
        XCTAssertFalse(gate.isWarm)
    }

    /// Once the first token has been observed, the gate latches to warm and stays
    /// warm even when subsequent requests start.
    func test_latchesToWarm_onceFirstTokenReceived() {
        let gate = ColdStartGate()
        gate.markRequestStarted()
        gate.markFirstTokenReceived()
        XCTAssertTrue(gate.isWarm)

        // New request starts — must not flip back to cold.
        gate.markRequestStarted()
        XCTAssertTrue(gate.isWarm, "gate must not regress from warm to cold")
    }

    /// When a request fails before the first token (e.g. Ollama unreachable),
    /// `markRequestFailed` exits the cold-start phase WITHOUT latching the gate
    /// to warm — input must unlock so the user can fix the underlying problem
    /// and retry, but the next request is still a cold start.
    func test_markRequestFailedExitsColdStartWithoutLatchingWarm() {
        let gate = ColdStartGate()
        gate.markRequestStarted()
        XCTAssertTrue(gate.isInColdStart)

        gate.markRequestFailed()

        XCTAssertFalse(gate.isInColdStart, "cold-start overlay must clear on failure")
        XCTAssertFalse(gate.isWarm, "failure must NOT latch warm — retry is still a cold start")
    }

    /// `isInColdStart` is true only between `markRequestStarted` and the first
    /// token, and only the first time. It drives the "preparing model" UI overlay.
    func test_isInColdStart_onlyDuringFirstWarmingPhase() {
        let gate = ColdStartGate()
        XCTAssertFalse(gate.isInColdStart, "no request yet → not in cold start")

        gate.markRequestStarted()
        XCTAssertTrue(gate.isInColdStart, "request started, no token → cold start active")

        gate.markFirstTokenReceived()
        XCTAssertFalse(gate.isInColdStart, "first token arrived → cold start over")

        // Subsequent requests are not cold starts anymore.
        gate.markRequestStarted()
        XCTAssertFalse(gate.isInColdStart, "already warm → no further cold start")
    }
}
