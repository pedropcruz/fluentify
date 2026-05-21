import Foundation
import XCTest
@testable import OllamaClient

final class OllamaClientTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Streaming behaviour

    /// When Ollama streams a single delta followed by `done:true`, the client yields one
    /// element with that delta's content and finishes the stream cleanly.
    func test_yieldsSingleDelta_whenOllamaStreamsOneChunk() async throws {
        let ndjson = """
        {"message":{"content":"Olá mundo"},"done":false}
        {"message":{"content":""},"done":true}
        """
        let session = makeMockedSession(returning: ndjson, statusCode: 200)
        let client = OllamaClient(session: session)

        var collected: [String] = []
        for try await chunk in client.translate(
            input: "Hello world",
            sourceLanguage: .en,
            targetLanguage: .pt
        ) {
            collected.append(chunk)
        }

        XCTAssertEqual(collected, ["Olá mundo"])
    }

    /// When Ollama streams multiple deltas, the client yields them in order, then finishes
    /// when `done:true` is received.
    func test_yieldsAllDeltasInOrder_whenOllamaStreamsMultipleChunks() async throws {
        let ndjson = """
        {"message":{"content":"Ei"},"done":false}
        {"message":{"content":","},"done":false}
        {"message":{"content":" podes"},"done":false}
        {"message":{"content":" avisar-me?"},"done":false}
        {"message":{"content":""},"done":true}
        """
        let session = makeMockedSession(returning: ndjson, statusCode: 200)
        let client = OllamaClient(session: session)

        var collected: [String] = []
        for try await chunk in client.translate(
            input: "Hey, can you ping me?",
            sourceLanguage: .en,
            targetLanguage: .pt
        ) {
            collected.append(chunk)
        }

        XCTAssertEqual(collected, ["Ei", ",", " podes", " avisar-me?"])
        XCTAssertEqual(collected.joined(), "Ei, podes avisar-me?")
    }

    /// When Ollama returns a stream with only the `done:true` terminator (no content
    /// deltas), the client yields zero elements and finishes cleanly without error.
    func test_yieldsNothing_whenOllamaStreamHasNoContentDeltas() async throws {
        let ndjson = """
        {"message":{"content":""},"done":true}
        """
        let session = makeMockedSession(returning: ndjson, statusCode: 200)
        let client = OllamaClient(session: session)

        var collected: [String] = []
        for try await chunk in client.translate(
            input: "x",
            sourceLanguage: .en,
            targetLanguage: .pt
        ) {
            collected.append(chunk)
        }

        XCTAssertEqual(collected, [])
    }

    /// When the consumer cancels the task driving the stream, the underlying
    /// `URLProtocol` receives `stopLoading()` — i.e. the network request is
    /// cancelled, not left lingering.
    func test_cancellingTheConsumerTaskCancelsTheUnderlyingRequest() async throws {
        // Many small NDJSON lines so iteration can't drain the whole body before
        // cancellation propagates.
        let ndjson = String(
            repeating: #"{"message":{"content":"x"},"done":false}"# + "\n",
            count: 5_000
        )
        let session = makeMockedSession(returning: ndjson, statusCode: 200)
        let client = OllamaClient(session: session)

        let consumer = Task {
            var count = 0
            for try await _ in client.translate(input: "x", sourceLanguage: .en, targetLanguage: .pt) {
                count += 1
            }
            return count
        }

        // Let the stream start producing.
        try await Task.sleep(for: .milliseconds(20))
        consumer.cancel()

        // Either the task completes (drained everything before cancel landed) or
        // throws CancellationError — both are acceptable. What we DO require is
        // that the URLProtocol got the `stopLoading()` signal once the stream
        // terminates.
        _ = try? await consumer.value

        // Give onTermination a moment to fire.
        try await Task.sleep(for: .milliseconds(20))

        XCTAssertTrue(
            MockURLProtocol.stopLoadingCalled,
            "OllamaClient must propagate consumer cancellation to URLSession"
        )
    }

    /// The request body POSTed to Ollama contains the configured model, a single user
    /// message in Tower+'s expected prompt format, and `stream: true`.
    func test_requestBody_containsTowerPlusFormattedUserMessageAndStreamTrue() async throws {
        let ndjson = """
        {"message":{"content":""},"done":true}
        """
        let session = makeMockedSession(returning: ndjson, statusCode: 200)
        let client = OllamaClient(model: "tower-plus-9b", session: session)

        // Consume the stream to ensure the request was made.
        for try await _ in client.translate(input: "Hello world", sourceLanguage: .en, targetLanguage: .pt) {}

        let body = try XCTUnwrap(MockURLProtocol.capturedRequestBody)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])

        XCTAssertEqual(json["model"] as? String, "tower-plus-9b")
        XCTAssertEqual(json["stream"] as? Bool, true)

        let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["role"], "user")
        let content = try XCTUnwrap(messages[0]["content"])
        XCTAssertTrue(content.contains("English"))
        XCTAssertTrue(content.contains("Portuguese (Portugal)"))
        XCTAssertTrue(content.contains("Hello world"))
    }

    // MARK: - Invariants (don't depend on streaming vs non-streaming)

    // MARK: - Error mapping (T8)

    /// When URLSession fails with `cannotConnectToHost` (Ollama daemon not running),
    /// the client throws `FluentifyError.ollamaUnreachable` — not the raw URLError.
    func test_throwsOllamaUnreachable_whenConnectionRefused() async {
        let session = makeMockedSession(failingWith: URLError(.cannotConnectToHost))
        let client = OllamaClient(session: session)

        do {
            for try await _ in client.translate(input: "Hello", sourceLanguage: .en, targetLanguage: .pt) {}
            XCTFail("expected FluentifyError.ollamaUnreachable to be thrown")
        } catch let error as FluentifyError {
            XCTAssertEqual(error, .ollamaUnreachable)
        } catch {
            XCTFail("expected FluentifyError, got \(error)")
        }
    }

    /// When Ollama responds with HTTP 404 (model not installed locally), the client
    /// throws `FluentifyError.modelNotPulled` — not the raw HTTP error.
    func test_throwsModelNotPulled_whenOllamaReturns404() async {
        let body = #"{"error":"model 'tower-plus-9b' not found, try pulling it first"}"#
        let session = makeMockedSession(returning: body, statusCode: 404)
        let client = OllamaClient(session: session)

        do {
            for try await _ in client.translate(input: "Hello", sourceLanguage: .en, targetLanguage: .pt) {}
            XCTFail("expected FluentifyError.modelNotPulled to be thrown")
        } catch let error as FluentifyError {
            XCTAssertEqual(error, .modelNotPulled)
        } catch {
            XCTFail("expected FluentifyError, got \(error)")
        }
    }

    /// Any URLError raised before bytes are received — not just `.cannotConnectToHost`
    /// — means we couldn't reach Ollama. macOS surfaces variants depending on how the
    /// daemon died (`.cannotFindHost`, `.networkConnectionLost`, `.timedOut`, …); all
    /// of them must map to `.ollamaUnreachable` so the user gets an actionable banner.
    func test_throwsOllamaUnreachable_forAnyURLErrorAtConnectionTime() async {
        let session = makeMockedSession(failingWith: URLError(.timedOut))
        let client = OllamaClient(session: session)

        do {
            for try await _ in client.translate(input: "Hello", sourceLanguage: .en, targetLanguage: .pt) {}
            XCTFail("expected FluentifyError.ollamaUnreachable to be thrown")
        } catch let error as FluentifyError {
            XCTAssertEqual(error, .ollamaUnreachable)
        } catch {
            XCTFail("expected FluentifyError, got \(error)")
        }
    }

    /// When the response headers arrive and some NDJSON lines stream through, but
    /// then the underlying connection drops before `done:true`, the client surfaces
    /// `FluentifyError.midStreamCrash` AFTER yielding the partial deltas it already
    /// received. Distinguishes mid-stream loss from initial unreachable (T8).
    func test_throwsMidStreamCrash_whenConnectionDropsAfterPartialDelivery() async {
        // Two complete NDJSON lines (each newline-terminated so `bytes.lines`
        // yields them) but no `done:true` terminator — connection dies mid-stream.
        let partialBody = #"{"message":{"content":"Olá"},"done":false}"# + "\n" +
                          #"{"message":{"content":" mun"},"done":false}"# + "\n"
        let session = makeMockedSession(
            returningPartial: partialBody,
            thenFailingWith: URLError(.networkConnectionLost)
        )
        let client = OllamaClient(session: session)

        var collected: [String] = []
        do {
            for try await chunk in client.translate(input: "Hello world", sourceLanguage: .en, targetLanguage: .pt) {
                collected.append(chunk)
            }
            XCTFail("expected FluentifyError.midStreamCrash to be thrown after partial delivery")
        } catch let error as FluentifyError {
            XCTAssertEqual(error, .midStreamCrash)
        } catch {
            XCTFail("expected FluentifyError.midStreamCrash, got \(error)")
        }

        XCTAssertEqual(collected, ["Olá", " mun"], "partial deltas must reach the consumer before the error")
    }

    // MARK: - Oversize input pre-flight (T10)

    /// When the input exceeds the configured character cap, the client throws
    /// `FluentifyError.contextLimitExceeded` SYNCHRONOUSLY — no HTTP request is
    /// sent. Tower+'s 8192-token window can't fit the prompt + output otherwise.
    func test_throwsContextLimitExceeded_forOversizeInputWithoutHittingNetwork() async {
        // A session whose stub would fail if hit (errorStub set), so any network
        // call would surface a distinct error and fail this test.
        let session = makeMockedSession(failingWith: URLError(.badServerResponse))
        let client = OllamaClient(session: session, maxInputCharacters: 20)
        let oversizeInput = String(repeating: "x", count: 21)

        do {
            for try await _ in client.translate(input: oversizeInput, sourceLanguage: .en, targetLanguage: .pt) {}
            XCTFail("expected FluentifyError.contextLimitExceeded to be thrown")
        } catch let error as FluentifyError {
            XCTAssertEqual(error, .contextLimitExceeded)
        } catch {
            XCTFail("expected FluentifyError.contextLimitExceeded, got \(error)")
        }

        XCTAssertNil(MockURLProtocol.capturedRequestBody, "no HTTP request must be made for oversize input")
    }

    /// The Tower+ prompt builder produces the exact format Tower-Plus-9B was trained on.
    func test_towerPlusPrompt_producesExpectedFormat() {
        let prompt = towerPlusPrompt(input: "Hello world", from: .en, to: .pt)
        let expected = """
        Translate the following English source text to Portuguese (Portugal):
        English: Hello world
        Portuguese (Portugal):
        """
        XCTAssertEqual(prompt, expected)
    }
}

// MARK: - Mock URLSession plumbing

private func makeMockedSession(returning body: String, statusCode: Int) -> URLSession {
    MockURLProtocol.stub = .init(body: Data(body.utf8), statusCode: statusCode)
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: config)
}

private func makeMockedSession(failingWith error: URLError) -> URLSession {
    MockURLProtocol.errorStub = error
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: config)
}

private func makeMockedSession(returningPartial body: String, thenFailingWith error: URLError) -> URLSession {
    MockURLProtocol.midStreamStub = .init(body: Data(body.utf8), error: error)
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: config)
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub {
        let body: Data
        let statusCode: Int
    }
    struct MidStreamStub {
        let body: Data
        let error: URLError
    }
    nonisolated(unsafe) static var stub: Stub?
    nonisolated(unsafe) static var errorStub: URLError?
    nonisolated(unsafe) static var midStreamStub: MidStreamStub?
    nonisolated(unsafe) static var capturedRequestBody: Data?
    nonisolated(unsafe) static var stopLoadingCalled: Bool = false

    static func reset() {
        stub = nil
        errorStub = nil
        midStreamStub = nil
        capturedRequestBody = nil
        stopLoadingCalled = false
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if let body = request.httpBody {
            MockURLProtocol.capturedRequestBody = body
        } else if let stream = request.httpBodyStream {
            MockURLProtocol.capturedRequestBody = Self.readAll(from: stream)
        }

        if let error = MockURLProtocol.errorStub {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }

        if let midStream = MockURLProtocol.midStreamStub {
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/x-ndjson"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: midStream.body)
            // Dispatch the failure on the next runloop tick — gives URLSession
            // time to surface the body bytes to the AsyncBytes iterator before
            // the error short-circuits delivery.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { [weak self] in
                guard let self = self else { return }
                self.client?.urlProtocol(self, didFailWithError: midStream.error)
            }
            return
        }

        guard let stub = MockURLProtocol.stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/x-ndjson"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        MockURLProtocol.stopLoadingCalled = true
    }

    private static func readAll(from stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: bufferSize)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }
}
