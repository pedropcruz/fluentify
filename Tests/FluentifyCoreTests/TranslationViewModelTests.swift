import Foundation
import XCTest
@testable import FluentifyCore
import OllamaClient

@MainActor
final class TranslationViewModelTests: XCTestCase {

    /// When the user has typed input and triggers `translate()`, the view model accumulates
    /// the deltas yielded by the translator into `outputText`, in order.
    func test_accumulatesStreamDeltasIntoOutputText_whenInputIsNonEmpty() async throws {
        let fake = FakeTranslator(deltas: ["Ei", ", ", "podes", " avisar-me?"])
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.inputText = "Hey, can you ping me?"

        await viewModel.translate()

        XCTAssertEqual(viewModel.outputText, "Ei, podes avisar-me?")
    }

    /// Calling `translate()` clears any previous output before streaming the new one —
    /// the new output replaces, never concatenates.
    func test_clearsOutputBeforeStreaming_whenTranslateCalledAgain() async throws {
        let fake = FakeTranslator(deltas: ["new", " output"])
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.outputText = "stale output from a previous translation"
        viewModel.inputText = "Anything"

        await viewModel.translate()

        XCTAssertEqual(viewModel.outputText, "new output")
    }

    /// Real bilingual reverse: once a translation has streamed, swap takes the
    /// produced output back to the input field and re-runs in the opposite
    /// direction. Lets the user round-trip a phrase or continue editing the
    /// translated version without retyping it by hand.
    func test_swapDirectionMovesOutputToInputAndRetranslatesInReverse() async throws {
        let scripted = ScriptedTranslator(outcomes: [
            .success(["Olá", " mundo"]),
            .success(["Hi", " again"]),
        ])
        let viewModel = TranslationViewModel(
            translator: scripted,
            debounceInterval: .milliseconds(20)
        )

        viewModel.inputText = "Hello world"
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(viewModel.outputText, "Olá mundo", "first translation streamed")

        viewModel.swapDirection()

        XCTAssertEqual(viewModel.inputText, "Olá mundo", "previous output moved to input")
        XCTAssertEqual(viewModel.outputText, "", "output cleared until reverse translation streams")
        XCTAssertEqual(viewModel.detectedSourceLanguage, .pt, "override forces PT as new source")

        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(viewModel.outputText, "Hi again", "reverse translation streamed in")
    }

    /// `isTranslating` is the View's hook to disable swap, dropdowns, and Copy
    /// while a Translation Request is in flight — flipping direction mid-stream
    /// produces garbled output, so the chrome locks until the stream resolves.
    func test_isTranslating_reflectsInFlightRequest() async throws {
        let translator = DelayingFakeTranslator(scriptsByInput: [
            "Hello": [(delay: .milliseconds(80), text: "Olá")],
        ])
        let viewModel = TranslationViewModel(
            translator: translator,
            debounceInterval: .milliseconds(20)
        )

        XCTAssertFalse(viewModel.isTranslating, "idle before any request")

        viewModel.inputText = "Hello"
        // Past debounce (20 ms) but mid-stream (delta lands at ~80 ms).
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertTrue(viewModel.isTranslating, "in-flight while stream is open")

        // Past the delta + stream completion.
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(viewModel.isTranslating, "cleared after stream finishes")
    }

    /// Trailing whitespace and other cosmetic edits that leave the trimmed input
    /// semantically identical must not trigger a second Translation Request.
    /// Re-translating the same content burns Ollama compute, drops the KV cache
    /// from Tower+ (no prefix reuse), and flickers the output area for no gain.
    func test_consumeStream_skipsReTranslation_whenTrimmedInputUnchanged() async throws {
        let scripted = ScriptedTranslator(outcomes: [
            .success(["Olá", " mundo"]),
        ])
        let viewModel = TranslationViewModel(
            translator: scripted,
            debounceInterval: .milliseconds(20)
        )

        viewModel.inputText = "Hello world"
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(viewModel.outputText, "Olá mundo", "first translation streamed")

        // Trailing space — trimmed is identical. Must not consume the next
        // ScriptedTranslator outcome (which is empty) and wipe the output.
        viewModel.inputText = "Hello world "
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(
            viewModel.outputText, "Olá mundo",
            "no second translator call when trimmed input is identical"
        )
    }

    /// Launch warm-up: as soon as the app opens, the View kicks off a no-op
    /// request so Tower-Plus-9B loads into RAM. By the time the user types,
    /// `gate.isWarm` is already latched and the painful 5–15 s cold start is
    /// invisible. If warm-up fails, the gate stays cold (next real request
    /// still has the option to surface the error).
    func test_warmUp_latchesGateWarmWithoutVisibleColdStart() async throws {
        let fake = FakeTranslator(deltas: [])
        let viewModel = TranslationViewModel(translator: fake)

        XCTAssertFalse(viewModel.gate.isWarm, "gate cold before warm-up")

        try await viewModel.warmUp()

        XCTAssertTrue(viewModel.gate.isWarm, "warm-up latches the gate")
        XCTAssertFalse(viewModel.gate.isInColdStart,
                       "warm-up doesn't surface as a visible cold start")
    }

    /// While the input is empty the picker is a sticky pre-selection — the user
    /// can dial in PT or EN before typing. The moment they type real content,
    /// the detector takes over: the sticky pick is discarded so it doesn't
    /// resurface if the user clears the field later.
    func test_selectSourceLanguage_whileInputIsEmpty_isStickyUntilUserTypes() {
        let fake = FakeTranslator(deltas: [])
        let viewModel = TranslationViewModel(translator: fake)

        XCTAssertEqual(viewModel.detectedSourceLanguage, .en,
                       "detector default for empty input")

        viewModel.selectSourceLanguage(.pt)
        XCTAssertEqual(viewModel.detectedSourceLanguage, .pt,
                       "picker is sticky while input is empty")
        XCTAssertEqual(viewModel.derivedTargetLanguage, .en)

        viewModel.inputText = "Hello world"
        XCTAssertEqual(viewModel.detectedSourceLanguage, .en,
                       "detector overrides the sticky pick once content arrives")

        viewModel.inputText = ""
        XCTAssertEqual(viewModel.detectedSourceLanguage, .en,
                       "sticky pick does not resurface after the user has typed")
    }

    /// Detector always wins over a stale picker selection. If the user picks a
    /// language via the dropdown and then types content in the other language,
    /// the detector must reassert the real source on every keystroke — no sticky
    /// manual override survives a change of content.
    func test_detectorAlwaysWinsOverPriorPickerSelection() {
        let fake = FakeTranslator(deltas: [])
        let viewModel = TranslationViewModel(translator: fake)

        // User picks PT via the source dropdown while the input is empty.
        viewModel.selectSourceLanguage(.pt)

        // Then types unambiguously English content.
        viewModel.inputText = "Hello world"

        XCTAssertEqual(
            viewModel.detectedSourceLanguage, .en,
            "detector must override the earlier picker selection on new content"
        )
        XCTAssertEqual(viewModel.derivedTargetLanguage, .pt)
    }

    /// Language pickers in the header call `selectSourceLanguage(_:)`. Picking the
    /// language that is already effective must be a no-op — no swap, no extra
    /// translator call, no input/output mutation. Only when the user picks the
    /// *other* language does the reverse-translation flow kick in.
    func test_selectSourceLanguageWithCurrentLanguageIsNoOp() async throws {
        let scripted = ScriptedTranslator(outcomes: [
            .success(["Olá", " mundo"]),
        ])
        let viewModel = TranslationViewModel(
            translator: scripted,
            debounceInterval: .milliseconds(20)
        )

        viewModel.inputText = "Hello world"
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(viewModel.outputText, "Olá mundo")
        XCTAssertEqual(viewModel.detectedSourceLanguage, .en)

        // User picks EN on the source dropdown — already the effective source.
        viewModel.selectSourceLanguage(.en)

        XCTAssertEqual(viewModel.inputText, "Hello world", "input unchanged")
        XCTAssertEqual(viewModel.outputText, "Olá mundo", "output unchanged")
        XCTAssertEqual(viewModel.detectedSourceLanguage, .en, "direction unchanged")
    }

    /// The view model exposes the detected source language for the current input,
    /// and derives the target as the opposite. EN ↔ PT-PT only.
    func test_exposesDetectedSourceAndDerivedTarget() {
        let fake = FakeTranslator(deltas: [])
        let viewModel = TranslationViewModel(translator: fake)

        viewModel.inputText = "Hello world"
        XCTAssertEqual(viewModel.detectedSourceLanguage, .en)
        XCTAssertEqual(viewModel.derivedTargetLanguage, .pt)

        viewModel.inputText = "ola, podes confirmar isto?"
        XCTAssertEqual(viewModel.detectedSourceLanguage, .pt)
        XCTAssertEqual(viewModel.derivedTargetLanguage, .en)
    }

    /// `translate()` dispatches with the detected source and the derived target.
    /// PT input → translator receives (.pt, .en); EN input → translator receives (.en, .pt).
    func test_translateUsesDetectedDirection() async {
        let fake = FakeTranslator(deltas: ["any"])
        let viewModel = TranslationViewModel(translator: fake)

        viewModel.inputText = "ola, podes confirmar?"
        await viewModel.translate()

        XCTAssertEqual(fake.lastSource, .pt, "Detected PT must be the source")
        XCTAssertEqual(fake.lastTarget, .en, "EN must be the derived target")
    }

    /// The view model exposes a `ColdStartGate`. Until the first translation has
    /// produced its first token, the gate reports cold; after, it stays warm.
    func test_coldStartGateLatchesAfterFirstTranslation() async throws {
        let fake = FakeTranslator(deltas: ["Olá", " mundo"])
        let viewModel = TranslationViewModel(
            translator: fake,
            debounceInterval: .milliseconds(20)
        )

        XCTAssertFalse(viewModel.gate.isWarm, "must start cold")

        viewModel.inputText = "Hello"
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertTrue(viewModel.gate.isWarm, "first delta should latch warm")

        viewModel.inputText = "Hello again"
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertTrue(viewModel.gate.isWarm, "stays warm on subsequent requests")
    }

    /// Setting `inputText` to a non-empty value automatically triggers a translation
    /// after the debounce window — no explicit method call needed.
    func test_typingTriggersTranslateAfterDebounce() async throws {
        let fake = FakeTranslator(deltas: ["Olá"])
        let viewModel = TranslationViewModel(
            translator: fake,
            debounceInterval: .milliseconds(30)
        )

        viewModel.inputText = "Hello"
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(fake.callCount, 1)
        XCTAssertEqual(fake.lastInput, "Hello")
        XCTAssertEqual(viewModel.outputText, "Olá")
    }

    /// When a new input change arrives **mid-stream** (after the previous request has
    /// already begun emitting deltas), the in-flight request must be cancelled and
    /// its remaining deltas must NOT pollute the output of the new request.
    /// This is the bug observed during T5 smoke test.
    func test_newInputMidStreamReplacesOldOutputCleanly() async throws {
        let fake = DelayingFakeTranslator(scriptsByInput: [
            "first":  [(.milliseconds(0),  "FIRST-A"),
                       (.milliseconds(150), "FIRST-B")],
            "second": [(.milliseconds(0),  "SECOND-A"),
                       (.milliseconds(0),  "SECOND-B")],
        ])
        let viewModel = TranslationViewModel(
            translator: fake,
            debounceInterval: .milliseconds(20)
        )

        // Trigger first translation; wait long enough for FIRST-A to land but not FIRST-B.
        viewModel.inputText = "first"
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(viewModel.outputText.contains("FIRST-A"), "FIRST-A should have landed")

        // Now type a new input — should cancel the in-flight first request before
        // FIRST-B is yielded, and start a fresh translation.
        viewModel.inputText = "second"
        try await Task.sleep(for: .milliseconds(200))

        XCTAssertEqual(
            viewModel.outputText, "SECOND-ASECOND-B",
            "outputText must contain only the second translation"
        )
        XCTAssertFalse(
            viewModel.outputText.contains("FIRST"),
            "no fragments from the cancelled first translation should remain"
        )
    }

    /// Rapid keystrokes inside the debounce window collapse into a single Translation
    /// Request, dispatched with the latest input only.
    func test_rapidKeystrokesCollapseToSingleTranslate() async throws {
        let fake = FakeTranslator(deltas: ["x"])
        let viewModel = TranslationViewModel(
            translator: fake,
            debounceInterval: .milliseconds(30)
        )

        viewModel.inputText = "H"
        viewModel.inputText = "He"
        viewModel.inputText = "Hel"
        viewModel.inputText = "Hell"
        viewModel.inputText = "Hello"
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertEqual(fake.callCount, 1)
        XCTAssertEqual(fake.lastInput, "Hello")
    }

    // MARK: - Error UX (T8)

    /// When the translator throws `FluentifyError.ollamaUnreachable`, the view model
    /// surfaces the matching actionable string via `errorMessage`.
    func test_surfacesOllamaUnreachableAsErrorMessage() async {
        let fake = FailingTranslator(error: FluentifyError.ollamaUnreachable)
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.inputText = "Hello"

        await viewModel.translate()

        XCTAssertEqual(viewModel.errorMessage, FluentifyError.ollamaUnreachable.userFacingMessage)
    }

    /// `FluentifyError.modelNotPulled` surfaces as its own actionable message,
    /// distinct from the `.ollamaUnreachable` case.
    func test_surfacesModelNotPulledAsErrorMessage() async {
        let fake = FailingTranslator(error: FluentifyError.modelNotPulled)
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.inputText = "Hello"

        await viewModel.translate()

        XCTAssertEqual(viewModel.errorMessage, FluentifyError.modelNotPulled.userFacingMessage)
    }

    /// A subsequent successful Translation Request clears the prior error — the
    /// banner disappears as soon as the user gets a working translation again.
    func test_clearsErrorMessage_whenNextTranslationSucceeds() async {
        let scripted = ScriptedTranslator(outcomes: [
            .failure(FluentifyError.ollamaUnreachable),
            .success(["Olá"]),
        ])
        let viewModel = TranslationViewModel(translator: scripted)

        viewModel.inputText = "Hello"
        await viewModel.translate()
        XCTAssertEqual(viewModel.errorMessage, FluentifyError.ollamaUnreachable.userFacingMessage,
                       "precondition: first call set the error")

        viewModel.inputText = "Hello again"
        await viewModel.translate()

        XCTAssertNil(viewModel.errorMessage, "successful follow-up must clear the banner")
        XCTAssertEqual(viewModel.outputText, "Olá")
    }

    /// When a Translation Request fails with a `FluentifyError`, the cold-start
    /// overlay must clear so the user can read the error banner, click swap,
    /// or fix Ollama and retry — even though the gate is still cold.
    func test_failingRequestExitsColdStartWithoutLatchingWarm() async {
        let fake = FailingTranslator(error: FluentifyError.ollamaUnreachable)
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.inputText = "Hello"

        await viewModel.translate()

        XCTAssertFalse(viewModel.gate.isInColdStart, "spinner must clear on error")
        XCTAssertFalse(viewModel.gate.isWarm, "no successful response → still cold")
    }

    /// When the translator yields some deltas and then throws `.midStreamCrash`,
    /// the view model surfaces the matching banner WITHOUT discarding the partial
    /// output the user has already seen — the half-translated text stays visible.
    func test_preservesPartialOutput_whenMidStreamCrash() async {
        let fake = PartialThenCrashingTranslator(
            deltas: ["Olá", " mun"],
            error: FluentifyError.midStreamCrash
        )
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.inputText = "Hello world"

        await viewModel.translate()

        XCTAssertEqual(viewModel.outputText, "Olá mun", "partial output must stay visible")
        XCTAssertEqual(viewModel.errorMessage, FluentifyError.midStreamCrash.userFacingMessage)
    }

    // MARK: - Dismissal & clearing (T12)

    /// After a translation has landed, clearing the input back to empty (the user
    /// deleted everything in the textbox) must clear the output too — stale text
    /// from a previous translation should not linger over an empty input.
    func test_clearsOutput_whenInputBecomesEmpty() async throws {
        let fake = FakeTranslator(deltas: ["Olá"])
        let viewModel = TranslationViewModel(
            translator: fake,
            debounceInterval: .milliseconds(20)
        )

        viewModel.inputText = "Hello"
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(viewModel.outputText, "Olá", "precondition: translation landed")

        viewModel.inputText = ""

        XCTAssertEqual(viewModel.outputText, "", "emptying input must clear output immediately")
    }

    /// Whitespace-only input is treated the same as empty — clears output. Matches
    /// the existing translate() guard at the top of consumeStream.
    func test_clearsOutput_whenInputBecomesWhitespaceOnly() async throws {
        let fake = FakeTranslator(deltas: ["Olá"])
        let viewModel = TranslationViewModel(
            translator: fake,
            debounceInterval: .milliseconds(20)
        )

        viewModel.inputText = "Hello"
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(viewModel.outputText, "Olá")

        viewModel.inputText = "   \n  "

        XCTAssertEqual(viewModel.outputText, "")
    }

    /// `dismiss()` while a translation is mid-stream must cancel it — subsequent
    /// deltas yielded by the (now-cancelled) translator must not land in outputText.
    func test_dismissCancelsInFlightTranslation() async throws {
        let fake = DelayingFakeTranslator(scriptsByInput: [
            "Hello": [(.milliseconds(0),   "A"),
                      (.milliseconds(150), "B")],
        ])
        let viewModel = TranslationViewModel(
            translator: fake,
            debounceInterval: .milliseconds(20)
        )

        viewModel.inputText = "Hello"
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(viewModel.outputText.contains("A"), "precondition: first delta landed")

        viewModel.dismiss()

        // Wait past when "B" would have arrived
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(viewModel.outputText.contains("B"),
                       "delta yielded after dismiss must not land")
    }

    /// `dismiss()` returns the panel to a clean slate: empty input, empty output,
    /// no error banner. The next time the panel is opened the user sees a blank
    /// page (spec line 252 — "Re-abrir via MenuBarExtra mostra painel com state limpo").
    func test_dismissResetsStateToClean() async {
        let fake = FailingTranslator(error: FluentifyError.ollamaUnreachable)
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.inputText = "Hello"
        await viewModel.translate()
        XCTAssertNotNil(viewModel.errorMessage, "precondition: error landed")

        viewModel.dismiss()

        XCTAssertEqual(viewModel.inputText, "")
        XCTAssertEqual(viewModel.outputText, "")
        XCTAssertNil(viewModel.errorMessage)
    }

    /// When `inputText` is empty, `translate()` is a no-op: no request is made to the
    /// translator and `outputText` stays empty.
    func test_doesNotCallTranslator_whenInputIsEmpty() async throws {
        let fake = FakeTranslator(deltas: ["should not be yielded"])
        let viewModel = TranslationViewModel(translator: fake)
        viewModel.inputText = ""

        await viewModel.translate()

        XCTAssertEqual(fake.callCount, 0, "translator must not be called for empty input")
        XCTAssertEqual(viewModel.outputText, "")
    }
}

// MARK: - Fake translators

/// Translator that walks through a pre-scripted list of outcomes — one per call.
/// Used to verify behaviour that spans multiple Translation Requests (e.g. error
/// state clearing on the next successful request).
private final class ScriptedTranslator: TranslatorProtocol, @unchecked Sendable {
    enum Outcome {
        case success([String])
        case failure(Error)
    }

    private var remaining: [Outcome]
    init(outcomes: [Outcome]) { self.remaining = outcomes }

    func translate(
        input: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) -> AsyncThrowingStream<String, Error> {
        let outcome = remaining.isEmpty ? .success([]) : remaining.removeFirst()
        return AsyncThrowingStream { continuation in
            switch outcome {
            case .success(let deltas):
                for delta in deltas { continuation.yield(delta) }
                continuation.finish()
            case .failure(let error):
                continuation.finish(throwing: error)
            }
        }
    }
}

/// Yields the configured deltas, then throws the configured error to simulate a
/// mid-stream crash where partial output has already reached the consumer.
private final class PartialThenCrashingTranslator: TranslatorProtocol, @unchecked Sendable {
    let deltas: [String]
    let error: Error
    init(deltas: [String], error: Error) { self.deltas = deltas; self.error = error }

    func translate(
        input: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) -> AsyncThrowingStream<String, Error> {
        let snapshot = (deltas, error)
        return AsyncThrowingStream { continuation in
            for delta in snapshot.0 { continuation.yield(delta) }
            continuation.finish(throwing: snapshot.1)
        }
    }
}

/// Substitute for OllamaClient that always throws a configured error on the first
/// iteration of its stream. Used to exercise the view model's error mapping.
private final class FailingTranslator: TranslatorProtocol, @unchecked Sendable {
    let error: Error
    init(error: Error) { self.error = error }

    func translate(
        input: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) -> AsyncThrowingStream<String, Error> {
        let snapshot = error
        return AsyncThrowingStream { continuation in
            continuation.finish(throwing: snapshot)
        }
    }
}

/// Substitute for OllamaClient that yields the configured deltas with per-chunk
/// `Duration` delays, selected by which input string is being translated. Used to
/// simulate slow real streams and exercise cancellation behaviour.
private final class DelayingFakeTranslator: TranslatorProtocol, @unchecked Sendable {
    let scriptsByInput: [String: [(delay: Duration, text: String)]]

    init(scriptsByInput: [String: [(delay: Duration, text: String)]]) {
        self.scriptsByInput = scriptsByInput
    }

    func translate(
        input: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) -> AsyncThrowingStream<String, Error> {
        let chunks = scriptsByInput[input] ?? []
        return AsyncThrowingStream { continuation in
            let task = Task {
                for chunk in chunks {
                    if chunk.delay > .zero {
                        try? await Task.sleep(for: chunk.delay)
                    }
                    if Task.isCancelled {
                        continuation.finish(throwing: CancellationError())
                        return
                    }
                    continuation.yield(chunk.text)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Substitute for OllamaClient in tests. Yields the configured deltas synchronously
/// from an `AsyncThrowingStream` and finishes. Records call count and last args.
private final class FakeTranslator: TranslatorProtocol, @unchecked Sendable {
    let deltas: [String]
    private(set) var callCount: Int = 0
    private(set) var lastInput: String?
    private(set) var lastSource: Language?
    private(set) var lastTarget: Language?

    init(deltas: [String]) {
        self.deltas = deltas
    }

    func translate(
        input: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) -> AsyncThrowingStream<String, Error> {
        callCount += 1
        lastInput = input
        lastSource = sourceLanguage
        lastTarget = targetLanguage
        let snapshot = deltas
        return AsyncThrowingStream { continuation in
            for delta in snapshot {
                continuation.yield(delta)
            }
            continuation.finish()
        }
    }
}
