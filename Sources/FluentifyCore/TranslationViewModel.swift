import Foundation
import OllamaClient

/// Owns the state of the Translation Panel. Drives Live Streaming Translation: each
/// stable input state (after `debounceInterval` of idle keyboard) automatically
/// triggers a Translation Request whose deltas accumulate into `outputText`. A new
/// Translation Request cancels any in-flight one so the user only ever sees the
/// translation of their latest stable input.
///
/// Evolution map:
/// - T3: hardcoded EN→PT, manual button
/// - T4: auto-detect direction
/// - T5+T6 (this): debounced live streaming + cancel-previous (merged: T5 alone is broken)
/// - T7: cold-start gating
@MainActor
@Observable
public final class TranslationViewModel {
    public var inputText: String = "" {
        didSet {
            let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                currentTask?.cancel()
                outputText = ""
                errorMessage = nil
                isTranslating = false
                lastTranslatedTrimmedInput = nil
            } else {
                // Detector takes over the moment real content arrives. Drop any
                // sticky picker selection so it can't resurface if the user
                // clears the field later.
                emptyInputSourceOverride = nil
            }
            debouncer?.update(text: inputText)
        }
    }
    public var outputText: String = ""
    /// Actionable English message when the most recent Translation Request failed
    /// with a known `FluentifyError`. `nil` when no error is active. Cleared at the
    /// start of each new Translation Request.
    public private(set) var errorMessage: String?
    /// True while a Translation Request is in flight. The View uses this to
    /// disable swap, language pickers, and Copy — flipping direction or copying
    /// a partial output mid-stream is never useful.
    public private(set) var isTranslating: Bool = false
    public let gate: ColdStartGate

    /// Sticky picker pre-selection that only applies while `inputText` is empty.
    /// Lets the user dial in PT or EN before typing. As soon as content arrives
    /// the detector wins and this is cleared.
    private var emptyInputSourceOverride: Language?

    /// Trimmed input of the last Translation Request that ran to completion.
    /// Used to skip the request when a new debounce fire would translate
    /// identical content (e.g. trailing whitespace). Cleared when the user
    /// clears the input or when a request fails.
    private var lastTranslatedTrimmedInput: String?

    public var detectedSourceLanguage: Language {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty, let override = emptyInputSourceOverride {
            return override
        }
        return detector.detect(inputText)
    }
    public var derivedTargetLanguage: Language {
        detectedSourceLanguage == .en ? .pt : .en
    }

    /// Round-trip: moves the produced `outputText` back into `inputText` so the
    /// detector picks up the new language on the next keystroke and the
    /// translation flows in the reverse direction. With no output yet, swap is
    /// a no-op — the detector is the only source of truth for direction.
    public func swapDirection() {
        let pendingOutput = outputText
        let hasOutputToReverse = !pendingOutput
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasOutputToReverse else { return }
        outputText = ""
        inputText = pendingOutput
        debouncer?.flush()  // re-translate now with the new direction
    }

    /// Returns the panel to a clean slate. Cancels any in-flight Translation Request
    /// and clears input, output, and error. Called when the user presses Esc / ⌘W,
    /// so reopening via the menu bar shows a blank panel ready for the next thought.
    public func dismiss() {
        currentTask?.cancel()
        inputText = ""
        outputText = ""
        errorMessage = nil
    }

    /// Header dropdown callback. Two modes:
    /// - Input empty: the pick is a sticky pre-selection so the user can dial
    ///   in direction before typing. Detector takes over on first keystroke.
    /// - Input has content: same language is a no-op; the other language is a
    ///   round-trip request that delegates to `swapDirection()`.
    public func selectSourceLanguage(_ lang: Language) {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            emptyInputSourceOverride = lang
            return
        }
        guard lang != detectedSourceLanguage else { return }
        swapDirection()
    }

    /// Header dropdown callback for the target side. With only two languages, the
    /// target is always the opposite of the source — so picking a target is just
    /// `selectSourceLanguage(opposite)`. Same no-op-if-equal semantics.
    public func selectTargetLanguage(_ lang: Language) {
        let desiredSource: Language = lang == .en ? .pt : .en
        selectSourceLanguage(desiredSource)
    }

    private let translator: any TranslatorProtocol
    private let detector: SourceLanguageDetector
    private var debouncer: DebouncedInput?

    /// Monotonic counter: incremented on every new Translation Request. The currently
    /// running consumer loop carries its own generation and ignores yielded deltas
    /// once a newer generation has started, even if cancellation hasn't yet
    /// propagated through the underlying URLSession task.
    private var generation: Int = 0
    private var currentTask: Task<Void, Never>?

    public init(
        translator: any TranslatorProtocol,
        detector: SourceLanguageDetector = SourceLanguageDetector(),
        gate: ColdStartGate = ColdStartGate(),
        debounceInterval: Duration = .milliseconds(200)
    ) {
        self.translator = translator
        self.detector = detector
        self.gate = gate
        self.debouncer = DebouncedInput(debounce: debounceInterval) { [weak self] stableText in
            self?.kickOffTranslation(for: stableText)
        }
    }

    /// Launch-time warm-up. Loads Tower-Plus-9B into RAM before the user types
    /// so the painful first-token wait is paid silently in the background.
    /// Latches the gate to warm on success; surfaces actionable errors via the
    /// existing `errorMessage` banner on failure so the user knows Ollama is
    /// unreachable or the model isn't pulled.
    public func warmUp() async throws {
        do {
            try await translator.warmUp()
            gate.markFirstTokenReceived()
        } catch let fluentifyError as FluentifyError {
            errorMessage = fluentifyError.userFacingMessage
            throw fluentifyError
        }
    }

    /// Public hook (kept for tests + paste-translate). Translates the current `inputText`.
    public func translate() async {
        kickOffTranslation(for: inputText)
        await currentTask?.value
    }

    private func kickOffTranslation(for stableText: String) {
        currentTask?.cancel()
        generation &+= 1
        let myGeneration = generation
        currentTask = Task { @MainActor [weak self] in
            await self?.consumeStream(stableText: stableText, myGeneration: myGeneration)
        }
    }

    private func consumeStream(stableText: String, myGeneration: Int) async {
        let trimmed = stableText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            outputText = ""
            return
        }
        // Cosmetic edits that leave the trimmed input identical (trailing
        // whitespace, extra newlines) reuse the already-streamed output.
        // Saves a full Tower+ forward pass + KV-cache rebuild per keystroke.
        if trimmed == lastTranslatedTrimmedInput { return }
        outputText = ""
        errorMessage = nil
        isTranslating = true
        defer {
            // Only the active generation owns the flag — stale tasks must not
            // clear it after a newer Request has already begun.
            if myGeneration == generation { isTranslating = false }
        }
        let source = detector.detect(stableText)
        let target: Language = source == .en ? .pt : .en
        let stream = translator.translate(
            input: stableText,
            sourceLanguage: source,
            targetLanguage: target
        )
        gate.markRequestStarted()
        do {
            for try await delta in stream {
                // Stale generation? Drop the delta and exit — a newer Request has
                // already taken over the output area.
                guard myGeneration == generation else { return }
                gate.markFirstTokenReceived()
                outputText += delta
            }
            if myGeneration == generation {
                lastTranslatedTrimmedInput = trimmed
            }
        } catch let fluentifyError as FluentifyError {
            guard myGeneration == generation else { return }
            errorMessage = fluentifyError.userFacingMessage
            gate.markRequestFailed()
        } catch {
            // CancellationError (when a newer Request preempted us) is silently
            // swallowed — the new request has already cleared the error state.
        }
    }
}
