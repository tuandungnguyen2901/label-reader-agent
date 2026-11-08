import Foundation

/// What we send to an explainer: only extracted label text plus the user's avoid list. Never photos.
struct ExplainRequest: Equatable, Sendable {
    var labelText: String
    /// "I'm avoiding..." entries, e.g. ["vegan", "peanuts", "low sugar"].
    var avoiding: [String]
    /// How plain the wording is. Defaults to the Settings choice.
    var level: SimpleLevel
    /// Other readable text from the photos (front of pack, company lines), only used to name the product.
    /// Nil for typed or pasted text.
    var frontText: String?

    /// Front text longer than this is cut at a line break.
    static let maxFrontTextLength = 1500

    init(labelText: String, avoiding: [String] = [], level: SimpleLevel = .current(), frontText: String? = nil) {
        self.labelText = labelText
        self.avoiding = avoiding
        self.level = level
        self.frontText = frontText
    }

    /// Trimmed label text, the avoid list without blanks or duplicates, and front text trimmed and capped.
    var normalized: ExplainRequest {
        var seen = Set<String>()
        let cleanAvoid = avoiding.map(\.trimmed).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return ExplainRequest(
            labelText: labelText.trimmed, avoiding: cleanAvoid, level: level, frontText: Self.capped(frontText)
        )
    }

    /// Trimmed, at most `maxFrontTextLength` characters (cut at a line break when possible), nil when empty.
    static func capped(_ text: String?) -> String? {
        guard var text = text?.trimmed, !text.isEmpty else { return nil }
        if text.count > maxFrontTextLength {
            text = String(text.prefix(maxFrontTextLength))
            if let cut = text.lastIndex(of: "\n") { text = String(text[..<cut]) }
            text = text.trimmed
        }
        return text.isEmpty ? nil : text
    }
}

/// Turns label text into a `LabelAnalysis`.
protocol LabelExplainer: Sendable {
    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis
}

/// Errors shown to the user. Messages are short and plain, with no technical terms.
enum ExplainerError: Error, Equatable, LocalizedError {
    /// Nothing to explain.
    case emptyLabel
    /// No proxy URL is set up.
    case notConfigured
    /// No connection.
    case offline
    /// The request took too long.
    case timedOut
    /// Too many requests (HTTP 429).
    case busy
    /// The proxy or Claude failed (5xx or another unexpected status).
    case server(status: Int)
    /// The response wasn't a usable analysis, even after one retry.
    case invalidResponse
    /// The task was cancelled.
    case cancelled

    var errorDescription: String? {
        switch self {
        case .emptyLabel: "No ingredients to read yet. Scan, pick a photo, or paste the text."
        case .notConfigured: "The explainer isn't set up yet. Try demo mode in Settings."
        case .offline: "You're offline. Connect and try again."
        case .timedOut: "That took too long. Try again."
        case .busy: "Lots of people are reading labels right now. Try again in a minute."
        case .server: "Something went wrong on our side. Try again."
        case .invalidResponse: "We couldn't read the answer. Try again."
        case .cancelled: "Stopped."
        }
    }
}
