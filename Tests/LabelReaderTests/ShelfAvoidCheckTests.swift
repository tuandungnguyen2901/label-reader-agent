import SwiftData
import XCTest
@testable import LabelReader

final class ShelfAvoidCheckTests: XCTestCase {
    private let barID = UUID()
    private let cookieID = UUID()
    private let oatsID = UUID()

    private var items: [ShelfAllergenEntry] {
        [
            ShelfAllergenEntry(id: barID, name: "Peanut bar", allergens: ["Peanuts", "Soy"]),
            ShelfAllergenEntry(id: cookieID, name: "Cookies", allergens: ["Wheat", "Milk", "Tree nuts"]),
            ShelfAllergenEntry(id: oatsID, name: "Oats", allergens: []),
        ]
    }

    func testMatchesUseStoredAllergens() {
        let matches = ShelfAvoidCheck.matches(in: items, avoiding: ["peanut", "milk"])
        XCTAssertEqual(matches, [
            ShelfAvoidMatch(id: barID, name: "Peanut bar", allergens: ["Peanuts"]),
            ShelfAvoidMatch(id: cookieID, name: "Cookies", allergens: ["Milk"]),
        ])
    }

    func testEmptyAvoidListMatchesNothing() {
        XCTAssertEqual(ShelfAvoidCheck.matches(in: items, avoiding: []), [])
        XCTAssertEqual(ShelfAvoidCheck.newMatches(in: items, previous: ["milk"], current: []), [])
    }

    func testNewMatchesOnlyShowsWhatChanged() {
        let fresh = ShelfAvoidCheck.newMatches(in: items, previous: ["milk"], current: ["milk", "soy", "nuts"])
        XCTAssertEqual(fresh, [
            ShelfAvoidMatch(id: barID, name: "Peanut bar", allergens: ["Soy"]),
            ShelfAvoidMatch(id: cookieID, name: "Cookies", allergens: ["Tree nuts"]),
        ], "Milk matched before, so it isn't new")
    }

    func testNoChangeMeansNoNewMatches() {
        XCTAssertEqual(ShelfAvoidCheck.newMatches(in: items, previous: ["soy"], current: ["Soy"]), [])
    }

    func testRemovingAnEntryIsNotANewMatch() {
        XCTAssertEqual(ShelfAvoidCheck.newMatches(in: items, previous: ["soy", "milk"], current: ["soy"]), [])
    }

    func testBaselineRoundTrip() {
        let list = ["peanuts", "low sugar", "tree nuts"]
        XCTAssertEqual(ShelfAvoidCheck.decodeBaseline(ShelfAvoidCheck.encodeBaseline(list)), list)
        XCTAssertEqual(ShelfAvoidCheck.decodeBaseline(""), [])
    }

    /// The re-check reads what's stored on each saved item, with no explainer call.
    @MainActor
    func testSavedItemsAreRecheckedAfterAvoidListChanges() throws {
        let container = try ShelfStore.makeContainer(inMemory: true)
        let store = ShelfStore(context: container.mainContext)
        let analysis = LabelAnalysis(
            headline: "Sesame crackers", summary: "S.", verdict: .okay, allergens: ["Sesame", "Wheat"],
            ingredients: [Ingredient(position: 0, name: "Wheat flour"), Ingredient(position: 1, name: "Sesame seeds")],
            productName: "Seedy Crackers"
        )
        let saved = try store.autoSave(labelText: "Wheat flour, sesame seeds", analysis: analysis)

        let avoiding = ScanViewModel.parseAvoiding("peanuts, sesame")
        let fresh = ShelfAvoidCheck.newMatches(in: try store.all().map(\.allergenEntry), previous: ["peanuts"], current: avoiding)
        XCTAssertEqual(fresh, [ShelfAvoidMatch(id: saved.id, name: "Seedy Crackers", allergens: ["Sesame"])])
    }
}
