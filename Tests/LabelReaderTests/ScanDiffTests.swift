import XCTest
@testable import LabelReader

final class ScanDiffTests: XCTestCase {
    private func analysis(
        _ ingredients: [(String, IngredientFlag)],
        allergens: [String] = [],
        verdict: Verdict = .okay
    ) -> LabelAnalysis {
        LabelAnalysis(
            headline: "H",
            summary: "S.",
            verdict: verdict,
            allergens: allergens,
            ingredients: ingredients.enumerated().map { Ingredient(position: $0.offset, name: $0.element.0, flag: $0.element.1) }
        )
    }

    func testSameResultHasNoChanges() {
        let a = analysis([("Oats", .ok), ("Sugar", .note)], allergens: ["Milk"])
        let diff = ScanDiff(old: a, new: a)
        XCTAssertTrue(diff.isEmpty)
        XCTAssertEqual(diff.changes, [])
    }

    func testAddedIngredientReadsNewName() {
        let old = analysis([("Wheat flour", .ok), ("Sugar", .note)])
        let new = analysis([("Wheat flour", .ok), ("Sugar", .note), ("sesame flour", .ok)])
        let diff = ScanDiff(old: old, new: new)
        XCTAssertEqual(diff.changes, [.ingredientAdded("sesame flour")])
        XCTAssertEqual(diff.changes.first?.text, "New: sesame flour")
    }

    func testRemovedIngredient() {
        let old = analysis([("Oats", .ok), ("Palm oil", .note)])
        let new = analysis([("Oats", .ok)])
        XCTAssertEqual(ScanDiff(old: old, new: new).changes, [.ingredientRemoved("Palm oil")])
        XCTAssertEqual(ScanDiff.Change.ingredientRemoved("Palm oil").text, "Gone: Palm oil")
    }

    func testAllergenAndFlagChangesComeFirst() {
        let old = analysis([("Oats", .ok), ("Sugar", .note), ("Palm oil", .note)], allergens: ["Milk"], verdict: .okay)
        let new = analysis(
            [("Oats", .ok), ("Sugar", .watch), ("Sesame flour", .ok)],
            allergens: ["Sesame"],
            verdict: .caution
        )
        let diff = ScanDiff(old: old, new: new)
        XCTAssertEqual(diff.changes, [
            .allergenAdded("Sesame"),
            .allergenRemoved("Milk"),
            .flagChanged(ingredient: "Sugar", from: .note, to: .watch),
            .verdictChanged(from: .okay, to: .caution),
            .ingredientAdded("Sesame flour"),
            .ingredientRemoved("Palm oil"),
        ])
        XCTAssertEqual(diff.changes.prefix(3).map(\.isImportant), [true, true, true])
        XCTAssertEqual(diff.changes.dropFirst(3).map(\.isImportant), [false, false, false])
        XCTAssertEqual(diff.changes.map(\.text), [
            "New allergen: Sesame",
            "Allergen gone: Milk",
            "Sugar: now Watch (was Note)",
            "Verdict: now Caution (was Okay)",
            "New: Sesame flour",
            "Gone: Palm oil",
        ])
    }

    func testCaseAccentsAndPunctuationAreTheSameName() {
        let old = analysis([("Sesame Flour.", .ok), ("Crème fraîche", .ok)], allergens: ["MILK"])
        let new = analysis([("sesame flour", .ok), ("creme fraiche", .ok)], allergens: ["milk"])
        XCTAssertTrue(ScanDiff(old: old, new: new).isEmpty)
    }

    func testDuplicateNamesAreCounted() {
        let old = analysis([("Salt", .ok), ("Oats", .ok)])
        let new = analysis([("Salt", .ok), ("Oats", .ok), ("Salt", .ok)])
        XCTAssertEqual(ScanDiff(old: old, new: new).changes, [.ingredientAdded("Salt")])
        XCTAssertEqual(ScanDiff(old: new, new: old).changes, [.ingredientRemoved("Salt")])
    }

    func testDuplicateAllergensListedOnce() {
        let old = analysis([("Oats", .ok)])
        let new = analysis([("Oats", .ok)], allergens: ["Soy", "soy"])
        XCTAssertEqual(ScanDiff(old: old, new: new).changes, [.allergenAdded("Soy")])
    }

    func testOrderOnlyChange() {
        let old = analysis([("Oats", .ok), ("Sugar", .note)])
        let new = analysis([("Sugar", .note), ("Oats", .ok)])
        XCTAssertEqual(ScanDiff(old: old, new: new).changes, [.reordered])
    }

    func testFlagChangeUsesLabelOrderAndPositions() {
        // Positions, not array order, decide label order.
        var old = analysis([("Oats", .ok), ("Sugar", .ok)])
        old.ingredients.reverse()
        let new = analysis([("Oats", .watch), ("Sugar", .note)])
        XCTAssertEqual(ScanDiff(old: old, new: new).changes, [
            .flagChanged(ingredient: "Oats", from: .ok, to: .watch),
            .flagChanged(ingredient: "Sugar", from: .ok, to: .note),
        ])
    }

    func testDeterministic() {
        let old = analysis([("A", .ok), ("B", .note), ("C", .ok)], allergens: ["Egg", "Milk"])
        let new = analysis([("D", .ok), ("B", .watch), ("E", .ok)], allergens: ["Soy", "Wheat"])
        let first = ScanDiff(old: old, new: new)
        for _ in 0..<20 { XCTAssertEqual(ScanDiff(old: old, new: new), first) }
    }

    func testKey() {
        XCTAssertEqual(ScanDiff.key("  Sesame   Flour (organic). "), "sesame flour organic")
        XCTAssertEqual(ScanDiff.key("Jalapeño"), "jalapeno")
        XCTAssertEqual(ScanDiff.key("Vitamin B12"), "vitamin b12")
    }
}
