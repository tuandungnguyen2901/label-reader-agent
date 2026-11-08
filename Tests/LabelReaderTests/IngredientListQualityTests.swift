import XCTest
@testable import LabelReader

final class IngredientListQualityTests: XCTestCase {

    // MARK: - Score

    func testCleanListScoresHigh() {
        XCTAssertEqual(IngredientListQuality.score(
            "Ingredients: corn, vegetable oil (corn, canola), and less than 2% of salt, Red 40, vitamin B12, "
            + "vitamin A palmitate (1,000 IU)."), 1)
    }

    func testNutritionAndGarbageScoreLow() {
        let messy = "Ingredients: CREAM, 590 Per serving Per Container ALMONDS, SAFE ONE 0. B TARTAR, % DV*, Calories, X Y"
        XCTAssertLessThan(IngredientListQuality.score(messy), 0.5)
    }

    func testMarketingScoresLow() {
        let text = "QUAKER, ESTR 1877- Start your morning with a nourishing bowl of Quaker Protein Granola with the "
            + "delicious taste of chocolate & almonds, a satisfying crunch and whole grain oats. Enjoy with milk"
        XCTAssertLessThan(IngredientListQuality.score(text), ScanTextMerger.continuationScore)
    }

    func testEmptyListScoresZero() {
        XCTAssertEqual(IngredientListQuality.score(""), 0)
        XCTAssertEqual(IngredientListQuality.score("Ingredients:"), 0)
    }

    func testRankPrefersTheFullListOverAShortCleanFragment() {
        let full = "Ingredients: cream, skim milk, sugar, corn syrup, almonds, cocoa, egg yolks, salt, pectin, natural flavor"
        let fragment = "Ingredients: cream, skim milk, sugar"
        let longest = IngredientListQuality.items(of: full).count
        XCTAssertGreaterThan(IngredientListQuality.rank(full, longestItemCount: longest),
                             IngredientListQuality.rank(fragment, longestItemCount: longest))
    }

    // MARK: - Similarity

    func testTwoReadsOfOneListAreTheSame() {
        XCTAssertTrue(IngredientListQuality.isSameList(
            "Ingredients: CORN, VEGETABLE OIL, SALT, TOMATO POWDER, MONOSODIUM CHITAMATE, NATURAL AND ARTIFIOIAL FLAVORS",
            "INGREDIENTS: CORN, VEGETABLE OIL, CALT, TOMATO POWDER, MONOSODIUM GLUTAMATE, NATURAL AND ARTIFICIAL FLAVORS"))
    }

    func testDifferentListsAreNotTheSame() {
        XCTAssertFalse(IngredientListQuality.isSameList("Ingredients: flour, butter, sugar, salt",
                                                        "Ingredients: apples, cinnamon, lemon juice, sugar"))
        XCTAssertFalse(IngredientListQuality.isSameList("", "Ingredients: oats"))
    }

    func testStatementsMatchOnlyWithinTheirKind() {
        XCTAssertTrue(IngredientListQuality.isSameStatement("CONTAINS: MILX, ALMOND AND ET",
                                                            "CONTAINS: MILK, ALMOND AND EGG INGREDIENTS."))
        XCTAssertFalse(IngredientListQuality.isSameStatement("Contains: milk.", "May contain milk."))
        XCTAssertFalse(IngredientListQuality.isSameStatement("Contains: milk.", "Contains: soy."))
    }
}

final class NutritionPanelReaderTests: XCTestCase {

    func testReadsRowsInLabelOrder() {
        let rows = NutritionPanelReader.rows(in: """
            Nutrition Facts
            8 servings per container
            Serving size 2/3 cup (55g)
            Calories 230
            Total Fat 8g 10%
            Sodium 160mg 7%
            Includes 10g Added Sugars 20%
            Protein 3g
            """)
        XCTAssertEqual(rows.map(\.line), [
            "Serving size 2/3 cup (55g)", "Servings per container 8", "Calories 230", "Total Fat 8g", "Sodium 160mg",
            "Added Sugars 10g", "Protein 3g",
        ])
    }

    func testReadsRowsMixedIntoOtherText() {
        let rows = NutritionPanelReader.rows(in: "Amount/serving 9% Total Carbohydrat: Trans Fat 0g Total Sugars <1g "
            + "Cholesterol 30mg WATER, CREAM Sodium 390mg % Protein 1g")
        XCTAssertEqual(rows.map(\.line), ["Trans Fat 0g", "Cholesterol 30mg", "Sodium 390mg", "Total Sugars <1g", "Protein 1g"])
    }

    func testNeedsTwoRowsOrTheHeader() {
        XCTAssertEqual(NutritionPanelReader.rows(in: "Ingredients: oats. 12G PROTEIN PER SERVING Sodium 5mg"), [])
        XCTAssertEqual(NutritionPanelReader.rows(in: "Nutrition Facts Sodium 5mg").map(\.line), ["Sodium 5mg"])
        XCTAssertEqual(NutritionPanelReader.rows(in: "2,000 calories a day is used for general nutrition advice"), [])
        XCTAssertEqual(NutritionPanelReader.rows(in: "Ingredients: sodium phosphate, calcium carbonate, iron, salt"), [])
    }

    func testUnionKeepsTheFirstPhotosRowAndLabelOrder() {
        let union = NutritionPanelReader.union([
            [NutritionRow(label: "Sodium", value: "390mg"), NutritionRow(label: "Protein", value: "1g")],
            [NutritionRow(label: "Calories", value: "50"), NutritionRow(label: "Sodium", value: "39mg")],
        ])
        XCTAssertEqual(union.map(\.line), ["Calories 50", "Sodium 390mg", "Protein 1g"])
    }

    func testBlockIsLabelledAndReadableBySampleExplainer() throws {
        let block = NutritionPanelReader.block([NutritionRow(label: "Calories", value: "190"),
                                                NutritionRow(label: "Sodium", value: "160mg")])
        XCTAssertEqual(block, "Nutrition Facts\nCalories 190\nSodium 160mg")
        let facts = try XCTUnwrap(MockNutrition.extract(from: "Ingredients: oats.\n\n" + block))
        XCTAssertEqual(facts.calories, 190)
        XCTAssertEqual(facts.sodiumMg, 160)
        XCTAssertEqual(NutritionPanelReader.block([]), "")
    }
}
