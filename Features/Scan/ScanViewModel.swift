import Foundation
import Observation

/// Drives the Scan screen: label text in, analysis out.
///
/// States: idle → loading → result or error. Only one request runs at a time. Starting a new one cancels the old one,
/// and a stale answer never replaces a newer one.
@MainActor
@Observable
final class ScanViewModel {
    enum State: Equatable {
        case idle
        case loading
        case result(LabelAnalysis)
        case error(String)
    }

    /// UserDefaults key for the "I'm avoiding..." field, so it stays between launches.
    static let avoidingDefaultsKey = "scan.avoiding"

    private(set) var state: State = .idle
    /// Label text typed, pasted, or filled in by OCR.
    var labelText: String = ""
    /// Free text like "vegan, peanuts, low sugar". Saved on every change.
    var avoidingText: String {
        didSet { defaults.set(avoidingText, forKey: Self.avoidingDefaultsKey) }
    }

    /// Called with the explained label text and its result each time a new result arrives (Shelf auto-save).
    var onResult: ((String, LabelAnalysis) -> Void)?

    private let explainer: any LabelExplainer
    private let defaults: UserDefaults
    private var task: Task<Void, Never>?
    private var generation = 0

    init(explainer: any LabelExplainer, defaults: UserDefaults = .standard) {
        self.explainer = explainer
        self.defaults = defaults
        self.avoidingText = defaults.string(forKey: Self.avoidingDefaultsKey) ?? ""
    }

    /// The avoid list as separate entries. Splits on commas, semicolons, new lines, and " and ".
    var avoiding: [String] { Self.parseAvoiding(avoidingText) }

    /// True when there's something to explain.
    var canAnalyze: Bool { !labelText.trimmed.isEmpty && state != .loading }

    var isLoading: Bool { state == .loading }

    var analysis: LabelAnalysis? {
        if case .result(let a) = state { return a }
        return nil
    }

    var errorMessage: String? {
        if case .error(let m) = state { return m }
        return nil
    }

    static func parseAvoiding(_ text: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",;\n")
        var seen = Set<String>()
        return text
            .replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive)
            .components(separatedBy: separators)
            .map(\.trimmed)
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Starts an analysis and returns the task so callers (and tests) can await it.
    @discardableResult
    func analyze() -> Task<Void, Never> {
        task?.cancel()
        let request = ExplainRequest(labelText: labelText, avoiding: avoiding).normalized
        guard !request.labelText.isEmpty else {
            state = .error(ExplainerError.emptyLabel.errorDescription ?? "")
            let done = Task<Void, Never> {}
            task = done
            return done
        }
        generation += 1
        let myGeneration = generation
        state = .loading
        let explainer = explainer
        let newTask = Task { [weak self] in
            let outcome: State
            do {
                outcome = .result(try await explainer.explain(request))
            } catch is CancellationError {
                return
            } catch let error as ExplainerError {
                if error == .cancelled { return }
                outcome = .error(error.errorDescription ?? Self.genericError)
            } catch {
                outcome = .error(Self.genericError)
            }
            guard let self, self.generation == myGeneration, !Task.isCancelled else { return }
            self.state = outcome
            if case .result(let analysis) = outcome { self.onResult?(request.labelText, analysis) }
        }
        task = newTask
        return newTask
    }

    /// Stops a running request and goes back to the form.
    func cancel() {
        task?.cancel()
        task = nil
        generation += 1
        if state == .loading { state = .idle }
    }

    /// Leaves the result or error and goes back to the form. Keeps the text so the user can edit it.
    func dismissResult() {
        cancel()
        state = .idle
    }

    /// Clears the label text and goes back to the form. The avoid list stays.
    func reset() {
        dismissResult()
        labelText = ""
    }

    static let genericError = "Something went wrong. Try again."
}
