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
        allergens: [String] = [],
        productName: String? = nil
    ) -> LabelAnalysis {
        LabelAnalysis(
            headline: headline,
            summary: "Two sentences. Here.",
            verdict: .okay,
            allergens: allergens,
            ingredients: ingredients.enumerated().map { Ingredient(position: $0.offset, name: $0.element) },
            productName: productName
        )
    }

    func testAutoSaveStoresEverything() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let a = analysis(allergens: ["Milk"], productName: "Rolled Oats")
        let scan = try store.autoSave(labelText: "  Oats, Sugar  ", analysis: a, date: date)

        XCTAssertEqual(scan.name, "Rolled Oats", "the product's name, not the headline")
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
        let old = try store.autoSave(labelText: "A", analysis: analysis(productName: "Aa"), date: Date(timeIntervalSince1970: 10))
        try store.autoSave(labelText: "B", analysis: analysis(productName: "Bb"), date: Date(timeIntervalSince1970: 30))
        try store.autoSave(labelText: "C", analysis: analysis(productName: "Cc"), date: Date(timeIntervalSince1970: 20))
        try store.setPinned(old, true)
        XCTAssertEqual(try store.all().map(\.name), ["Aa", "Bb", "Cc"])
    }

    func testRenameIgnoresBlank() throws {
        let scan = try store.autoSave(labelText: "A", analysis: analysis("Headline", productName: "Oat Bar"))
        try store.rename(scan, to: "   ")
        XCTAssertEqual(scan.name, "Oat Bar")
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
        XCTAssertEqual(SavedScan.defaultName(for: analysis("Hi", productName: "  Oat Bar  ")), "Oat Bar")
        XCTAssertEqual(SavedScan.defaultName(for: analysis("Hi"), labelText: "Dist. by: Trader Joe's, Monrovia"),
                       "Trader Joe's product")
        XCTAssertEqual(SavedScan.defaultName(for: analysis("Hi"), frontName: "Prego"), "Prego")
        XCTAssertEqual(SavedScan.defaultName(for: analysis("Hi")), "Unnamed product", "never the headline")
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
    func testStaleAfterThirtyDays() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 24 * 60 * 60
        let fresh = try SavedScan(name: "A", labelText: "A", analysis: analysis(), scannedAt: now.addingTimeInterval(-30 * day))
        let old = try SavedScan(name: "B", labelText: "B", analysis: analysis(), scannedAt: now.addingTimeInterval(-31 * day))
        XCTAssertFalse(fresh.isStale(now: now), "exactly 30 days is still fine")
        XCTAssertTrue(old.isStale(now: now))
    }

    func testReplaceKeepsIdentityNameAndPin() throws {
        let scan = try store.autoSave(labelText: "Oats, Sugar", analysis: analysis("Old"), date: Date(timeIntervalSince1970: 1))
        try store.rename(scan, to: "Breakfast")
        try store.setPinned(scan, true)
        let new = analysis("New", ingredients: ["Oats", "Sesame flour"], allergens: ["Sesame"])
        try store.replace(scan, labelText: " Oats, Sesame flour ", analysis: new, date: Date(timeIntervalSince1970: 5))

        XCTAssertEqual(try store.count(), 1)
        XCTAssertEqual(scan.name, "Breakfast")
        XCTAssertTrue(scan.isPinned)
        XCTAssertEqual(scan.labelText, "Oats, Sesame flour")
        XCTAssertEqual(scan.analysis, new)
        XCTAssertEqual(scan.ingredientNames, ["Oats", "Sesame flour"])
        XCTAssertEqual(scan.allergens, ["Sesame"])
        XCTAssertEqual(scan.scannedAt, Date(timeIntervalSince1970: 5))
    }

    func testSearchByNameOrIngredient() throws {
        let granola = try store.autoSave(labelText: "1", analysis: analysis("Crunchy granola", ingredients: ["Oats", "Honey"], productName: "Granola Crunch"))
        let bar = try store.autoSave(labelText: "2", analysis: analysis("Peanut bar", ingredients: ["Peanuts", "Sésame seeds"], productName: "Peanut Power Bar"))
        let items = try store.all()

        XCTAssertEqual(ShelfStore.shown(items, query: "").count, 2, "blank search shows everything")
        XCTAssertEqual(ShelfStore.shown(items, query: "  GRANOLA ").map(\.id), [granola.id], "by name, any case")
        XCTAssertEqual(ShelfStore.shown(items, query: "honey").map(\.id), [granola.id], "by ingredient")
        XCTAssertEqual(ShelfStore.shown(items, query: "sesame").map(\.id), [bar.id], "accents don't matter")
        XCTAssertEqual(ShelfStore.shown(items, query: "peanut sesame").map(\.id), [bar.id], "every word must match")
        XCTAssertTrue(ShelfStore.shown(items, query: "peanut honey").isEmpty)
        XCTAssertTrue(ShelfStore.shown(items, query: "kale").isEmpty)
    }

    func testDeleteAllEmptiesTheShelfForOtherReaders() throws {
        try store.autoSave(labelText: "A", analysis: analysis())
        try store.autoSave(labelText: "B", analysis: analysis())
        try store.deleteAll()
        XCTAssertEqual(try ShelfStore(context: ModelContext(container)).count(), 0)
    }
}
