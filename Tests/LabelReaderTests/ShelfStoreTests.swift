import SwiftData
import XCTest
@testable import LabelReader

@MainActor
final class ShelfStoreTests: XCTestCase {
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

    private func analysis(
        _ headline: String = "Mostly oats",
        ingredients: [String] = ["Oats", "Sugar"],
        allergens: [String] = []
    ) -> LabelAnalysis {
        LabelAnalysis(
            headline: headline,
            summary: "Two sentences. Here.",
            verdict: .okay,
            allergens: allergens,
            ingredients: ingredients.enumerated().map { Ingredient(position: $0.offset, name: $0.element) }
        )
    }

    func testAutoSaveStoresEverything() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let a = analysis(allergens: ["Milk"])
        let scan = try store.autoSave(labelText: "  Oats, Sugar  ", analysis: a, date: date)

        XCTAssertEqual(scan.name, "Mostly oats")
        XCTAssertEqual(scan.labelText, "Oats, Sugar")
        XCTAssertEqual(scan.scannedAt, date)
        XCTAssertFalse(scan.isPinned)
        XCTAssertEqual(scan.ingredientNames, ["Oats", "Sugar"])
        XCTAssertEqual(scan.allergens, ["Milk"])
        XCTAssertEqual(scan.analysis, a, "stored JSON round-trips to the same result")
        XCTAssertEqual(try store.count(), 1)
    }

    func testReopenFromFreshContextNeedsNoExplainer() throws {
        let a = analysis()
        let id = try store.autoSave(labelText: "Oats, Sugar", analysis: a).id
        let other = ShelfStore(context: ModelContext(container))
        XCTAssertEqual(try other.item(id: id)?.analysis, a)
    }

    func testSameLabelTextUpdatesInsteadOfDuplicating() throws {
        let first = try store.autoSave(labelText: "Oats, Sugar", analysis: analysis("Old"), date: Date(timeIntervalSince1970: 1))
        try store.rename(first, to: "My oats")
        try store.setPinned(first, true)
        let second = try store.autoSave(labelText: "Oats, Sugar\n", analysis: analysis("New"), date: Date(timeIntervalSince1970: 2))

        XCTAssertEqual(try store.count(), 1)
        XCTAssertEqual(second.id, first.id)
        XCTAssertEqual(second.name, "My oats", "user's name is kept")
        XCTAssertTrue(second.isPinned, "pin is kept")
        XCTAssertEqual(second.analysis?.headline, "New")
        XCTAssertEqual(second.scannedAt, Date(timeIntervalSince1970: 2))
    }

    func testDifferentLabelsAreSeparateItems() throws {
        try store.autoSave(labelText: "Oats", analysis: analysis())
        try store.autoSave(labelText: "Rice", analysis: analysis())
        XCTAssertEqual(try store.count(), 2)
    }

    func testAllIsPinnedFirstThenNewestFirst() throws {
        let old = try store.autoSave(labelText: "A", analysis: analysis("A"), date: Date(timeIntervalSince1970: 10))
        try store.autoSave(labelText: "B", analysis: analysis("B"), date: Date(timeIntervalSince1970: 30))
        try store.autoSave(labelText: "C", analysis: analysis("C"), date: Date(timeIntervalSince1970: 20))
        try store.setPinned(old, true)
        XCTAssertEqual(try store.all().map(\.name), ["A", "B", "C"])
    }

    func testRenameIgnoresBlank() throws {
        let scan = try store.autoSave(labelText: "A", analysis: analysis("Headline"))
        try store.rename(scan, to: "   ")
        XCTAssertEqual(scan.name, "Headline")
        try store.rename(scan, to: "  Granola  ")
        XCTAssertEqual(scan.name, "Granola")
    }

    func testDeleteAndDeleteAll() throws {
        let a = try store.autoSave(labelText: "A", analysis: analysis())
        try store.autoSave(labelText: "B", analysis: analysis())
        try store.autoSave(labelText: "C", analysis: analysis())
        try store.delete(a)
        XCTAssertEqual(try store.count(), 2)
        try store.deleteAll()
        XCTAssertEqual(try store.count(), 0)
    }

    func testDefaultNameFallbacks() {
        XCTAssertEqual(SavedScan.defaultName(for: analysis("  Hi  ")), "Hi")
        XCTAssertEqual(SavedScan.defaultName(for: analysis("", ingredients: ["Oats"])), "Oats")
        XCTAssertEqual(SavedScan.defaultName(for: analysis("", ingredients: [])), "Untitled scan")
    }

    func testInMemoryLaunchArgumentGivesEmptyStore() throws {
        let container = ShelfStore.makeAppContainer(arguments: [ShelfStore.inMemoryLaunchArgument])
        XCTAssertEqual(try ShelfStore(context: container.mainContext).count(), 0)
    }

    func testViewModelReportsEachResultForAutoSave() async {
        let suite = "ShelfStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        vm.onResult = { [store] text, analysis in _ = try? store!.autoSave(labelText: text, analysis: analysis) }
        vm.labelText = "Ingredients: oats, sugar, salt"
        await vm.analyze().value
        XCTAssertNotNil(vm.analysis)
        XCTAssertEqual(try store.count(), 1)
        XCTAssertEqual(try store.all().first?.analysis, vm.analysis)
    }

    func testErrorsAreNotSaved() async {
        let suite = "ShelfStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = ScanViewModel(explainer: MockExplainer(failure: .offline), defaults: defaults)
        var calls = 0
        vm.onResult = { _, _ in calls += 1 }
        vm.labelText = "oats"
        await vm.analyze().value
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertEqual(calls, 0)
    }
}
