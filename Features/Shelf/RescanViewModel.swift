import Foundation
import Observation
import UIKit

/// Rescans one saved item the user chose: new label text in, "What changed" out.
///
/// The diff is always against that item's stored result, and the new result replaces that same item through
/// `onSave`. Nothing guesses which product it is.
@MainActor
@Observable
final class RescanViewModel {
    enum State: Equatable {
        case input
        case loading
        case done(ScanDiff, LabelAnalysis)
        case error(String)
    }

    private(set) var state: State = .input
    /// New label text, typed, pasted, or read from a photo.
    var labelText = ""
    private(set) var isReadingPhoto = false
    /// Shown when the camera can't be used.
    private(set) var cameraNotice: String?
    var isShowingCamera = false

    /// The stored result being checked.
    let oldAnalysis: LabelAnalysis
    /// The label text stored with the item, so the user can re-check it without scanning.
    let savedLabelText: String

    private let explainer: any LabelExplainer
    /// The "I'm avoiding..." list at the time of the rescan.
    let avoiding: [String]
    private let recognizer: any TextRecognizer
    private let cameraStatus: @MainActor () -> CameraScanStatus
    private let onSave: (String, LabelAnalysis) -> Void
    private var task: Task<Void, Never>?
    private var generation = 0

    init(
        oldAnalysis: LabelAnalysis,
        savedLabelText: String,
        explainer: any LabelExplainer,
        avoiding: [String],
        recognizer: any TextRecognizer = VisionTextRecognizer(),
        cameraStatus: @escaping @MainActor () -> CameraScanStatus = { CameraScanStatus.current },
        onSave: @escaping (String, LabelAnalysis) -> Void
    ) {
        self.oldAnalysis = oldAnalysis
        self.savedLabelText = savedLabelText
        self.explainer = explainer
        self.avoiding = avoiding
        self.recognizer = recognizer
        self.cameraStatus = cameraStatus
        self.onSave = onSave
    }

    var isLoading: Bool { state == .loading }
    var canRescan: Bool { !labelText.trimmed.isEmpty && !isLoading && !isReadingPhoto }

    var diff: ScanDiff? {
        if case .done(let diff, _) = state { return diff }
        return nil
    }

    var newAnalysis: LabelAnalysis? {
        if case .done(_, let analysis) = state { return analysis }
        return nil
    }

    var errorMessage: String? {
        if case .error(let message) = state { return message }
        return nil
    }

    func useSavedText() {
        labelText = savedLabelText
    }

    /// Explains the new text, compares it with the stored result, and saves it to the same item.
    @discardableResult
    func rescan() -> Task<Void, Never> {
        task?.cancel()
        let request = ExplainRequest(labelText: labelText, avoiding: avoiding).normalized
        guard !request.labelText.isEmpty else {
            state = .error(ExplainerError.emptyLabel.errorDescription ?? ScanViewModel.genericError)
            let done = Task<Void, Never> {}
            task = done
            return done
        }
        generation += 1
        let myGeneration = generation
        state = .loading
        let explainer = explainer
        let old = oldAnalysis
        let newTask = Task { [weak self] in
            let outcome: State
            do {
                let analysis = try await explainer.explain(request)
                outcome = .done(ScanDiff(old: old, new: analysis), analysis)
            } catch is CancellationError {
                return
            } catch let error as ExplainerError {
                if error == .cancelled { return }
                outcome = .error(error.errorDescription ?? ScanViewModel.genericError)
            } catch {
                outcome = .error(ScanViewModel.genericError)
            }
            guard let self, self.generation == myGeneration, !Task.isCancelled else { return }
            self.state = outcome
            if case .done(_, let analysis) = outcome { self.onSave(request.labelText, analysis) }
        }
        task = newTask
        return newTask
    }

    /// Reads a picked photo on device, puts the ingredient text in the editor, and checks it.
    @discardableResult
    func readPhoto(_ load: @escaping @Sendable () async throws -> Data?) -> Task<Void, Never> {
        startReading {
            guard let data = try await load(), let image = UIImage(data: data) else { throw OCRError.unreadableImage }
            return image
        }
    }

    @discardableResult
    func readCapturedImage(_ image: UIImage) -> Task<Void, Never> {
        startReading { image }
    }

    func startCameraScan() {
        let status = cameraStatus()
        cameraNotice = status.notice
        isShowingCamera = status == .available
    }

    func cancel() {
        task?.cancel()
        task = nil
        generation += 1
        isReadingPhoto = false
        if state == .loading { state = .input }
    }

    private func startReading(_ load: @escaping @Sendable () async throws -> UIImage) -> Task<Void, Never> {
        task?.cancel()
        cameraNotice = nil
        generation += 1
        let myGeneration = generation
        state = .input
        isReadingPhoto = true
        let recognizer = recognizer
        let newTask = Task { [weak self] in
            let outcome: Result<String, OCRError>
            do {
                let image = try await load()
                try Task.checkCancellation()
                outcome = .success(try await recognizer.readLabel(from: image).ingredientText)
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
            case .success(let text):
                self.labelText = text
                self.task = nil
                await self.rescan().value
            case .failure(let error):
                self.state = .error(error.errorDescription ?? ScanViewModel.genericError)
            }
        }
        task = newTask
        return newTask
    }
}
