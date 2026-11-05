import Foundation
import Observation
import UIKit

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
    /// Label text typed, pasted, or filled in by OCR. Clearing it also drops Nutrition Facts read from a photo.
    var labelText: String = "" {
        didSet { if labelText.isEmpty && !awaitingIngredients { photoNutritionText = nil } }
    }
    /// Free text like "vegan, peanuts, low sugar". Saved on every change.
    var avoidingText: String {
        didSet { defaults.set(avoidingText, forKey: Self.avoidingDefaultsKey) }
    }

    /// True while a picked photo is being loaded and read on device.
    private(set) var isReadingPhoto = false
    /// Every readable line from the last photo, Nutrition Facts included. Nil for typed or pasted text.
    private(set) var photoFullText: String?
    /// The Nutrition Facts panel read from the last photo (or from a photo of just the panel). Sent with the
    /// ingredient text so printed nutrition numbers reach Purchased. Nil for typed or pasted text.
    private(set) var photoNutritionText: String?
    /// True after a photo of only the Nutrition Facts panel, until the ingredient list arrives.
    private var awaitingIngredients = false
    /// True while the live camera sheet is up.
    var isShowingCamera = false
    /// Shown when the user taps Scan but the camera can't be used (simulator, no permission).
    private(set) var cameraNotice: String?

    /// Called with the explained label text and its result each time a new result arrives (Shelf auto-save).
    var onResult: ((String, LabelAnalysis) -> Void)?

    /// Swapped when the explainer settings change. The next request uses the new one.
    var explainer: any LabelExplainer
    private let recognizer: any TextRecognizer
    private let defaults: UserDefaults
    private let cameraStatus: @MainActor () -> CameraScanStatus
    private var task: Task<Void, Never>?
    private var generation = 0

    init(
        explainer: any LabelExplainer,
        recognizer: any TextRecognizer = VisionTextRecognizer(),
        defaults: UserDefaults = .standard,
        cameraStatus: @escaping @MainActor () -> CameraScanStatus = { CameraScanStatus.current }
    ) {
        self.explainer = explainer
        self.recognizer = recognizer
        self.defaults = defaults
        self.cameraStatus = cameraStatus
        self.avoidingText = defaults.string(forKey: Self.avoidingDefaultsKey) ?? ""
    }

    /// The avoid list as separate entries. Splits on commas, semicolons, new lines, and " and ".
    var avoiding: [String] { Self.parseAvoiding(avoidingText) }

    /// True when there's something to explain.
    var canAnalyze: Bool { !labelText.trimmed.isEmpty && state != .loading && !isReadingPhoto }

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

    /// The text sent to the explainer: the ingredient text, then the photo's Nutrition Facts (if any) in its own
    /// "Nutrition Facts:" section.
    static func explainText(ingredients: String, nutrition: String?) -> String {
        let ingredients = ingredients.trimmed
        guard let nutrition = nutrition?.trimmed, !nutrition.isEmpty, !ingredients.isEmpty else { return ingredients }
        return ingredients + "\n\nNutrition Facts:\n" + nutrition
    }

    /// Starts an analysis and returns the task so callers (and tests) can await it.
    @discardableResult
    func analyze() -> Task<Void, Never> {
        task?.cancel()
        let text = Self.explainText(ingredients: labelText, nutrition: photoNutritionText)
        let request = ExplainRequest(labelText: text, avoiding: avoiding).normalized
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

    /// Reads a picked photo on device, puts the ingredient text in the editor, and explains it.
    ///
    /// `load` returns the image data (nil if the photo couldn't be loaded). Only the extracted text is ever sent on.
    @discardableResult
    func readPhoto(_ load: @escaping @Sendable () async throws -> Data?) -> Task<Void, Never> {
        startReading {
            guard let data = try await load(), let image = UIImage(data: data) else { throw OCRError.unreadableImage }
            return image
        }
    }

    /// Opens the live camera when it can be used. Otherwise shows a short notice that points to photo or paste.
    func startCameraScan() {
        let status = cameraStatus()
        cameraNotice = status.notice
        isShowingCamera = status == .available
    }

    /// Reads a photo captured by the live camera, on device, then explains it.
    @discardableResult
    func readCapturedImage(_ image: UIImage) -> Task<Void, Never> {
        startReading { image }
    }

    private func startReading(_ load: @escaping @Sendable () async throws -> UIImage) -> Task<Void, Never> {
        task?.cancel()
        cameraNotice = nil
        generation += 1
        let myGeneration = generation
        state = .idle
        isReadingPhoto = true
        let recognizer = recognizer
        let newTask = Task { [weak self] in
            let outcome: Result<CleanedLabel, OCRError>
            do {
                outcome = .success(try await Self.recognize(load: load, with: recognizer))
            } catch is CancellationError {
                return
            } catch let error as OCRError {
                outcome = .failure(error)
            } catch {
                outcome = .failure(.unreadableImage)
            }
            guard let self, self.generation == myGeneration, !Task.isCancelled else { return }
            self.isReadingPhoto = false
            switch outcome {
            case .success(let cleaned):
                // A panel from a nutrition-only photo just before is kept if this photo has none.
                let kept = self.awaitingIngredients ? self.photoNutritionText : nil
                let nutrition = cleaned.nutritionText.isEmpty ? kept : cleaned.nutritionText
                self.awaitingIngredients = false
                self.labelText = cleaned.ingredientText
                self.photoFullText = cleaned.fullText
                self.photoNutritionText = nutrition
                self.task = nil // so analyze() doesn't cancel this task
                await self.analyze().value
            case .failure(.nutritionOnly(let nutritionText)):
                // Keep the panel so it's sent with the ingredient list once that's photographed or pasted.
                self.photoNutritionText = nutritionText
                self.awaitingIngredients = true
                self.state = .error(OCRError.nutritionOnly(nutritionText: nutritionText).errorDescription ?? Self.genericError)
            case .failure(let error):
                self.state = .error(error.errorDescription ?? Self.genericError)
            }
        }
        task = newTask
        return newTask
    }

    /// Photo → cleaned label text, off the main actor.
    private nonisolated static func recognize(
        load: @Sendable () async throws -> UIImage,
        with recognizer: any TextRecognizer
    ) async throws -> CleanedLabel {
        let image = try await load()
        try Task.checkCancellation()
        return try await recognizer.readLabel(from: image)
    }

    /// Stops a running request or photo read and goes back to the form.
    func cancel() {
        task?.cancel()
        task = nil
        generation += 1
        isReadingPhoto = false
        if state == .loading { state = .idle }
    }

    /// Leaves the result or error and goes back to the form. Keeps the text so the user can edit it.
    func dismissResult() {
        cancel()
        state = .idle
    }

    /// Replaces the label text with pasted text. Nutrition Facts from an earlier photo are dropped, unless that
    /// photo showed only the panel and is waiting for its ingredient list.
    func paste(_ text: String) {
        if !awaitingIngredients { photoNutritionText = nil }
        labelText = text
    }

    /// Clears the label text and goes back to the form. The avoid list stays.
    func reset() {
        dismissResult()
        awaitingIngredients = false
        labelText = ""
        photoFullText = nil
        photoNutritionText = nil
    }

    static let genericError = "Something went wrong. Try again."
}
