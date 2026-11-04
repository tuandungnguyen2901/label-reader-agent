import SwiftData
import XCTest
@testable import LabelReader

/// Compare with one or both products taken from My Shelf. Stored results only, no explainer call.
@MainActor
final class CompareFromShelfTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var container: ModelContainer!
    private var store: ShelfStore!

    override func setUp() async throws {
        suiteName = "CompareFromShelfTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        container = try ShelfStore.makeContainer(inMemory: true)
        store = ShelfStore(context: container.mainContext)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        store = nil
        container = nil
    }

    private func analysis(_ label: String, avoiding: [String] = []) -> LabelAnalysis {
        MockExplainer.analysis(for: MockExplainer.splitIngredients(label), avoiding: avoiding)
    }

    private func saved(_ label: String, name: String) throws -> SavedScan {
        let scan = try store.autoSave(labelText: label, analysis: analysis(label))
        try store.rename(scan, to: name)
        return scan
    }

    private func makeModel(first: SavedScan, explainer: any LabelExplainer = MockExplainer(), avoiding: [String] = []) throws
        -> CompareViewModel {
        let model = CompareViewModel(
            first: try XCTUnwrap(first.analysis), avoiding: avoiding,
            second: ScanViewModel(explainer: explainer, defaults: defaults)
        )
        model.useFirstFromShelf(id: first.id, name: first.name)
        return model
    }

    func testShelfPlusShelfUsesSavedNamesWithoutCallingTheExplainer() throws {
        let candy = try saved("water, sugar, red 40", name: "Fizzy pop")
        let oats = try saved("oats, salt", name: "Plain oats")
        let explainer = CountingExplainer()
        let model = try makeModel(first: candy, explainer: explainer)

        XCTAssertEqual(model.firstShelfID, candy.id)
        XCTAssertNil(model.result)
        XCTAssertTrue(model.pickSecond(from: oats))

        let result = try XCTUnwrap(model.result)
        XCTAssertEqual(result.winner, .second)
        XCTAssertEqual(result.answer, "Better pick: Plain oats")
        XCTAssertEqual(result.summary(for: .first).name, "Fizzy pop")
        XCTAssertEqual(model.secondShelfID, oats.id)
        XCTAssertEqual(explainer.calls, 0, "Stored results are used offline")
    }

    func testShelfFirstPlusFreshScanSecond() async throws {
        let oats = try saved("oats, salt", name: "Plain oats")
        let model = try makeModel(first: oats)
        model.second.labelText = "Ingredients: water, sugar, red 40"
        await model.second.analyze().value

        let result = try XCTUnwrap(model.result)
        XCTAssertEqual(result.winner, .first)
        XCTAssertEqual(result.answer, "Better pick: Plain oats")
        XCTAssertNil(model.secondShelfID)
    }

    func testFreshFirstPlusShelfSecond() throws {
        let oats = try saved("oats, salt", name: "Plain oats")
        let model = CompareViewModel(
            first: analysis("water, sugar, red 40"), avoiding: [],
            second: ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        )
        XCTAssertNil(model.firstShelfID)
        model.pickSecond(from: oats)
        XCTAssertEqual(model.result?.answer, "Better pick: Plain oats")
    }

    func testShelfPickRespectsAvoidList() throws {
        let nuts = try saved("peanuts, salt", name: "Nut mix")
        let oats = try saved("oats, salt", name: "Plain oats")
        let model = try makeModel(first: nuts, avoiding: ["peanuts"])
        model.pickSecond(from: oats)
        XCTAssertEqual(model.result?.winner, .second)
        XCTAssertEqual(model.result?.reasons, ["No peanuts (you're avoiding)"])
    }

    func testChangeSecondAfterShelfPickClearsItsName() throws {
        let candy = try saved("water, sugar, red 40", name: "Fizzy pop")
        let oats = try saved("oats, salt", name: "Plain oats")
        let model = try makeModel(first: candy)
        model.pickSecond(from: oats)
        XCTAssertTrue(model.hasSecond)

        model.changeSecond()
        XCTAssertFalse(model.hasSecond)
        XCTAssertNil(model.result)
        XCTAssertEqual(model.secondName, "")
        XCTAssertNil(model.secondShelfID)
        XCTAssertEqual(model.firstName, "Fizzy pop", "The first side keeps its saved name")
    }

    func testShelfPickReplacesAFreshSecondResult() async throws {
        let candy = try saved("water, sugar, red 40", name: "Fizzy pop")
        let oats = try saved("oats, salt", name: "Plain oats")
        let model = try makeModel(first: oats)
        model.second.labelText = "oats, salt"
        await model.second.analyze().value
        XCTAssertEqual(model.result?.winner, nil)

        model.pickSecond(from: candy)
        XCTAssertEqual(model.result?.winner, .first)
        XCTAssertEqual(model.result?.summary(for: .second).name, "Fizzy pop")
    }

    func testUnreadableShelfItemIsNotPicked() throws {
        let oats = try saved("oats, salt", name: "Plain oats")
        let broken = try saved("sugar", name: "Broken")
        broken.resultJSON = Data("not json".utf8)
        let model = try makeModel(first: oats)
        XCTAssertFalse(model.pickSecond(from: broken))
        XCTAssertNil(model.result)
    }
}

/// Counts explainer calls, to prove Shelf picks never call it.
private final class CountingExplainer: LabelExplainer, @unchecked Sendable {
    private(set) var calls = 0

    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis {
        calls += 1
        return try await MockExplainer().explain(request)
    }
}
