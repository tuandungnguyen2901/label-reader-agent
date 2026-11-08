import XCTest
@testable import LabelReader

final class ShelfFilterTests: XCTestCase {
    private func analysis(verdict: Verdict, _ cards: [(String, IngredientFlag, String?)]) -> LabelAnalysis {
        LabelAnalysis(
            headline: "Test",
            summary: "",
            verdict: verdict,
            allergens: [],
            ingredients: cards.enumerated().map { index, card in
                Ingredient(position: index, name: card.0, flag: card.1, flagNote: card.2)
            }
        )
    }

    func testSummaryCountsFlaggedIngredientsAndKeepsVerdict() {
        let summary = ShelfRowSummary(analysis: analysis(verdict: .caution, [
            ("Water", .ok, nil),
            ("Red 40", .watch, "Some people avoid dyes."),
            ("Citric acid", .note, nil),
            ("Whey", .watch, "You said you're avoiding this."),
        ]))
        XCTAssertEqual(summary.verdict, .caution)
        XCTAssertEqual(summary.flaggedCount, 3)
        XCTAssertEqual(summary.flaggedText, "3 flagged ingredients")
        XCTAssertEqual(summary.watchNames, ["Red 40", "Whey"])
        XCTAssertEqual(summary.personalWatchNames, ["Whey"])
    }

    func testFlaggedTextSingularAndNone() {
        XCTAssertEqual(ShelfRowSummary(verdict: .good, flaggedCount: 0).flaggedText, "No flagged ingredients")
        XCTAssertEqual(ShelfRowSummary(verdict: .okay, flaggedCount: 1).flaggedText, "1 flagged ingredient")
    }

    func testUnreadableResultHasNoVerdict() {
        let summary = ShelfRowSummary(analysis: nil)
        XCTAssertNil(summary.verdict)
        XCTAssertEqual(summary.flaggedCount, 0)
    }

    func testPinnedAndCautionFilters() {
        let caution = ShelfRowSummary(verdict: .caution, flaggedCount: 1)
        let good = ShelfRowSummary(verdict: .good, flaggedCount: 0)
        XCTAssertTrue(ShelfFilter.all.includes(pinned: false, allergens: [], summary: good, avoiding: []))
        XCTAssertTrue(ShelfFilter.pinned.includes(pinned: true, allergens: [], summary: good, avoiding: []))
        XCTAssertFalse(ShelfFilter.pinned.includes(pinned: false, allergens: [], summary: good, avoiding: []))
        XCTAssertTrue(ShelfFilter.caution.includes(pinned: false, allergens: [], summary: caution, avoiding: []))
        XCTAssertFalse(ShelfFilter.caution.includes(pinned: false, allergens: [], summary: good, avoiding: []))
    }

    func testAvoidFilterMatchesAllergensWatchCardsAndPersonalNotes() {
        let plain = ShelfRowSummary(verdict: .good, flaggedCount: 0)
        // Allergen on the avoid list.
        XCTAssertTrue(ShelfFilter.avoiding.includes(pinned: false, allergens: ["Peanuts"], summary: plain, avoiding: ["peanut"]))
        // A watch card named like something on the list.
        let sugar = ShelfRowSummary(verdict: .caution, flaggedCount: 1, watchNames: ["Cane sugar"])
        XCTAssertTrue(ShelfFilter.avoiding.includes(pinned: false, allergens: [], summary: sugar, avoiding: ["sugar"]))
        // A watch card whose note says the user avoids it ("Whey" for "vegan").
        let whey = ShelfRowSummary(verdict: .caution, flaggedCount: 1, watchNames: ["Whey"], personalWatchNames: ["Whey"])
        XCTAssertTrue(ShelfFilter.avoiding.includes(pinned: false, allergens: [], summary: whey, avoiding: ["vegan"]))
        // A general watch card that has nothing to do with the list.
        let dye = ShelfRowSummary(verdict: .caution, flaggedCount: 1, watchNames: ["Red 40"])
        XCTAssertFalse(ShelfFilter.avoiding.includes(pinned: false, allergens: ["Milk"], summary: dye, avoiding: ["peanuts"]))
        // Nothing matches an empty list.
        XCTAssertFalse(ShelfFilter.avoiding.includes(pinned: false, allergens: ["Peanuts"], summary: whey, avoiding: []))
    }

    func testPersonalNoteDetection() {
        XCTAssertTrue(ShelfRowSummary.isPersonal("You said you're avoiding this."))
        XCTAssertFalse(ShelfRowSummary.isPersonal("A common allergen."))
        XCTAssertFalse(ShelfRowSummary.isPersonal(nil))
    }
}

final class TodayGlanceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_699_963_200)
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    func testTodayTotalsAgainstReferences() throws {
        let facts = NutritionFacts(calories: 150, addedSugarG: 6, sodiumMg: 200)
        let entries = [
            ServingEntry(date: now, servings: 2, nutrition: facts, additiveIDs: []),
            // Yesterday: not counted today.
            ServingEntry(date: now.addingTimeInterval(-86_400), servings: 5, nutrition: facts, additiveIDs: []),
        ]
        let glance = TodayGlance.make(entries, now: now, limits: .bundled, calendar: calendar)
        XCTAssertFalse(glance.isEmpty)
        XCTAssertEqual(glance.tiles.map(\.id), ["calories", "addedSugar", "sodium"])
        let calories = try XCTUnwrap(glance.tiles.first { $0.id == "calories" })
        XCTAssertEqual(calories.amount, 300)
        XCTAssertEqual(calories.reference, 2000)
        XCTAssertEqual(calories.valueText, "300")
        let sodium = try XCTUnwrap(glance.tiles.first { $0.id == "sodium" })
        XCTAssertEqual(sodium.amount, 400)
        XCTAssertEqual(sodium.valueText, "400 mg")
        XCTAssertEqual(sodium.spokenValue, "400 of 2,300 milligrams")
    }

    func testMissingNumbersAreNotGuessed() throws {
        let entries = [ServingEntry(date: now, servings: 1, nutrition: NutritionFacts(sodiumMg: 100), additiveIDs: [])]
        let glance = TodayGlance.make(entries, now: now, limits: .bundled, calendar: calendar)
        let calories = try XCTUnwrap(glance.tiles.first { $0.id == "calories" })
        XCTAssertNil(calories.amount)
        XCTAssertEqual(calories.valueText, "Not on labels")
        XCTAssertNil(calories.fraction)
    }

    func testNothingLoggedTodayShowsZero() throws {
        let glance = TodayGlance.make([], now: now, limits: .bundled, calendar: calendar)
        XCTAssertTrue(glance.isEmpty)
        XCTAssertEqual(glance.tiles.first?.amount, 0)
    }
}
