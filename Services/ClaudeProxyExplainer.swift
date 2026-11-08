import Foundation

/// Calls our backend proxy, which calls the Claude API. The app holds no API key.
///
/// Contract (details in docs/BACKEND.md):
///   POST {baseURL}/v1/explain
///   body: { "schemaVersion": 1, "labelText": "...", "avoiding": ["..."], "level": "simple", "strict": false,
///           "frontText": "..." (optional: other package text, only for the product name) }
///   200 → the analysis JSON, with an optional "productName". Code fences or extra prose are tolerated.
/// If the 200 body isn't a usable analysis, we retry once with `"strict": true`.
struct ClaudeProxyExplainer: LabelExplainer {
    static let schemaVersion = 1
    static let path = "v1/explain"

    let baseURL: URL
    let session: URLSession
    let timeout: TimeInterval

    init(baseURL: URL, session: URLSession = .shared, timeout: TimeInterval = 30) {
        self.baseURL = baseURL
        self.session = session
        self.timeout = timeout
    }

    struct Body: Codable, Equatable {
        var schemaVersion: Int
        var labelText: String
        var avoiding: [String]
        /// "simplest", "simple" or "detailed".
        var level: String
        /// True on the retry, so the proxy can remind Claude to return only JSON.
        var strict: Bool
        /// Other readable package text (front of pack, "Dist. by" lines), only used to name the product.
        /// Left out of the JSON when nil. Text only, at most 1,500 characters.
        var frontText: String? = nil
    }

    var endpoint: URL { baseURL.appendingPathComponent(Self.path) }

    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis {
        let request = request.normalized
        guard !request.labelText.isEmpty else { throw ExplainerError.emptyLabel }

        do {
            return try await attempt(request, strict: false)
        } catch ExplainerError.invalidResponse {
            // Retry exactly once, and only for an unusable answer. Network and HTTP errors are not retried.
            return try await attempt(request, strict: true)
        }
    }

    private func attempt(_ request: ExplainRequest, strict: Bool) async throws -> LabelAnalysis {
        let data = try await send(makeURLRequest(request, strict: strict))
        do {
            return try LabelAnalysisDecoder.decode(data)
        } catch {
            throw ExplainerError.invalidResponse
        }
    }

    func makeURLRequest(_ request: ExplainRequest, strict: Bool) throws -> URLRequest {
        var urlRequest = URLRequest(url: endpoint, timeoutInterval: timeout)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        let body = Body(
            schemaVersion: Self.schemaVersion,
            labelText: request.labelText,
            avoiding: request.avoiding,
            level: request.level.rawValue,
            strict: strict,
            frontText: request.frontText
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        urlRequest.httpBody = try encoder.encode(body)
        return urlRequest
    }

    private func send(_ urlRequest: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw Self.map(error)
        }
        guard let http = response as? HTTPURLResponse else { throw ExplainerError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 429: throw ExplainerError.busy
        default: throw ExplainerError.server(status: http.statusCode)
        }
    }

    static func map(_ error: Error) -> ExplainerError {
        if error is CancellationError { return .cancelled }
        guard let urlError = error as? URLError else { return .server(status: 0) }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            return .offline
        case .timedOut:
            return .timedOut
        case .cancelled:
            return .cancelled
        default:
            return .server(status: 0)
        }
    }
}
