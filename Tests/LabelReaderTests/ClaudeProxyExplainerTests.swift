import XCTest
@testable import LabelReader

/// Intercepts requests from a URLSession so the tests never touch the network.
final class StubURLProtocol: URLProtocol {
    typealias Handler = (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private static var _handlers: [Handler] = []
    private static var _requests: [URLRequest] = []

    /// Each request uses the next handler. The last one repeats.
    static func set(_ handlers: [Handler]) {
        lock.lock(); defer { lock.unlock() }
        _handlers = handlers
        _requests = []
    }

    static var requests: [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return _requests
    }

    private static func next(for request: URLRequest) -> Handler? {
        lock.lock(); defer { lock.unlock() }
        _requests.append(request)
        guard !_handlers.isEmpty else { return nil }
        return _handlers.count > 1 ? _handlers.removeFirst() : _handlers[0]
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.next(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    /// URLSession moves httpBody into a stream before the protocol sees it. This reads it back.
    static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

final class ClaudeProxyExplainerTests: XCTestCase {
    private let baseURL = URL(string: "https://proxy.example.com")!
    private var explainer: ClaudeProxyExplainer!

    private let validJSON = """
    {"headline":"Mostly oats","summary":"Simple. Good.","verdict":"good","allergens":["oats"],
     "ingredients":[{"name":"Oats","descriptor":"grain","whatItDoes":"Base","inYourBody":"Fiber.",
     "needIt":true,"needItWhy":"The food","flag":"ok"}]}
    """

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        explainer = ClaudeProxyExplainer(baseURL: baseURL, session: URLSession(configuration: config), timeout: 5)
    }

    override func tearDown() {
        StubURLProtocol.set([])
        super.tearDown()
    }

    private func respond(_ status: Int, _ body: String) -> StubURLProtocol.Handler {
        { request in
            (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
    }

    private func fail(_ code: URLError.Code) -> StubURLProtocol.Handler {
        { _ in throw URLError(code) }
    }

    private func decodedBody(_ index: Int) throws -> ClaudeProxyExplainer.Body {
        let data = try XCTUnwrap(StubURLProtocol.body(of: StubURLProtocol.requests[index]))
        return try JSONDecoder().decode(ClaudeProxyExplainer.Body.self, from: data)
    }

    private func assertThrows(
        _ expected: ExplainerError,
        _ request: ExplainRequest = ExplainRequest(labelText: "oats"),
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        do {
            _ = try await explainer.explain(request)
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ExplainerError, expected, file: file, line: line)
        }
    }

    // MARK: Success

    func testSuccessDecodesAnalysisAndSendsContract() async throws {
        StubURLProtocol.set([respond(200, validJSON)])
        let result = try await explainer.explain(ExplainRequest(
            labelText: "  Ingredients: oats  ",
            avoiding: ["peanuts", " ", "Peanuts", "vegan"]
        ))
        XCTAssertEqual(result.headline, "Mostly oats")
        XCTAssertEqual(result.verdict, .good)

        XCTAssertEqual(StubURLProtocol.requests.count, 1)
        let request = StubURLProtocol.requests[0]
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://proxy.example.com/v1/explain")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertNil(request.value(forHTTPHeaderField: "x-api-key"), "app never sends an API key")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))

        let body = try decodedBody(0)
        XCTAssertEqual(body, ClaudeProxyExplainer.Body(
            schemaVersion: 1, labelText: "Ingredients: oats", avoiding: ["peanuts", "vegan"], level: "simple", strict: false
        ))
    }

    func testBodyContainsOnlyTextFields() throws {
        let urlRequest = try explainer.makeURLRequest(ExplainRequest(labelText: "oats"), strict: false)
        let object = try JSONSerialization.jsonObject(with: try XCTUnwrap(urlRequest.httpBody)) as? [String: Any]
        XCTAssertEqual(Set(try XCTUnwrap(object).keys), ["schemaVersion", "labelText", "avoiding", "level", "strict"])
    }

    func testToleratesFencedJSON() async throws {
        StubURLProtocol.set([respond(200, "Sure!\n```json\n\(validJSON)\n```")])
        let result = try await explainer.explain(ExplainRequest(labelText: "oats"))
        XCTAssertEqual(result.ingredients.map(\.name), ["Oats"])
    }

    // MARK: Retry once on invalid JSON

    func testRetriesOnceOnInvalidJSONThenSucceeds() async throws {
        StubURLProtocol.set([respond(200, "not json at all"), respond(200, validJSON)])
        let result = try await explainer.explain(ExplainRequest(labelText: "oats"))
        XCTAssertEqual(result.headline, "Mostly oats")
        XCTAssertEqual(StubURLProtocol.requests.count, 2)
        XCTAssertFalse(try decodedBody(0).strict)
        XCTAssertTrue(try decodedBody(1).strict, "retry asks for strict JSON")
    }

    func testRetriesOnceOnUnusableJSON() async throws {
        StubURLProtocol.set([respond(200, #"{"foo": 1}"#), respond(200, validJSON)])
        _ = try await explainer.explain(ExplainRequest(labelText: "oats"))
        XCTAssertEqual(StubURLProtocol.requests.count, 2)
    }

    func testGivesUpAfterOneRetry() async {
        StubURLProtocol.set([respond(200, "{ broken")])
        await assertThrows(.invalidResponse)
        XCTAssertEqual(StubURLProtocol.requests.count, 2, "exactly one retry")
    }

    // MARK: Errors (not retried)

    func testServerErrorIsNotRetried() async {
        StubURLProtocol.set([respond(500, "oops")])
        await assertThrows(.server(status: 500))
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func testRateLimitedIsBusy() async {
        StubURLProtocol.set([respond(429, "")])
        await assertThrows(.busy)
    }

    func testOffline() async {
        StubURLProtocol.set([fail(.notConnectedToInternet)])
        await assertThrows(.offline)
        XCTAssertEqual(StubURLProtocol.requests.count, 1)
    }

    func testTimeout() async {
        StubURLProtocol.set([fail(.timedOut)])
        await assertThrows(.timedOut)
    }

    func testEmptyLabelSkipsNetwork() async {
        StubURLProtocol.set([respond(200, validJSON)])
        await assertThrows(.emptyLabel, ExplainRequest(labelText: "  \n "))
        XCTAssertTrue(StubURLProtocol.requests.isEmpty)
    }

    func testErrorMapping() {
        XCTAssertEqual(ClaudeProxyExplainer.map(CancellationError()), .cancelled)
        XCTAssertEqual(ClaudeProxyExplainer.map(URLError(.networkConnectionLost)), .offline)
        XCTAssertEqual(ClaudeProxyExplainer.map(URLError(.cannotFindHost)), .server(status: 0))
    }

    // MARK: Friendly messages

    func testEveryErrorHasShortFriendlyMessage() {
        let all: [ExplainerError] = [
            .emptyLabel, .notConfigured, .offline, .timedOut, .busy, .server(status: 502), .invalidResponse, .cancelled,
        ]
        for error in all {
            let message = try? XCTUnwrap(error.errorDescription)
            XCTAssertNotNil(message)
            XCTAssertLessThanOrEqual(message?.split(separator: " ").count ?? 99, 14, "\(error) is too wordy")
            for jargon in ["HTTP", "JSON", "500", "502", "error", "URL"] {
                XCTAssertFalse(message?.contains(jargon) ?? true, "\(error) message mentions \(jargon)")
            }
        }
    }
}

final class ExplainerConfigTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ExplainerConfigTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testNoURLFallsBackToMock() {
        let config = ExplainerConfig.resolve(defaults: defaults, infoDictionary: [:], arguments: [])
        XCTAssertNil(config.proxyURL)
        XCTAssertTrue(config.useMock)
        XCTAssertTrue(config.makeExplainer() is MockExplainer)
    }

    func testInfoPlistURLUsesProxy() {
        let config = ExplainerConfig.resolve(
            defaults: defaults, infoDictionary: ["LRProxyURL": "https://proxy.example.com"], arguments: []
        )
        XCTAssertEqual(config.proxyURL?.absoluteString, "https://proxy.example.com")
        XCTAssertFalse(config.useMock)
        XCTAssertTrue(config.makeExplainer() is ClaudeProxyExplainer)
    }

    func testSettingsURLWinsOverInfoPlist() {
        defaults.set("https://mine.example.com", forKey: ExplainerConfig.proxyURLDefaultsKey)
        let config = ExplainerConfig.resolve(
            defaults: defaults, infoDictionary: ["LRProxyURL": "https://proxy.example.com"], arguments: []
        )
        XCTAssertEqual(config.proxyURL?.host, "mine.example.com")
    }

    func testLaunchArgumentAndDemoModeForceMock() {
        defaults.set("https://mine.example.com", forKey: ExplainerConfig.proxyURLDefaultsKey)
        XCTAssertTrue(ExplainerConfig.resolve(
            defaults: defaults, infoDictionary: nil, arguments: ["-UseMockExplainer"]
        ).useMock)
        defaults.set(true, forKey: ExplainerConfig.demoModeDefaultsKey)
        XCTAssertTrue(ExplainerConfig.resolve(defaults: defaults, infoDictionary: nil, arguments: []).useMock)
    }

    func testURLValidation() {
        XCTAssertNotNil(ExplainerConfig.validURL("https://a.example.com/base"))
        XCTAssertNotNil(ExplainerConfig.validURL("http://localhost:8787"))
        XCTAssertNil(ExplainerConfig.validURL("http://proxy.example.com"), "plain http only for localhost")
        XCTAssertNil(ExplainerConfig.validURL("ftp://a.example.com"))
        XCTAssertNil(ExplainerConfig.validURL("not a url"))
        XCTAssertNil(ExplainerConfig.validURL(""))
        XCTAssertNil(ExplainerConfig.validURL(nil))
    }

    func testEndpointKeepsBasePath() {
        let explainer = ClaudeProxyExplainer(baseURL: URL(string: "https://a.example.com/api")!)
        XCTAssertEqual(explainer.endpoint.absoluteString, "https://a.example.com/api/v1/explain")
    }
}
