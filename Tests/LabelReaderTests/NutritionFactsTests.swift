import XCTest
@testable import LabelReader

final class NutritionFactsTests: XCTestCase {
    private func decode(_ json: String) throws -> LabelAnalysis {
        try LabelAnalysisDecoder.decode(json)
    }

    // MARK: Decoding

    func testDecodesNumbersAndStringsWithUnits() throws {
        let a = try decode("""
        {"headline":"Soda","ingredients":[{"name":"Water"}],
         "nutrition":{"servingsPerPack":"about 2","servingSize":" 1 can (355 mL) ","addedSugarG":"39 g",
                      "sodiumMg":"0.045 g","saturatedFatG":0,"caffeineMg":"34mg",
                      "statedAdditives":[{"additive":"Aspartame","mgPerServing":"180 mg"},{"additive":""},"bad"]}}
        """)
        let n = try XCTUnwrap(a.nutrition)
        XCTAssertEqual(n.servingsPerPack, 2)
        XCTAssertEqual(n.servingSize, "1 can (355 mL)")
        XCTAssertEqual(n.addedSugarG, 39)
        XCTAssertEqual(try XCTUnwrap(n.sodiumMg), 45, accuracy: 0.0001, "g converts to mg")
        XCTAssertEqual(n.saturatedFatG, 0, "A printed 0 stays 0")
        XCTAssertEqual(n.caffeineMg, 34)
        XCTAssertEqual(n.statedAdditives, [StatedAdditiveAmount(additiveID: "aspartame", mgPerServing: 180)])
    }

    func testMissingValuesAreUnknownNotZero() throws {
        let a = try decode(#"{"headline":"Bar","ingredients":[{"name":"Oats"}],"nutrition":{"sodiumMg":120}}"#)
        let n = try XCTUnwrap(a.nutrition)
        XCTAssertEqual(n.sodiumMg, 120)
        XCTAssertNil(n.addedSugarG)
        XCTAssertNil(n.saturatedFatG)
        XCTAssertNil(n.caffeineMg)
        XCTAssertNil(n.servingsPerPack)
        XCTAssertNil(n.servingSize)
    }

    func testNoNutritionIsNil() throws {
        XCTAssertNil(try decode(#"{"headline":"Bar","ingredients":[{"name":"Oats"}]}"#).nutrition)
        XCTAssertNil(try decode(#"{"headline":"Bar","nutrition":{}}"#).nutrition, "Empty block = unknown")
        XCTAssertNil(try decode(#"{"headline":"Bar","nutrition":null}"#).nutrition)
    }

    func testMalformedNutritionDoesNotBreakTheResult() throws {
        let a = try decode(#"{"headline":"Bar","ingredients":[{"name":"Oats"}],"nutrition":[1,2]}"#)
        XCTAssertEqual(a.headline, "Bar")
        XCTAssertNil(a.nutrition)
    }

    func testUnreadableOrNegativeNumbersAreUnknown() throws {
        let a = try decode("""
        {"headline":"Bar","nutrition":{"sodiumMg":-5,"addedSugarG":"<1 g","caffeineMg":"lots",
         "saturatedFatG":"2 oz","servingsPerPack":0,"servingSize":"1 bar"}}
        """)
        let n = try XCTUnwrap(a.nutrition)
        XCTAssertNil(n.sodiumMg)
        XCTAssertNil(n.addedSugarG, "\"<1 g\" is not guessed")
        XCTAssertNil(n.caffeineMg)
        XCTAssertNil(n.saturatedFatG, "Unknown unit")
        XCTAssertNil(n.servingsPerPack)
        XCTAssertEqual(n.servingSize, "1 bar")
    }

    func testRoundTripKeepsUnknownsUnknown() throws {
        let facts = NutritionFacts(servingsPerPack: 4, sodiumMg: 200)
        var a = LabelAnalysis(headline: "Bar", summary: "", verdict: .okay, allergens: [],
                              ingredients: [Ingredient(position: 0, name: "Oats")])
        a.nutrition = facts
        let data = try LabelAnalysisDecoder.encode(a)
        let back = try LabelAnalysisDecoder.decode(data)
        XCTAssertEqual(back.nutrition, facts)
        XCTAssertNil(back.nutrition?.addedSugarG)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("addedSugarG"))
    }

    // MARK: Units and parsing

    func testMassUnitConversions() {
        XCTAssertEqual(MassUnit.convert(1.5, from: .g, to: .mg), 1500)
        XCTAssertEqual(MassUnit.convert(2300, from: .mg, to: .g), 2.3, accuracy: 1e-9)
        XCTAssertEqual(MassUnit.convert(500, from: .mcg, to: .mg), 0.5, accuracy: 1e-9)
        XCTAssertEqual(MassUnit.convert(7, from: .mg, to: .mg), 7)
        XCTAssertEqual(MassUnit(symbol: "µg"), .mcg)
        XCTAssertEqual(MassUnit(symbol: " G "), .g)
        XCTAssertNil(MassUnit(symbol: "oz"))
    }

    func testBodyWeightConversions() {
        XCTAssertEqual(BodyWeightUnit.lb.kilograms(154), 69.853, accuracy: 0.001)
        XCTAssertEqual(BodyWeightUnit.kg.kilograms(70), 70)
        XCTAssertEqual(BodyWeightUnit.lb.fromKilograms(BodyWeightUnit.lb.kilograms(180)), 180, accuracy: 1e-9)
    }

    func testAmountParser() {
        XCTAssertEqual(NutrientAmountParser.number("2,300"), 2300)
        XCTAssertEqual(NutrientAmountParser.number("1,5"), 1.5)
        XCTAssertEqual(NutrientAmountParser.number("0.25"), 0.25)
        XCTAssertNil(NutrientAmountParser.number(""))
        XCTAssertNil(NutrientAmountParser.number("abc"))
        XCTAssertEqual(NutrientAmountParser.amount("2,300mg", in: .mg), 2300)
        XCTAssertEqual(NutrientAmountParser.amount("1.2 g", in: .mg), 1200)
        XCTAssertEqual(NutrientAmountParser.amount("800 mg", in: .g), 0.8)
        XCTAssertEqual(NutrientAmountParser.amount("12", in: .g), 12, "No unit: already in the field's unit")
        XCTAssertNil(NutrientAmountParser.amount("<0.5 g", in: .g))
        XCTAssertEqual(NutrientAmountParser.amount("about 3", in: nil), 3)
    }

    // MARK: Reference table

    func testBundledReferenceTableLoadsWithSources() throws {
        let limits = try XCTUnwrap(ReferenceLimits.load(from: .main), "additive_limits.json is in the app bundle")
        XCTAssertGreaterThanOrEqual(limits.version, 1)
        XCTAssertFalse(limits.updated.isEmpty)
        let sources: Set<String> = ["EFSA", "JECFA", "FDA"]
        for reference in limits.dailyReferences {
            XCTAssertTrue(sources.contains(reference.source), reference.nutrient)
            XCTAssertEqual(reference.url.scheme, "https")
            XCTAssertNotNil(Nutrient(rawValue: reference.nutrient), reference.nutrient)
        }
        for additive in limits.additives {
            XCTAssertTrue(sources.contains(additive.source), additive.id)
            XCTAssertEqual(additive.url.scheme, "https")
            XCTAssertGreaterThan(additive.adiMgPerKgBodyWeight, 0)
            XCTAssertTrue(additive.limitText.hasPrefix(additive.source), "The limit text names its source")
            XCTAssertFalse(additive.aliases.isEmpty)
        }
        XCTAssertEqual(limits.reference(for: .addedSugar)?.amount(in: .g), 50)
        XCTAssertEqual(limits.reference(for: .sodium)?.amount(in: .mg), 2300)
        XCTAssertEqual(limits.reference(for: .caffeine)?.amount(in: .mg), 400)
        let aspartame = try XCTUnwrap(limits.additive(id: "aspartame"))
        XCTAssertEqual(aspartame.adiMgPerKgBodyWeight, 40)
        XCTAssertEqual(aspartame.source, "EFSA")
        XCTAssertEqual(limits, ReferenceLimits.bundled)
    }

    func testAdditiveMatchingFromIngredients() {
        let limits = ReferenceLimits.bundled
        XCTAssertEqual(limits.additiveIDs(in: ["Water", "Aspartame", "Red 40", "Sodium Nitrite"]),
                       ["aspartame", "allura-red", "nitrite"])
        XCTAssertEqual(limits.additiveIDs(in: ["Oats", "Sugar"]), [])
        XCTAssertEqual(limits.additiveID(forName: "E951"), "aspartame")
    }

    // MARK: Mock explainer

    func testMockReadsOnlyPrintedNumbers() async throws {
        let text = "Nutrition: servings per pack 4, serving size 1 bar (40 g), added sugars 10 g, sodium 2,300mg. "
            + "Ingredients: oats, sugar, aspartame"
        let result = try await MockExplainer().explain(ExplainRequest(labelText: text))
        let n = try XCTUnwrap(result.nutrition)
        XCTAssertEqual(n.servingsPerPack, 4)
        XCTAssertEqual(n.servingSize, "1 bar (40 g)")
        XCTAssertEqual(n.addedSugarG, 10)
        XCTAssertEqual(n.sodiumMg, 2300)
        XCTAssertNil(n.saturatedFatG, "Not printed, so unknown")
        XCTAssertNil(n.caffeineMg)
        XCTAssertTrue(n.statedAdditives.isEmpty, "No amount printed for aspartame")
        XCTAssertEqual(result.ingredients.map(\.name), ["oats", "sugar", "aspartame"])
    }

    func testMockWithoutNumbersHasNoNutrition() async throws {
        let result = try await MockExplainer().explain(ExplainRequest(labelText: "Ingredients: water, sodium nitrite"))
        XCTAssertNil(result.nutrition)
    }

    func testMockReadsUSLabelWordOrder() throws {
        let text = "8 servings per container\nServing size 2/3 cup (55g)\nSaturated Fat 1g\nTrans Fat 0g\n"
            + "Sodium 160mg\nTotal Sugars 12g\nIncludes 10g Added Sugars\nProtein 3g"
        let n = try XCTUnwrap(MockNutrition.extract(from: text))
        XCTAssertEqual(n.servingsPerPack, 8)
        XCTAssertEqual(n.servingSize, "2/3 cup (55g)")
        XCTAssertEqual(n.addedSugarG, 10, "Not Total Sugars 12g")
        XCTAssertEqual(n.saturatedFatG, 1, "Not Trans Fat 0g")
        XCTAssertEqual(n.sodiumMg, 160)
        XCTAssertEqual(MockNutrition.extract(from: "about 2.5 servings per container")?.servingsPerPack, 2.5)
    }

    func testMockNeverGuessesFromNearbyNumbers() {
        XCTAssertNil(MockNutrition.extract(from: "Total Sugars 12g"), "Total sugars aren't added sugars")
        XCTAssertNil(MockNutrition.extract(from: "Trans Fat 0g\nPolyunsaturated Fat 2g\nMonounsaturated Fat 3g"))
        XCTAssertNil(MockNutrition.extract(from: "varied servings per container"), "No number printed")
        XCTAssertNil(MockNutrition.extract(from: "servings per container\n2/3 cup"),
                     "A number on the next line isn't the servings count")
        XCTAssertNil(MockNutrition.extract(from: "Total Sugars 12g\nIncludes Added Sugars"))
    }

    func testMockSkipsNutritionFactsSectionWhenSplittingIngredients() async throws {
        let text = "Ingredients: oats, sugar, salt.\n\nNutrition Facts:\n8 servings per container\nSodium 160mg"
        let result = try await MockExplainer().explain(ExplainRequest(labelText: text))
        XCTAssertEqual(result.ingredients.map(\.name), ["oats", "sugar", "salt"])
        XCTAssertEqual(result.nutrition?.servingsPerPack, 8)
        XCTAssertEqual(result.nutrition?.sodiumMg, 160)
    }
}
