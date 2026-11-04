import XCTest
@testable import LabelReader

final class ResultFilterTests: XCTestCase {
    private let ingredients = [
        Ingredient(position: 2, name: "Red 40", flag: .watch, flagNote: "Synthetic dye."),
        Ingredient(position: 0, name: "Water", flag: .ok),
        Ingredient(position: 1, name: "Sugar", flag: .note, flagNote: "Added sugar."),
        Ingredient(position: 3, name: "Salt", flag: .ok),
    ]

    func testAllKeepsLabelOrder() {
        XCTAssertEqual(ResultFilter.all.apply(to: ingredients).map(\.name), ["Water", "Sugar", "Red 40", "Salt"])
    }

    func testWorthKnowingShowsOnlyFlaggedInLabelOrder() {
        XCTAssertEqual(ResultFilter.worthKnowing.apply(to: ingredients).map(\.name), ["Sugar", "Red 40"])
    }

    func testLabelsIncludeCounts() {
        XCTAssertEqual(ResultFilter.all.label(for: ingredients), "All (4)")
        XCTAssertEqual(ResultFilter.worthKnowing.label(for: ingredients), "Worth knowing (2)")
    }

    func testWorthKnowingEmptyWhenNothingFlagged() {
        let plain = [Ingredient(position: 0, name: "Water")]
        XCTAssertTrue(ResultFilter.worthKnowing.apply(to: plain).isEmpty)
        XCTAssertEqual(ResultFilter.worthKnowing.label(for: plain), "Worth knowing (0)")
    }

    func testVerdictAndFlagHaveWordsAndIcons() {
        for verdict in Verdict.allCases {
            XCTAssertFalse(verdict.title.isEmpty)
            XCTAssertNotNil(UIImage(systemName: verdict.symbolName), verdict.symbolName)
        }
        for flag in IngredientFlag.allCases {
            XCTAssertFalse(flag.title.isEmpty)
            XCTAssertNotNil(UIImage(systemName: flag.symbolName), flag.symbolName)
        }
    }
}

final class AvoidMatcherTests: XCTestCase {
    func testPluralAndCaseInsensitive() {
        XCTAssertTrue(AvoidMatcher.matches("Peanut", avoiding: ["peanuts"]))
        XCTAssertTrue(AvoidMatcher.matches("PEANUTS", avoiding: ["peanut allergy"]))
    }

    func testMultiWordAllergenMatchesSingleWordEntry() {
        XCTAssertTrue(AvoidMatcher.matches("Tree nuts", avoiding: ["nuts"]))
        XCTAssertTrue(AvoidMatcher.matches("Soy", avoiding: ["soy free"]))
    }

    func testNoFalseMatches() {
        XCTAssertFalse(AvoidMatcher.matches("Milk", avoiding: ["peanuts", "low sugar"]))
        XCTAssertFalse(AvoidMatcher.matches("Tree nuts", avoiding: ["peanuts"]))
        XCTAssertFalse(AvoidMatcher.matches("Wheat", avoiding: []))
        XCTAssertFalse(AvoidMatcher.matches("Wheat", avoiding: ["", "allergy"]))
    }

    func testMatchedAllergensKeepsOrder() {
        XCTAssertEqual(
            AvoidMatcher.matchedAllergens(["Milk", "Eggs", "Peanuts"], avoiding: ["peanut", "egg"]),
            ["Eggs", "Peanuts"]
        )
    }

    func testSingularRules() {
        XCTAssertEqual(AvoidMatcher.words("berries"), ["berry"])
        XCTAssertEqual(AvoidMatcher.words("Shellfish"), ["shellfish"])
        XCTAssertEqual(AvoidMatcher.words("glass"), ["glass"])
    }
}
