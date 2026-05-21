import Foundation

/// Tracks whether Tower-Plus-9B is loaded in RAM and producing tokens.
///
/// State machine:
/// - Initial: `isWarm = false`, `isInColdStart = false`
/// - First request started (model still loading): `isInColdStart = true`
/// - First token received: `isWarm = true`, `isInColdStart = false`
/// - Subsequent requests after warm: gate stays warm; no cold-start UI again
@MainActor
@Observable
public final class ColdStartGate {
    public private(set) var isWarm: Bool = false
    public private(set) var isInColdStart: Bool = false

    public init() {}

    public func markRequestStarted() {
        if !isWarm {
            isInColdStart = true
        }
    }

    public func markFirstTokenReceived() {
        isWarm = true
        isInColdStart = false
    }

    /// Exit the cold-start phase without latching warm. Used when a Translation
    /// Request fails before producing any token (e.g. Ollama unreachable) — the
    /// UI must unblock so the user can act on the error, but the next request
    /// is still a cold start.
    public func markRequestFailed() {
        isInColdStart = false
    }
}
