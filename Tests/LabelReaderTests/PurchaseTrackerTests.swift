import SwiftData
import XCTest
@testable import LabelReader

@MainActor
final class PurchaseTrackerTests: XCTestCase {
    private var container: ModelContainer!
    private var tracker: PurchaseTracker!
    private var calendar: Calendar!
    /// Noon on a fixed day, UTC.
    private let now = Date(timeIntervalSince1970: 1_699_963_200)

    override func setUp() async throws {
        container = try ShelfStore.makeContainer(inMemory: true)
        tracker = PurchaseTracker(context: container.mainContext)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        calendar = cal
    }

    override func tearDown() async throws {
        tracker = nil
        container = nil
    }

    private var limits: ReferenceLimits { .bundled }

    private func analysis(
        _ headline: String = "Diet soda",
        ingredients: [String] = ["Water", "Aspartame"],
        nutrition: NutritionFacts? = nil
    ) -> LabelAnalysis {
        LabelAnalysis(
            headline: headline,
            summary: "",
            verdict: .okay,
            allergens: [],
            ingredients: ingredients.enumerated().map { Ingredient(position: $0.offset, name: $0.element) },
            nutrition: nutrition
        )
    }

    private func days(_ n: Int) -> Date { now.addingTimeInterval(Double(n) * 86_400) }

    private func total(_ nutrient: Nutrient, _ period: TotalsPeriod) throws -> NutrientTotal {
        let totals = PurchaseTotals.nutrientTotals(try tracker.entries(), period: period, now: now,
                                                   calendar: calendar, limits: limits)
        return try XCTUnwrap(totals.first { $0.nutrient == nutrient })
    }

    // MARK: Buying

    func testBuyStoresLabelNumbersAndAdditives() throws {
        let facts = NutritionFacts(servingsPerPack: 2, sodiumMg: 40)
        let item = try tracker.buy(name: "  Fizz  ", analysis: analysis(nutrition: facts), date: now)
        XCTAssertEqual(item.name, "Fizz")
        XCTAssertEqual(item.packages, 1)
        XCTAssertEqual(item.nutrition, facts)
        XCTAssertEqual(item.additiveIDs, ["aspartame"])
        XCTAssertEqual(try tracker.items().count, 1)
    }

    func testBuyingAgainAddsAPackageAndUndoTakesItBack() throws {
        let shelfID = UUID()
        let item = try tracker.buy(name: "Fizz", analysis: analysis(), shelfItemID: shelfID)
        let again = try tracker.buy(name: "Renamed on Shelf", analysis: analysis(), shelfItemID: shelfID)
        XCTAssertEqual(again.id, item.id)
        XCTAssertEqual(item.packages, 2)
        _ = try tracker.buy(name: "fizz", analysis: analysis())
        XCTAssertEqual(item.packages, 3, "Same name, case-insensitive")

        try tracker.undoBuy(item)
        XCTAssertEqual(item.packages, 2)
        try tracker.setPackages(item, 1)
        try tracker.undoBuy(item)
        XCTAssertEqual(try tracker.items().count, 0, "Undoing the only package removes it")
    }

    func testStatedAdditiveNamesMapToReferenceIDs() throws {
        let facts = NutritionFacts(statedAdditives: [StatedAdditiveAmount(additiveID: "e951", mgPerServing: 100)])
        let item = try tracker.buy(name: "Fizz", analysis: analysis(nutrition: facts))
        XCTAssertEqual(item.nutrition?.statedMg(forAdditive: "aspartame"), 100)
    }

    func testPackagesNeverBelowOneAndServingsLeft() throws {
        let item = try tracker.buy(name: "Bars", analysis: analysis(nutrition: NutritionFacts(servingsPerPack: 6)))
        try tracker.setPackages(item, 0)
        XCTAssertEqual(item.packages, 1)
        try tracker.setPackages(item, 2)
        try tracker.logServings(item, servings: 1.5, date: now)
        XCTAssertEqual(item.totalServings, 12)
        XCTAssertEqual(item.servingsLeft, 10.5)

        let unknown = try tracker.buy(name: "Loose", analysis: analysis(nutrition: nil))
        XCTAssertNil(unknown.servingsLeft, "Servings per pack unknown")
    }

    // MARK: Totals

    func testDailyTotalsUseServingsTimesLabelAmount() throws {
        let item = try tracker.buy(name: "Soup", analysis: analysis(nutrition: NutritionFacts(sodiumMg: 600, caffeineMg: nil)))
        try tracker.logServings(item, servings: 2, date: now)
        try tracker.logServings(item, servings: 0.5, date: now.addingTimeInterval(-3600))

        let sodium = try total(.sodium, .today)
        XCTAssertEqual(sodium.amount, 1500)
        XCTAssertEqual(sodium.servingsCounted, 2.5)
        XCTAssertEqual(sodium.reference, 2300)
        XCTAssertEqual(try XCTUnwrap(sodium.fraction), 1500.0 / 2300.0, accuracy: 1e-9)
        XCTAssertFalse(sodium.isOverReference)
        XCTAssertEqual(sodium.referenceInfo?.source, "FDA")
    }

    func testUnknownAmountsAreNotCountedAsZero() throws {
        let known = try tracker.buy(name: "Soup", analysis: analysis(nutrition: NutritionFacts(sodiumMg: 100)))
        let unknown = try tracker.buy(name: "Bread", analysis: analysis(nutrition: nil))
        try tracker.logServings(known, servings: 1, date: now)
        try tracker.logServings(unknown, servings: 3, date: now)

        let sodium = try total(.sodium, .today)
        XCTAssertEqual(sodium.amount, 100)
        XCTAssertEqual(sodium.servingsCounted, 1)
        XCTAssertEqual(sodium.servingsUnknown, 3)

        let sugar = try total(.addedSugar, .today)
        XCTAssertFalse(sugar.hasData, "No label printed added sugar")
        XCTAssertEqual(sugar.servingsUnknown, 4)
    }

    func testWeekTotalsCoverSevenCalendarDaysAndScaleTheReference() throws {
        let item = try tracker.buy(name: "Cola", analysis: analysis(nutrition: NutritionFacts(addedSugarG: 39)))
        try tracker.logServings(item, servings: 1, date: now)
        try tracker.logServings(item, servings: 1, date: days(-6))
        try tracker.logServings(item, servings: 1, date: days(-7))  // outside the week
        try tracker.logServings(item, servings: 1, date: days(1))   // tomorrow: not counted

        let today = try total(.addedSugar, .today)
        XCTAssertEqual(today.amount, 39)
        XCTAssertEqual(today.reference, 50)
        let week = try total(.addedSugar, .week)
        XCTAssertEqual(week.amount, 78)
        XCTAssertEqual(week.reference, 350)
    }

    func testOverTheReferenceIsAFact() throws {
        let item = try tracker.buy(name: "Coffee", analysis: analysis(nutrition: NutritionFacts(caffeineMg: 150)))
        try tracker.logServings(item, servings: 3, date: now)
        let caffeine = try total(.caffeine, .today)
        XCTAssertEqual(caffeine.amount, 450)
        XCTAssertEqual(caffeine.reference, 400)
        XCTAssertTrue(caffeine.isOverReference)
    }

    func testChangingServingsUpdatesTotalsAndZeroRemoves() throws {
        let item = try tracker.buy(name: "Soup", analysis: analysis(nutrition: NutritionFacts(sodiumMg: 200)))
        let log = try XCTUnwrap(try tracker.logServings(item, servings: 1, date: now))
        XCTAssertEqual(try total(.sodium, .today).amount, 200)
        try tracker.setServings(log, 3)
        XCTAssertEqual(try total(.sodium, .today).amount, 600)
        try tracker.setServings(log, 0)
        XCTAssertEqual(try tracker.entries().count, 0)
        XCTAssertNil(try tracker.logServings(item, servings: 0), "Logging 0 servings does nothing")
    }

    func testEditingLabelNumbersUpdatesTotals() throws {
        let item = try tracker.buy(name: "Soup", analysis: analysis(nutrition: nil))
        try tracker.logServings(item, servings: 2, date: now)
        XCTAssertFalse(try total(.sodium, .today).hasData)
        try tracker.updateNutrition(item, NutritionFacts(sodiumMg: 250))
        XCTAssertEqual(try total(.sodium, .today).amount, 500)
        try tracker.updateNutrition(item, NutritionFacts())
        XCTAssertNil(item.nutritionJSON, "Clearing every field = unknown again")
    }

    func testRemoveDeletesLogsAndRestoreBringsThemBack() throws {
        let item = try tracker.buy(name: "Soup", analysis: analysis(nutrition: NutritionFacts(sodiumMg: 200)))
        try tracker.setPackages(item, 3)
        try tracker.logServings(item, servings: 2, date: now)
        let snapshot = PurchasedSnapshot(item)
        try tracker.remove(item)
        XCTAssertEqual(try tracker.items().count, 0)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<ServingLog>()), 0, "Logs go with the item")

        let back = try tracker.restore(snapshot)
        XCTAssertEqual(back.packages, 3)
        XCTAssertEqual(back.logs.count, 1)
        XCTAssertEqual(try total(.sodium, .today).amount, 400)
    }

    // MARK: Additives

    func testAdditiveServingCountsWithoutAmountsGiveNoMg() throws {
        let soda = try tracker.buy(name: "Diet soda", analysis: analysis(ingredients: ["Water", "Aspartame", "Red 40"]))
        try tracker.logServings(soda, servings: 2, date: now)
        try tracker.logServings(soda, servings: 1, date: days(-3))

        let counts = PurchaseTotals.additiveCounts(try tracker.entries(), now: now, calendar: calendar,
                                                   limits: limits, bodyWeightKg: 70)
        XCTAssertEqual(counts.map(\.limit.id), ["aspartame", "allura-red"])
        let aspartame = try XCTUnwrap(counts.first)
        XCTAssertEqual(aspartame.servingsThisWeek, 3)
        XCTAssertEqual(aspartame.servingsToday, 2)
        XCTAssertNil(aspartame.statedMgToday, "Label didn't say, so no mg")
        XCTAssertNil(aspartame.adiMgForBodyWeight)
        XCTAssertFalse(aspartame.canCompare)
    }

    func testADIComparisonOnlyWithStatedAmountAndBodyWeight() throws {
        let facts = NutritionFacts(statedAdditives: [StatedAdditiveAmount(additiveID: "aspartame", mgPerServing: 180)])
        let soda = try tracker.buy(name: "Diet soda", analysis: analysis(nutrition: facts))
        try tracker.logServings(soda, servings: 2, date: now)

        let withWeight = PurchaseTotals.additiveCounts(try tracker.entries(), now: now, calendar: calendar,
                                                       limits: limits, bodyWeightKg: BodyWeightUnit.lb.kilograms(154))
        let a = try XCTUnwrap(withWeight.first)
        XCTAssertEqual(a.statedMgToday, 360)
        XCTAssertEqual(try XCTUnwrap(a.adiMgForBodyWeight), 40 * 69.853, accuracy: 0.1)
        XCTAssertTrue(a.canCompare)

        let noWeight = PurchaseTotals.additiveCounts(try tracker.entries(), now: now, calendar: calendar,
                                                     limits: limits, bodyWeightKg: nil)
        XCTAssertEqual(noWeight.first?.statedMgToday, 360)
        XCTAssertNil(noWeight.first?.adiMgForBodyWeight)
    }

    func testNitriteIsNeverComparedInMg() throws {
        let facts = NutritionFacts(statedAdditives: [StatedAdditiveAmount(additiveID: "nitrite", mgPerServing: 5)])
        let ham = try tracker.buy(name: "Ham", analysis: analysis(ingredients: ["Pork", "Sodium nitrite"], nutrition: facts))
        try tracker.logServings(ham, servings: 1, date: now)
        let counts = PurchaseTotals.additiveCounts(try tracker.entries(), now: now, calendar: calendar,
                                                   limits: limits, bodyWeightKg: 70)
        let nitrite = try XCTUnwrap(counts.first { $0.limit.id == "nitrite" })
        XCTAssertEqual(nitrite.servingsThisWeek, 1)
        XCTAssertNil(nitrite.statedMgToday, "ADI is per nitrite ion; a printed salt amount isn't comparable")
        XCTAssertFalse(nitrite.canCompare)
    }

    func testNoReferenceTableMeansNoLimits() {
        let entries = [ServingEntry(date: now, servings: 1, nutrition: NutritionFacts(sodiumMg: 100), additiveIDs: ["aspartame"])]
        let totals = PurchaseTotals.nutrientTotals(entries, period: .today, now: now, calendar: calendar, limits: .empty)
        XCTAssertEqual(totals.first { $0.nutrient == .sodium }?.amount, 100)
        XCTAssertNil(totals.first { $0.nutrient == .sodium }?.reference)
        XCTAssertTrue(PurchaseTotals.additiveCounts(entries, now: now, calendar: calendar, limits: .empty, bodyWeightKg: 70).isEmpty)
    }

    func testDeleteAllClearsPackagesAndServingsLog() throws {
        let soda = try tracker.buy(name: "Soda", analysis: analysis(), date: now)
        try tracker.buy(name: "Soda", analysis: analysis(), date: now)
        try tracker.buy(name: "Chips", analysis: analysis("Chips"), date: now)
        try tracker.logServings(soda, servings: 2, date: now)
        XCTAssertFalse(try tracker.items().isEmpty)
        XCTAssertFalse(try tracker.entries().isEmpty)

        try tracker.deleteAll()

        XCTAssertTrue(try tracker.items().isEmpty)
        XCTAssertTrue(try tracker.entries().isEmpty)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<ServingLog>()), 0)
    }
}
