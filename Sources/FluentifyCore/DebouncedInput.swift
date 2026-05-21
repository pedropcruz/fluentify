import Foundation

/// Coalesces a burst of `update(text:)` calls into a single `onStable(text:)` callback
/// once the input has been quiet for the configured `debounce` window.
///
/// Used to drive Live Streaming Translation: each keystroke is an update; we want to
/// fire a Translation Request only after the user pauses typing.
///
/// Behaviour:
/// - `update(text:)`: restarts the timer; remembers the latest text
/// - `flush()`: fires `onStable` immediately with the latest text (e.g. paste-translate)
/// - `cancel()`: discards any pending fire without invoking the callback
@MainActor
public final class DebouncedInput {
    private let debounce: Duration
    private let onStable: @MainActor @Sendable (String) -> Void
    private var pendingTask: Task<Void, Never>?
    private var latestText: String = ""

    public init(
        debounce: Duration = .milliseconds(200),
        onStable: @escaping @MainActor @Sendable (String) -> Void
    ) {
        self.debounce = debounce
        self.onStable = onStable
    }

    public func update(text: String) {
        latestText = text
        pendingTask?.cancel()
        let debounce = self.debounce
        let onStable = self.onStable
        pendingTask = Task { @MainActor in
            try? await Task.sleep(for: debounce)
            if Task.isCancelled { return }
            onStable(text)
        }
    }

    public func flush() {
        pendingTask?.cancel()
        pendingTask = nil
        onStable(latestText)
    }

    public func cancel() {
        pendingTask?.cancel()
        pendingTask = nil
    }
}
