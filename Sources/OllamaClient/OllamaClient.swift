import Foundation

/// Domain errors surfaced by `OllamaClient`. Mapping happens inside `translate(...)`
/// so callers (ViewModel, UI) never see raw `URLError`s or HTTP status codes.
public enum FluentifyError: Error, Equatable, Sendable {
    case ollamaUnreachable
    case modelNotPulled
    /// Response started flowing but the connection dropped before `done:true`.
    /// Partial output has already been yielded to the consumer.
    case midStreamCrash
    /// Input is too long for Tower+'s 8192-token context window to fit prompt
    /// overhead, input, and output. Caught client-side before any HTTP call.
    case contextLimitExceeded

    /// Actionable English message intended for display in the Translation Panel.
    /// UI chrome stays English even though product output is PT-PT.
    public var userFacingMessage: String {
        switch self {
        case .ollamaUnreachable:
            return "Ollama is not running. Start it with `ollama serve` in a terminal."
        case .modelNotPulled:
            return "Model Tower-Plus-9B not installed. Run `ollama pull unbabel/tower-plus-9b`."
        case .midStreamCrash:
            return "Translation interrupted. Try again."
        case .contextLimitExceeded:
            return "Text too long. Split it into smaller pieces."
        }
    }
}

public enum Language: Sendable {
    case pt
    case en

    /// Label as expected by Tower-Plus-9B's prompt format.
    var towerPlusLabel: String {
        switch self {
        case .pt: return "Portuguese (Portugal)"
        case .en: return "English"
        }
    }
}

/// Narrow interface that any translation backend must implement.
/// Allows substitution in tests (fake implementations) and future swaps (e.g. Apple
/// Translation framework) without touching consumers.
public protocol TranslatorProtocol: Sendable {
    func translate(
        input: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) -> AsyncThrowingStream<String, Error>

    /// Optional launch-time hook to load the model into RAM before the user
    /// types. Real backends issue a no-op request with a long `keep_alive`; the
    /// default no-op suits tests and fakes that don't care.
    func warmUp() async throws
}

public extension TranslatorProtocol {
    func warmUp() async throws {}
}

public struct OllamaClient: TranslatorProtocol, Sendable {
    private let baseURL: URL
    private let model: String
    private let session: URLSession
    private let maxInputCharacters: Int

    /// Conservative cap on input length. Tower-Plus-9B has an 8192-token context
    /// window; budget = prompt overhead (~30) + input + output (≈ input for
    /// translation, often more for EN→PT expansion). 16 000 chars ≈ 4 000 input
    /// tokens via the chars/4 heuristic, leaving ~4 000 tokens for the output.
    public static let defaultMaxInputCharacters = 16_000

    public init(
        baseURL: URL = URL(string: "http://localhost:11434")!,
        model: String = "tower-plus-9b",
        session: URLSession = .shared,
        maxInputCharacters: Int = OllamaClient.defaultMaxInputCharacters
    ) {
        self.baseURL = baseURL
        self.model = model
        self.session = session
        self.maxInputCharacters = maxInputCharacters
    }

    /// Translates `input` from `sourceLanguage` to `targetLanguage` using Tower-Plus-9B
    /// via Ollama's streaming chat endpoint. Each yielded element is a text delta (the
    /// new tokens since the previous delta). The caller concatenates them to build the
    /// full translation. The stream finishes cleanly when Ollama signals `done: true`.
    public func translate(
        input: String,
        sourceLanguage: Language,
        targetLanguage: Language
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            if input.count > maxInputCharacters {
                continuation.finish(throwing: FluentifyError.contextLimitExceeded)
                return
            }
            let task = Task {
                do {
                    var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")

                    let prompt = towerPlusPrompt(input: input, from: sourceLanguage, to: targetLanguage)
                    let body = ChatRequest(
                        model: model,
                        messages: [.init(role: "user", content: prompt)],
                        stream: true
                    )
                    request.httpBody = try JSONEncoder().encode(body)

                    let (bytes, response): (URLSession.AsyncBytes, URLResponse)
                    do {
                        (bytes, response) = try await session.bytes(for: request)
                    } catch is URLError {
                        // Any network-level failure before we've started receiving
                        // bytes means we couldn't reach Ollama (daemon dead, port
                        // closed, DNS failure on localhost, timeout). Map them all
                        // to a single actionable error — `killall ollama` can
                        // surface several different URLError codes depending on
                        // exact timing.
                        continuation.finish(throwing: FluentifyError.ollamaUnreachable)
                        return
                    }
                    if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                        continuation.finish(throwing: FluentifyError.modelNotPulled)
                        return
                    }
                    let decoder = JSONDecoder()

                    do {
                        for try await line in bytes.lines {
                            if line.isEmpty { continue }
                            guard let lineData = line.data(using: .utf8),
                                  let chunk = try? decoder.decode(ChatChunk.self, from: lineData)
                            else { continue }

                            if !chunk.message.content.isEmpty {
                                continuation.yield(chunk.message.content)
                            }
                            if chunk.done {
                                continuation.finish()
                                return
                            }
                        }
                        // Stream ended without `done:true` — Ollama cut us off
                        // mid-translation. Treat the same as a mid-stream crash:
                        // partial output stays, banner appears.
                        continuation.finish(throwing: FluentifyError.midStreamCrash)
                    } catch is CancellationError {
                        continuation.finish(throwing: CancellationError())
                    } catch {
                        // Any error past `bytes(for:)` means the body started
                        // flowing then died — connection dropped, daemon killed
                        // mid-response, network blip, …
                        continuation.finish(throwing: FluentifyError.midStreamCrash)
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Launch-time warm-up: hits `/api/generate` with an empty prompt and a
    /// long `keep_alive` so Tower-Plus-9B is paged into RAM before the user
    /// types. Errors map to the same `FluentifyError` cases as translation so
    /// the View can surface them via the existing banner.
    public func warmUp() async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/generate"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = WarmUpRequest(model: model, prompt: "", stream: false, keep_alive: "5m")
        request.httpBody = try JSONEncoder().encode(body)

        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request)
        } catch is URLError {
            throw FluentifyError.ollamaUnreachable
        }
        if let http = response as? HTTPURLResponse, http.statusCode == 404 {
            throw FluentifyError.modelNotPulled
        }
    }
}

private struct WarmUpRequest: Encodable {
    let model: String
    let prompt: String
    let stream: Bool
    let keep_alive: String
}

/// Builds Tower-Plus-9B's expected prompt format for translation.
/// Public so callers (e.g. PromptLab) can inspect/reuse the exact format.
public func towerPlusPrompt(input: String, from source: Language, to target: Language) -> String {
    let srcLabel = source.towerPlusLabel
    let tgtLabel = target.towerPlusLabel
    return """
    Translate the following \(srcLabel) source text to \(tgtLabel):
    \(srcLabel): \(input)
    \(tgtLabel):
    """
}

// MARK: - Wire format

private struct ChatRequest: Encodable {
    let model: String
    let messages: [Message]
    let stream: Bool

    struct Message: Encodable {
        let role: String
        let content: String
    }
}

private struct ChatChunk: Decodable {
    let message: Message
    let done: Bool

    struct Message: Decodable {
        let content: String
    }
}
