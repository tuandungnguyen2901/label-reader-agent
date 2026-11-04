import SwiftData
import UIKit
import XCTest
@testable import LabelReader

@MainActor
final class RescanViewModelTests: XCTestCase {
    private var container: ModelContainer!
    private var store: ShelfStore!

    override func setUp() async throws {
        container = try ShelfStore.makeContainer(inMemory: true)
        store = ShelfStore(context: container.mainContext)
    }

    override func tearDown() async throws {
        store = nil
        container = nil
    }

    /// Saves a mock result for `text`, the way auto-save does.
    private func saved(_ text: String) async throws -> SavedScan {
        let analysis = try await MockExplainer().explain(ExplainRequest(labelText: text))
        return try store.autoSave(labelText: text, analysis: analysis, date: Date(timeIntervalSince1970: 1))
    }

    private func model(for scan: SavedScan, explainer: any LabelExplainer = MockExplainer(),
                       recognizer: any TextRecognizer = StubTextRecognizer(lines: [])) -> RescanViewModel {
        let store = store!
        return RescanViewModel(
            oldAnalysis: scan.analysis!,
            savedLabelText: scan.labelText,
            explainer: explainer,
            avoiding: [],
            recognizer: recognizer,
            cameraStatus: { .unsupported },
            onSave: { text, analysis in try? store.replace(scan, labelText: text, analysis: analysis) }
        )
    }

    func testRescanShowsWhatChangedAndUpdatesTheSameItem() async throws {
        let scan = try await saved("Ingredients: wheat flour, sugar")
        try store.rename(scan, to: "Crackers")
        _ = try await saved("Ingredients: rice") // another item, never touched

        let vm = model(for: scan)
        XCTAssertEqual(vm.state, .input)
        XCTAssertFalse(vm.canRescan)
        vm.labelText = "Ingredients: wheat flour, sugar, sesame flour"
        XCTAssertTrue(vm.canRescan)
        await vm.rescan().value

        let diff = try XCTUnwrap(vm.diff)
        XCTAssertTrue(diff.changes.map(\.text).contains("New: sesame flour"), "\(diff.changes)")
        XCTAssertEqual(try store.count(), 2, "no new item")
        XCTAssertEqual(scan.name, "Crackers", "same item, name kept")
        XCTAssertEqual(scan.labelText, "Ingredients: wheat flour, sugar, sesame flour")
        XCTAssertEqual(scan.analysis, vm.newAnalysis)
        XCTAssertGreaterThan(scan.scannedAt, Date(timeIntervalSince1970: 1), "date moves to now")
    }

    func testSameTextShowsNoChanges() async throws {
        let scan = try await saved("Ingredients: water, salt")
        let vm = model(for: scan)
        vm.useSavedText()
        XCTAssertEqual(vm.labelText, "Ingredients: water, salt")
        await vm.rescan().value
        XCTAssertEqual(vm.diff?.isEmpty, true)
    }

    func testErrorKeepsTheSavedResult() async throws {
        let scan = try await saved("Ingredients: water, salt")
        let before = scan.analysis
        let vm = model(for: scan, explainer: MockExplainer(failure: .offline))
        vm.labelText = "Ingredients: water"
        await vm.rescan().value
        XCTAssertEqual(vm.errorMessage, ExplainerError.offline.errorDescription)
        XCTAssertNil(vm.diff)
        XCTAssertEqual(scan.analysis, before)
        XCTAssertEqual(scan.scannedAt, Date(timeIntervalSince1970: 1))
    }

    func testEmptyTextIsAnError() async throws {
        let scan = try await saved("Ingredients: water")
        let vm = model(for: scan)
        vm.labelText = "   "
        await vm.rescan().value
        XCTAssertNotNil(vm.errorMessage)
    }

    func testPhotoIsReadThenChecked() async throws {
        let scan = try await saved("Ingredients: oats, sugar")
        let vm = model(for: scan, recognizer: StubTextRecognizer(lines: ["Ingredients: oats, sugar, peanuts."]))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        await vm.readCapturedImage(image).value
        XCTAssertFalse(vm.isReadingPhoto)
        XCTAssertTrue(vm.labelText.lowercased().contains("peanuts"), vm.labelText)
        let texts = vm.diff?.changes.map(\.text) ?? []
        XCTAssertEqual(texts.first, "New allergen: peanuts", "allergens first: \(texts)")
        XCTAssertTrue(texts.contains { $0.hasPrefix("New: ") && $0.lowercased().contains("peanuts") }, "\(texts)")
    }

    func testCameraNoticeWhenUnavailable() async throws {
        let scan = try await saved("Ingredients: oats")
        let vm = model(for: scan)
        vm.startCameraScan()
        XCTAssertFalse(vm.isShowingCamera)
        XCTAssertNotNil(vm.cameraNotice)
    }
}
