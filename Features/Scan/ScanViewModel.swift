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
    /// Label text typed, pasted, or filled in by OCR.
    var labelText: String = ""
    /// Free text like "vegan, peanuts, low sugar". Saved on every change.
    var avoidingText: String {
        didSet { defaults.set(avoidingText, forKey: Self.avoidingDefaultsKey) }
    }

    /// True while picked or captured photos are being loaded and read on device ("Reading label...").
    private(set) var isReadingPhoto = false
    /// Which photo is being read, for "Reading label (2 of 3)...". Nil when not reading.
    private(set) var readingProgress: (current: Int, total: Int)?
    /// The photos behind the current text, in order, as small thumbnails. Removable before explaining again.
    private(set) var pages: [ScanPage] = []
    /// Shown when the text read from the photos looks poor, so it's opened for fixing instead of explained.
    private(set) var reviewNotice: String?
    /// True when the text box is unfolded (Paste text / Fix text, or poor OCR).
    var showsTextEditor = false
    /// Goes up by one each time photos are read successfully. Drives the light haptic.
    private(set) var scanSuccessCount = 0
    /// Every readable line from the last photo, Nutrition Facts included. Nil for typed or pasted text.
    private(set) var photoFullText: String?
    /// True while the live camera sheet is up.
    var isShowingCamera = false
    /// Shown when the user taps Scan but the camera can't be used (simulator, no permission).
    private(set) var cameraNotice: String?

    /// Called with the explained label text and its result each time a new result arrives (Shelf auto-save).
    /// `frontPhotoName` and `frontText` are read at that moment to title the Shelf item.
    var onResult: ((String, LabelAnalysis) -> Void)?
    /// Called with the explained label text, a product name, and whether the user typed it (true) or it was read
    /// from a front photo (false). A typed name renames the Shelf item; a read one only replaces an automatic name.
    var onProductName: ((String, String, Bool) -> Void)?

    /// Product name read from a photo of the front of the package, or typed. Nil until the user gives one.
    private(set) var productName: String?
    /// True when `productName` was typed rather than read from a photo.
    private(set) var productNameIsTyped = false
    /// Other readable lines from the photos (front of pack, company lines), sent only to name the product.
    /// Nil for typed or pasted text.
    private(set) var frontText: String?
    /// True while the front photo is being read.
    private(set) var isReadingName = false
    /// Shown when no name could be read from the front photo.
    private(set) var nameNotice: String?
    /// The label text of the current result, so a later name lands on the right Shelf item.
    private(set) var resultLabelText: String?

    /// Swapped when the explainer settings change. The next request uses the new one.
    var explainer: any LabelExplainer
    private let recognizer: any TextRecognizer
    private let nameReader: any ProductNameReader
    private var nameTask: Task<Void, Never>?
    private let defaults: UserDefaults
    private let cameraStatus: @MainActor () -> CameraScanStatus
    private var task: Task<Void, Never>?
    private var generation = 0

    init(
        explainer: any LabelExplainer,
        recognizer: any TextRecognizer = VisionTextRecognizer(),
        nameReader: any ProductNameReader = VisionProductNameReader(),
        defaults: UserDefaults = .standard,
        cameraStatus: @escaping @MainActor () -> CameraScanStatus = { CameraScanStatus.current }
    ) {
        self.explainer = explainer
        self.recognizer = recognizer
        self.nameReader = nameReader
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

    /// Starts an analysis and returns the task so callers (and tests) can await it.
    @discardableResult
    func analyze() -> Task<Void, Never> {
        task?.cancel()
        reviewNotice = nil
        let request = ExplainRequest(labelText: labelText, avoiding: avoiding, frontText: frontText).normalized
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
            if case .result(let analysis) = outcome {
                self.resultLabelText = request.labelText
                self.onResult?(request.labelText, analysis)
                // A front-photo name was already used to title the saved item; a typed one is a rename.
                if self.productNameIsTyped, let name = self.productName {
                    self.onProductName?(request.labelText, name, true)
                }
            }
        }
        task = newTask
        return newTask
    }

    /// Reads a picked photo on device, puts the ingredient text in the editor, and explains it.
    ///
    /// `load` returns the image data (nil if the photo couldn't be loaded). Only the extracted text is ever sent on.
    /// Always explains, whatever the text looks like (used by Compare).
    @discardableResult
    func readPhoto(_ load: @escaping @Sendable () async throws -> Data?) -> Task<Void, Never> {
        startReading([Self.imageLoader(load)], reviewPoorText: false)
    }

    /// Reads several picked photos of one label, in order, merges their text, and explains it once.
    /// When the text looks poor it opens the text box with a notice instead of explaining.
    @discardableResult
    func readPhotos(_ loads: [@Sendable () async throws -> Data?]) -> Task<Void, Never> {
        startReading(loads.map(Self.imageLoader), reviewPoorText: true)
    }

    /// Reads one or more camera shots of one label, like `readPhotos`.
    @discardableResult
    func readCapturedImages(_ images: [UIImage]) -> Task<Void, Never> {
        startReading(images.map { image in { image } }, reviewPoorText: true)
    }

    private nonisolated static func imageLoader(
        _ load: @escaping @Sendable () async throws -> Data?
    ) -> @Sendable () async throws -> UIImage {
        {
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

    /// Reads a photo captured by the live camera, on device, then explains it (always; used by Compare and Rescan).
    @discardableResult
    func readCapturedImage(_ image: UIImage) -> Task<Void, Never> {
        startReading([{ image }], reviewPoorText: false)
    }

    /// One photo, read: its thumbnail, its raw lines, and the full image (only kept while reading, for the name).
    private struct ReadPage: Sendable {
        var page: ScanPage
        var image: UIImage
    }

    private func startReading(
        _ loads: [@Sendable () async throws -> UIImage],
        reviewPoorText: Bool
    ) -> Task<Void, Never> {
        task?.cancel()
        cameraNotice = nil
        reviewNotice = nil
        clearProductName()
        generation += 1
        let myGeneration = generation
        state = .idle
        isReadingPhoto = true
        readingProgress = (1, loads.count)
        let recognizer = recognizer
        let nameReader = nameReader
        let newTask = Task { [weak self] in
            var read: [ReadPage] = []
            var firstError: OCRError?
            for (index, load) in loads.enumerated() {
                if index > 0 {
                    guard let self, self.generation == myGeneration else { return }
                    self.readingProgress = (index + 1, loads.count)
                }
                do {
                    read.append(try await Self.readPage(load: load, with: recognizer))
                } catch is CancellationError {
                    return
                } catch let error as OCRError {
                    firstError = firstError ?? error
                } catch {
                    firstError = firstError ?? .unreadableImage
                }
                if Task.isCancelled { return }
            }

            // With several photos, one that looks like the package front gives the name instead of text.
            var frontName: String?
            if read.count > 1,
               read.contains(where: { $0.page.lines.joined(separator: " ").lowercased().contains("ingredient") }),
               let front = read.firstIndex(where: { ScanTextMerger.looksLikeFront($0.page.lines) }),
               let raw = try? await nameReader.readName(from: read[front].image),
               let name = ProductTitle.usableName(raw, trimNoise: true) {
                frontName = name
                read[front].page.isFront = true
            }

            guard let self, self.generation == myGeneration, !Task.isCancelled else { return }
            let pages = read.map(\.page)
            let merged = Self.merge(pages)
            self.isReadingPhoto = false
            self.readingProgress = nil
            guard !merged.isEmpty else {
                self.state = .error((firstError ?? .noText).errorDescription ?? Self.genericError)
                return
            }
            self.pages = pages
            self.labelText = merged.text
            self.photoFullText = merged.fullText
            self.frontText = Self.frontText(pages, labelText: merged.text)
            if let frontName {
                self.productName = frontName
                self.productNameIsTyped = false
            }
            self.scanSuccessCount += 1
            if reviewPoorText, let notice = ScanTextQuality.notice(for: ScanTextQuality.problems(merged.text)) {
                self.reviewNotice = notice
                self.showsTextEditor = true
                return
            }
            self.task = nil // so analyze() doesn't cancel this task
            await self.analyze().value
        }
        task = newTask
        return newTask
    }

    /// Every readable line that isn't in the label text (front photo first), capped, for naming the product.
    private static func frontText(_ pages: [ScanPage], labelText: String) -> String? {
        FrontText.make(pages: pages.map { ($0.lines, $0.isFront) }, labelText: labelText)
    }

    /// Text from the pages that aren't the package front.
    private static func merge(_ pages: [ScanPage]) -> MergedScanText {
        ScanTextMerger.merge(pageLines: pages.filter { !$0.isFront }.map(\.lines))
    }

    /// Removes one photo and rebuilds the text from the others (no new OCR). Removing the last one clears the text.
    func removePage(_ id: ScanPage.ID) {
        guard let index = pages.firstIndex(where: { $0.id == id }), !isReadingPhoto, !isLoading else { return }
        let removed = pages.remove(at: index)
        if removed.isFront, !productNameIsTyped { productName = nil }
        reviewNotice = nil
        if case .error = state { state = .idle }
        if pages.isEmpty {
            labelText = ""
            photoFullText = nil
            frontText = nil
        } else {
            let merged = Self.merge(pages)
            labelText = merged.text
            photoFullText = merged.fullText
            frontText = Self.frontText(pages, labelText: merged.text)
        }
    }

    /// Unfolds the text box so the read text can be fixed.
    func openTextEditor() {
        showsTextEditor = true
    }

    /// Reads the product name from a photo of the front of the package, on device. Only the name is kept.
    @discardableResult
    func readFrontImage(_ image: UIImage) -> Task<Void, Never> {
        nameTask?.cancel()
        nameNotice = nil
        isReadingName = true
        let reader = nameReader
        let newTask = Task { [weak self] in
            let name = try? await reader.readName(from: image)
            guard let self, !Task.isCancelled else { return }
            self.isReadingName = false
            self.applyName(name, typed: false)
        }
        nameTask = newTask
        return newTask
    }

    /// Sets a typed or read name. Empty (or, for a read name, OCR debris) shows a notice and keeps the old name.
    /// A typed name always wins over a read one.
    func applyName(_ raw: String?, typed: Bool = true) {
        let name = typed ? raw?.trimmed : raw.flatMap { ProductTitle.usableName($0, trimNoise: true) }
        guard let name, !name.isEmpty else {
            nameNotice = "Couldn't read a name. Get the brand and product name in the frame, or type it."
            return
        }
        nameNotice = nil
        if !typed, productNameIsTyped { return }
        productName = name
        productNameIsTyped = typed
        if let text = resultLabelText { onProductName?(text, name, typed) }
    }

    /// The front-photo name, when the name wasn't typed. Used to title the saved item.
    var frontPhotoName: String? { productNameIsTyped ? nil : productName }

    /// The name to show on the Result screen: a typed name, else the title chain's front-photo or answer name
    /// (the answer's spelling wins when it fixes the photo's, "Dorites" -> "Doritos"). Nil shows the headline.
    var resultTitle: String? {
        if productNameIsTyped, let productName { return productName }
        guard let analysis else { return productName }
        let title = ProductTitle.make(frontName: productName, analysis: analysis, labelText: resultLabelText ?? labelText)
        return title.source == .front || title.source == .answer ? title.name : nil
    }

    /// Photo → thumbnail and raw OCR lines, off the main actor. Throws `.noText` if nothing readable came out.
    private nonisolated static func readPage(
        load: @Sendable () async throws -> UIImage,
        with recognizer: any TextRecognizer
    ) async throws -> ReadPage {
        let image = try await load()
        try Task.checkCancellation()
        guard let cgImage = image.cgImage else { throw OCRError.unreadableImage }
        let lines = try await recognizer.recognizeLines(
            in: cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation))
        try Task.checkCancellation()
        guard !OCRTextCleaner.clean(lines: lines).fullText.isEmpty else { throw OCRError.noText }
        let thumbnail = ScanPage.thumbnail(of: image)
        return ReadPage(page: ScanPage(thumbnail: thumbnail, lines: lines), image: image)
    }

    /// Stops a running request or photo read and goes back to the form.
    func cancel() {
        task?.cancel()
        task = nil
        generation += 1
        isReadingPhoto = false
        readingProgress = nil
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
        photoFullText = nil
        frontText = nil
        pages = []
        reviewNotice = nil
        showsTextEditor = false
        clearProductName()
    }

    /// Forgets the product name, for a new product.
    func clearProductName() {
        nameTask?.cancel()
        isReadingName = false
        productName = nil
        productNameIsTyped = false
        nameNotice = nil
        resultLabelText = nil
    }

    static let genericError = "Something went wrong. Try again."

    // MARK: - Avoid list

    /// One-tap avoid choices on the Scan screen, stored lowercase like typed entries.
    static let commonAvoids = ["vegan", "vegetarian", "gluten", "peanuts", "tree nuts", "milk", "soy", "eggs", "low sugar"]

    /// True when `item` is already on the avoid list (ignoring case).
    func isAvoiding(_ item: String) -> Bool {
        avoiding.contains { $0.caseInsensitiveCompare(item.trimmed) == .orderedSame }
    }

    /// Adds entries to the avoid list. Takes the same separators as the text ("milk, soy").
    func addAvoid(_ raw: String) {
        let new = Self.parseAvoiding(raw).filter { !isAvoiding($0) }
        guard !new.isEmpty else { return }
        setAvoiding(avoiding + new)
    }

    /// Removes one entry from the avoid list (ignoring case).
    func removeAvoid(_ item: String) {
        setAvoiding(avoiding.filter { $0.caseInsensitiveCompare(item.trimmed) != .orderedSame })
    }

    /// Adds the entry if it's missing, removes it if it's there.
    func toggleAvoid(_ item: String) {
        isAvoiding(item) ? removeAvoid(item) : addAvoid(item)
    }

    /// Stored as the same comma-separated text as always ("vegan, peanuts, low sugar"), under the same key.
    private func setAvoiding(_ items: [String]) {
        avoidingText = items.joined(separator: ", ")
    }

    /// Picks up an avoid list saved elsewhere (onboarding) since this screen last loaded it.
    func reloadAvoiding() {
        let stored = defaults.string(forKey: Self.avoidingDefaultsKey) ?? ""
        if stored != avoidingText { avoidingText = stored }
    }
}

/// One photo of a label: a small thumbnail to show and the lines read from it. The full photo isn't kept.
struct ScanPage: Identifiable, Equatable, @unchecked Sendable {
    let id: UUID
    let thumbnail: UIImage
    /// Raw OCR lines in reading order.
    let lines: [String]
    /// True when this looks like the package front and its product name was used; its text is left out.
    var isFront: Bool

    init(id: UUID = UUID(), thumbnail: UIImage, lines: [String], isFront: Bool = false) {
        self.id = id
        self.thumbnail = thumbnail
        self.lines = lines
        self.isFront = isFront
    }

    static func == (a: ScanPage, b: ScanPage) -> Bool {
        a.id == b.id && a.lines == b.lines && a.isFront == b.isFront
    }

    /// About 240pt on the long side, enough for a sharp thumbnail without holding a full photo in memory.
    static func thumbnail(of image: UIImage, maxSide: CGFloat = 240) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        return image.preparingThumbnail(of: target) ?? image
    }
}
