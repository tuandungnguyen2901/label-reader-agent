import XCTest
@testable import LabelReader

/// The 13 real scans from the user's iPhone (Fixtures/real-scans.json). `labelText` is what the app used to send:
/// already-merged text, photos separated by a blank line. Each photo is fed back through the merger, both as is and
/// wrapped into short OCR-like lines, and the text to explain must be just the ingredient list, allergen statements
/// and (when printed) a Nutrition Facts block.
final class RealScanTextTests: XCTestCase {

    private struct Scan: Decodable { var labelText: String }

    private static let scans: [Scan] = {
        let url = Bundle(for: RealScanTextTests.self).url(forResource: "real-scans", withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("Fixtures/real-scans.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Scan].self, from: data)) ?? []
    }()

    /// Photos of scan `number` (1-based). `wrapped` splits each line into ~38-character lines like Vision returns.
    static func photos(_ number: Int, wrapped: Bool = false) -> [[String]] {
        scans[number - 1].labelText.components(separatedBy: "\n\n").map { photo in
            let lines = photo.components(separatedBy: "\n")
            return wrapped ? lines.flatMap { wrap($0) } : lines
        }
    }

    private static func wrap(_ line: String, width: Int = 38) -> [String] {
        var lines: [String] = []
        var current = ""
        for word in line.split(separator: " ") {
            if !current.isEmpty, current.count + word.count + 1 > width {
                lines.append(current)
                current = ""
            }
            current += current.isEmpty ? String(word) : " " + word
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    /// The text to explain for scan `number`, checked to be the same with wrapped lines.
    private func text(_ number: Int, file: StaticString = #filePath, line: UInt = #line) -> String {
        let plain = ScanTextMerger.merge(pageLines: Self.photos(number)).text
        let wrapped = ScanTextMerger.merge(pageLines: Self.photos(number, wrapped: true)).text
        XCTAssertEqual(plain, wrapped, "scan \(number): line breaks changed the result", file: file, line: line)
        return plain
    }

    private static let neverKept = [
        "FRITO-LAY", "SKU", "Trader Joe", "smartlabel", "Rainforest", "ra.org", "Start your morning", "Per Container",
        "Per serving", "% DV", "Dist.", "Sold Exclusively", "1-800", "©", "WHOLE FOODS", "SERVING SUGGESTION",
        "HEART HEALTHY", "QUAKER", "QUESTIONS", "DO NOT PURCHASE", "BIUENGINEERED", "Best if used", "Amount/serving",
        "Tasty Rewards", "GLUTEN FREE", "CAMPBELL", "fritolay.com", "KREATYNA", "TÄGLICHEN", "DO NOT EXCEED",
        "Good Source", "GOOD SOURCE", "NO ARTIFICIAL", "Find out more", "REFRIGERATE", "Daily Value",
    ]

    func testFixturesLoad() {
        XCTAssertEqual(Self.scans.count, 13)
    }

    func testNoScanKeepsNonIngredientText() {
        for number in 1...13 {
            let text = text(number)
            for phrase in Self.neverKept {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(phrase), "scan \(number) kept \"\(phrase)\":\n\(text)")
            }
            XCTAssertEqual(text.components(separatedBy: "Ingredients:").count - 1, 1, "scan \(number): one list\n\(text)")
            XCTAssertTrue(text.hasPrefix("Ingredients: "), "scan \(number)")
        }
    }

    // MARK: - Each scan

    func testCreatineMultiLanguageSupplement() {
        XCTAssertEqual(text(1), "Ingredients: CREA MONOHYDRATE.\nPRODUCT MAY MILK PEANUTS.")
    }

    func testWholeFoodsOatsDropsFrontOfPack() {
        XCTAssertEqual(text(2), "Ingredients: ORGANIC ROLLED OATS.\nMAY CONTAIN WHEAT.")
    }

    func testSrirachaKeepsFootnoteButNotDistributor() {
        let text = text(3)
        XCTAssertTrue(text.hasPrefix("Ingredients: GROUND RED CHILI PEPPERS (RED JALAPENO PEPPERS"), text)
        XCTAssertTrue(text.contains("CONTAINS 2% OR LESS OF GARLIC POWDER"), "2% phrase stays in the list")
        XCTAssertTrue(text.hasSuffix("XANTHAN GUM. *PROCESSING AID"), text)
    }

    func testHaagenDazsKeepsOnlyTheCleanCopy() {
        XCTAssertEqual(text(4), """
            Ingredients: CREAM, SKIM MILK, SUGAR, CORN SYRUP, ALMONDS, COCOA PROCESSED WITH ALKALI', EGG YOLKS, \
            CORN STARCH, SAFFLOWER OIL, EGG WHITES, CREAM OF TARTAR, SALT, PECTIN, NATURAL FLAVOR.
            CONTAINS: MILK, ALMOND AND EGG INGREDIENTS.
            """)
    }

    func testPregoSingleListKeepsAllergensEvenWithUnclosedBracket() {
        let text = text(5)
        XCTAssertTrue(text.hasPrefix("Ingredients: WATER, CREAM, PARMESAN CHEESE"), text)
        XCTAssertTrue(text.hasSuffix("ANHYDROUS MILAR.\nCONTAINS: EGG, MILK."), text)
    }

    func testPregoThreePhotosGiveOneListAndANutritionBlock() throws {
        let text = text(6)
        XCTAssertEqual(text.components(separatedBy: "WATER, CREAM").count - 1, 1, text)
        XCTAssertTrue(text.contains("\nCONTAINS: EGG, MILK.\n\nNutrition Facts\n"), text)
        for row in ["Sodium 390mg", "Cholesterol 30mg", "Total Carbohydrate 3g", "Added Sugars 0g", "Protein 1g"] {
            XCTAssertTrue(text.contains("\n" + row), "missing \(row)")
        }
        XCTAssertFalse(text.contains("GREETS"), "the second, header-less copy is dropped")
        // The sample explainer reads the numbers and keeps them out of the ingredient names.
        let facts = try XCTUnwrap(MockNutrition.extract(from: text))
        XCTAssertEqual(facts.sodiumMg, 390)
        XCTAssertEqual(facts.addedSugarG, 0)
        XCTAssertFalse(MockExplainer.splitIngredients(text).contains { $0.contains("Sodium") })
    }

    func testDoritosAllergenLineEndsBeforeTheCompany() {
        XCTAssertTrue(text(7).hasSuffix("AND CITRIC ACID.\nCONTAINS MILK INGREDIENTS"), text(7))
        XCTAssertTrue(text(8).hasSuffix("AND CITRIC ACID.\nCONTAINS MILK INGREDIENTS."), text(8))
        XCTAssertTrue(text(8).hasPrefix("Ingredients: CORN, VEGETABLE OIL (CORN, CANOLA, SOYBEAN, AND/OR SUNFLOWER OIL)"))
    }

    func testTraderJoesCornmealSnack() {
        XCTAssertTrue(text(9).hasSuffix("NATURAL SPICE EXTRACTIVES.\nCONTAINS MILK."), text(9))
        let text = text(10)
        XCTAssertTrue(text.hasPrefix("Ingredients: CORNMEAL, VEGETABLE OIL"), text)
        XCTAssertTrue(text.hasSuffix("\nCONTAINS MILK."), text)
        XCTAssertFalse(text.contains("Saturated Fat"), text)
        XCTAssertFalse(text.contains("DEPROTEINIZED"), "the half-read copy on the Nutrition Facts photo is dropped")
    }

    func testDoritosWithoutAllergenStatementEndsAtTheList() {
        XCTAssertTrue(text(11).hasSuffix("DISODIUM GUANYLATE, AND STEVIA LEAF EXTRACT."), text(11))
    }

    func testQuakerGranolasDropMarketing() {
        XCTAssertEqual(text(12), """
            Ingredients: Whole grain oats, whole grain wheat, sugar, raisins, vegetable oil (canola and/or soybean oil), \
            whey, inulin, almonds, nonfat dry milk, glycerin, molasses, whey protein concentrate, honey, natural flavor, \
            sunflower oil, tocopherols (to preserve freshness).
            CONTAINS ALMOND, COCONUT, MILK AND WHEAT INGREDIENTS.
            """)
        XCTAssertEqual(text(13), """
            Ingredients: WHOLE GRAIN OATS, WHOLE GRAIN WHEAT, SUGAR, MILK PROTEIN ISOLATE, CANOLA OIL, WHEY PROTEIN \
            ISOLATE, AND LESS THAN 2% OF ALMONDS, MOLASSES, SEMISWEET CHOCOLATE (SUGAR, CHOCOLATE LIQUOR, DEXTROSE), \
            COCOA POWDER, NATURAL FLAVORS, SALT, SUNFLOWER OIL, AND MIXED TOCOPHEROLS (TO PRESERVE FRESHNESS).
            CONTAINS ALMOND, MILK, AND WHEAT INGREDIENTS.
            """)
    }

    // MARK: - Photos merged in other ways

    func testTwoPhotosOfTheSameDoritosPanelGiveOneCopy() {
        let text = ScanTextMerger.merge(pageLines: Self.photos(7, wrapped: true) + Self.photos(8, wrapped: true)).text
        XCTAssertEqual(text.components(separatedBy: "DISODIUM GUANYLATE").count - 1, 1, text)
        XCTAssertEqual(text.components(separatedBy: "CONTAINS MILK").count - 1, 1, text)
        XCTAssertFalse(text.contains("FRITO"), text)
    }

    func testHaagenDazsPhotosInEitherOrderKeepTheCleanCopy() {
        let photos = Self.photos(4, wrapped: true)
        let forward = ScanTextMerger.merge(pageLines: photos).text
        let reversed = ScanTextMerger.merge(pageLines: photos.reversed()).text
        XCTAssertEqual(forward, reversed)
        XCTAssertFalse(forward.contains("MILX"), "the misread statement is a copy of the clean one")
    }

    func testTraderJoesScansInEitherOrderGiveTheCleanList() {
        let clean = ScanTextMerger.merge(pageLines: Self.photos(9, wrapped: true)).text
        XCTAssertEqual(ScanTextMerger.merge(pageLines: Self.photos(9, wrapped: true) + Self.photos(10, wrapped: true)).text, clean)
        XCTAssertEqual(ScanTextMerger.merge(pageLines: Self.photos(10, wrapped: true) + Self.photos(9, wrapped: true)).text, clean)
    }

    func testFrontOfPackFirstIsDropped() {
        let photos = Self.photos(13, wrapped: true)
        let text = ScanTextMerger.merge(pageLines: [photos[1], photos[0]]).text
        XCTAssertEqual(text, ScanTextMerger.merge(pageLines: [photos[0]]).text)
    }

    func testListWrappingOntoASecondPhotoStillJoinsWithMarketingDropped() throws {
        let list = try XCTUnwrap(Self.photos(13).first?.first)
        let cut = try XCTUnwrap(list.range(of: "CANOLA OIL, "))
        let first = Self.wrap(String(list[..<cut.upperBound]))
        let second = Self.wrap(String(list[cut.upperBound...])) + ["CONTAINS ALMOND, MILK, AND WHEAT INGREDIENTS."]
        let marketing = Self.photos(13, wrapped: true)[1]
        let text = ScanTextMerger.merge(pageLines: [first, second, marketing]).text
        XCTAssertEqual(text, """
            Ingredients: WHOLE GRAIN OATS, WHOLE GRAIN WHEAT, SUGAR, MILK PROTEIN ISOLATE, CANOLA OIL,

            WHEY PROTEIN ISOLATE, AND LESS THAN 2% OF ALMONDS, MOLASSES, SEMISWEET CHOCOLATE (SUGAR, CHOCOLATE \
            LIQUOR, DEXTROSE), COCOA POWDER, NATURAL FLAVORS, SALT, SUNFLOWER OIL, AND MIXED TOCOPHEROLS (TO \
            PRESERVE FRESHNESS).
            CONTAINS ALMOND, MILK, AND WHEAT INGREDIENTS.
            """)
    }

    func testSinglePhotoAddsNutritionFactsAsItsOwnBlock() {
        let text = ScanTextMerger.merge(pageLines: [Self.photos(6)[0] + Self.photos(6)[1]]).text
        let parts = text.components(separatedBy: "\n\nNutrition Facts\n")
        XCTAssertEqual(parts.count, 2, text)
        XCTAssertFalse(parts[0].contains("Sodium"), "nutrition stays out of the ingredient list: \(text)")
        XCTAssertTrue(parts[1].contains("Sodium 390mg"), text)
    }
}

/// From the second round of real scans on the phone (creatine tub, Trader Joe's lemonade).
final class RealScanRoundTwoTests: XCTestCase {
    func testCaloriesReadWhenTheNumberSitsApartOrIsMisread() {
        let block = { (text: String) in NutritionPanelReader.block(NutritionPanelReader.rows(in: text)) }
        XCTAssertTrue(block("Nutrition Facts\nCalories\n% Daily Value*\n35\nTotal Fat 0g 0%").contains("Calories 35"))
        XCTAssertTrue(block("Nutrition Facts\nCalones 35\nSodium 5mg").contains("Calories 35"))
        XCTAssertTrue(block("Nutrition Facts\n35 calories per serving\nSodium 5mg").contains("Calories 35"))
        // Never another nutrient's amount or the footnote.
        XCTAssertFalse(block("Nutrition Facts\nCalories\nTotal Fat 0g\nSodium 5mg").contains("Calories"))
        XCTAssertFalse(block("Nutrition Facts\nSodium 5mg\n2,000 calories a day is used for general advice").contains("Calories"))
    }

    func testSampleExplainerStopsAtTheListEnd() {
        let creatine = "Ingredients: CREATINE MONOHYDRATE.\nPRODUCT MAY CONTAIN MILK (INCLUDING LACIOSE), SOYBEANS."
        XCTAssertEqual(MockExplainer.splitIngredients(creatine).map(\.trimmed), ["CREATINE MONOHYDRATE"])
        let lemonade = "Ingredients: WATER, ORGANIC LEMON JUICE, STEVIA LEAF.\n\nNutrition Facts\nServing size 8 fl oz (240mL)\nSodium 5mg"
        XCTAssertEqual(MockExplainer.splitIngredients(lemonade).map(\.trimmed), ["WATER", "ORGANIC LEMON JUICE", "STEVIA LEAF"])
    }

    func testFrontNamesDropTheWeight() {
        XCTAssertEqual(ProductTitle.usableName("CREATINE 500 ge", trimNoise: true), "Creatine")
        XCTAssertEqual(ProductTitle.usableName("Rolled Oats 16 oz", trimNoise: true), "Rolled Oats")
        XCTAssertEqual(ProductTitle.usableName("Diet 7UP", trimNoise: true), "Diet 7UP")
    }
}
