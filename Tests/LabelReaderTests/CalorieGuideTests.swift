import XCTest
@testable import LabelReader

final class CalorieGuideTests: XCTestCase {
    func testBandsFollowFDAGuide() {
        XCTAssertEqual(CalorieGuide.level(perServing: 0), .light)
        XCTAssertEqual(CalorieGuide.level(perServing: 40), .light)
        XCTAssertEqual(CalorieGuide.level(perServing: 41), .moderate)
        XCTAssertEqual(CalorieGuide.level(perServing: 100), .moderate)
        XCTAssertEqual(CalorieGuide.level(perServing: 190), .filling)
        XCTAssertEqual(CalorieGuide.level(perServing: 399), .filling)
        XCTAssertEqual(CalorieGuide.level(perServing: 400), .hearty)
    }

    func testNoCaloriesNoNudge() {
        XCTAssertNil(CalorieGuide.nudge(for: nil))
        XCTAssertNil(CalorieGuide.nudge(for: NutritionFacts(sodiumMg: 100)))
    }

    func testFillingNudgeMentionsShareOfDayAndPack() throws {
        let nudge = try XCTUnwrap(CalorieGuide.nudge(for: NutritionFacts(servingsPerPack: 3, calories: 190)))
        XCTAssertEqual(nudge.title, "Enjoy a serving")
        XCTAssertTrue(nudge.message.contains("190 calories a serving"), nudge.message)
        XCTAssertTrue(nudge.message.contains("10%"), nudge.message)
        XCTAssertEqual(nudge.packLine, "The whole pack: 3 servings, 570 calories.")
    }

    func testToneIsEncouraging() throws {
        for kcal in [10.0, 80, 250, 600] {
            let nudge = try XCTUnwrap(CalorieGuide.nudge(for: NutritionFacts(calories: kcal)))
            let text = (nudge.title + " " + nudge.message).lowercased()
            for word in ["bad", "unhealthy", "avoid", "don't eat", "warning"] {
                XCTAssertFalse(text.contains(word), "\(kcal): \(text)")
            }
        }
        XCTAssertNil(try XCTUnwrap(CalorieGuide.nudge(for: NutritionFacts(servingsPerPack: 1, calories: 80))).packLine)
    }

    func testDecodesCaloriesFromNumberOrString() throws {
        let decode = { (json: String) in try JSONDecoder().decode(NutritionFacts.self, from: Data(json.utf8)) }
        XCTAssertEqual(try decode(#"{"calories":190}"#).calories, 190)
        XCTAssertEqual(try decode(#"{"calories":"1,200 kcal"}"#).calories, 1200)
        XCTAssertEqual(try decode(#"{"calories":"140 Cal"}"#).calories, 140)
        XCTAssertNil(try decode(#"{"calories":"<5"}"#).calories)
        XCTAssertNil(try decode(#"{"calories":-3}"#).calories)
        let round = try JSONDecoder().decode(NutritionFacts.self, from: JSONEncoder().encode(NutritionFacts(calories: 90)))
        XCTAssertEqual(round.calories, 90)
        XCTAssertFalse(NutritionFacts(calories: 0).isEmpty, "a printed 0 counts")
    }

    func testCalorieTotalsCountOnlyPrintedNumbers() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = [
            ServingEntry(date: now, servings: 2, nutrition: NutritionFacts(calories: 150), additiveIDs: []),
            ServingEntry(date: now, servings: 1, nutrition: NutritionFacts(sodiumMg: 10), additiveIDs: []),
            ServingEntry(date: now.addingTimeInterval(-3 * 86_400), servings: 1, nutrition: NutritionFacts(calories: 500), additiveIDs: []),
        ]
        let today = PurchaseTotals.calorieTotal(entries, period: .today, now: now, calendar: .current)
        XCTAssertEqual(today.amount, 300)
        XCTAssertEqual(today.servingsCounted, 2)
        XCTAssertEqual(today.servingsUnknown, 1)
        XCTAssertEqual(today.reference, 2000)
        let week = PurchaseTotals.calorieTotal(entries, period: .week, now: now, calendar: .current)
        XCTAssertEqual(week.amount, 800)
        XCTAssertEqual(week.reference, 14_000)
    }

    func testMockReadsPrintedCalories() {
        let facts = MockNutrition.extract(from: "Nutrition Facts Serving size 1 bar (42g) Calories 190 Sodium 160mg")
        XCTAssertEqual(facts?.calories, 190)
    }
}
