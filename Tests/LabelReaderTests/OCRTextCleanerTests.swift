import XCTest
import UIKit
@testable import LabelReader

final class OCRTextCleanerTests: XCTestCase {

    private func ingredients(_ lines: [String]) -> String {
        OCRTextCleaner.clean(lines: lines).ingredientText
    }

    // MARK: - Sections

    func testStartsAtIngredientsHeaderAndDropsMarketingAbove() {
        let text = ingredients([
            "CRUNCHY OAT BITES",
            "Made with real ingredients.",
            "INGREDIENTS: Whole grain oats, sugar,",
            "salt.",
        ])
        XCTAssertEqual(text, "Ingredients: Whole grain oats, sugar, salt.")
    }

    func testHeaderOnItsOwnLineWithoutColon() {
        XCTAssertEqual(ingredients(["Ingredients", "oats, honey"]), "Ingredients: oats, honey")
    }

    func testNoHeaderKeepsEverything() {
        XCTAssertEqual(ingredients(["oats, sugar,", "salt"]), "oats, sugar, salt")
    }

    func testStopsAtNutritionFactsAndManufacturer() {
        let text = ingredients([
            "Ingredients: oats, sugar.",
            "Contains: wheat.",
            "Distributed by Acme Foods, Springfield",
            "Nutrition Facts",
            "Sodium 140mg",
        ])
        XCTAssertEqual(text, "Ingredients: oats, sugar.\nContains: wheat.")
    }

    func testCutsStopMarkerMidLine() {
        XCTAssertEqual(ingredients(["Ingredients: milk, cultures. Keep refrigerated."]), "Ingredients: milk, cultures.")
    }

    func testFullTextKeepsNutritionFacts() {
        let cleaned = OCRTextCleaner.clean(lines: ["Ingredients: oats", "Nutrition Facts", "Sodium 140mg"])
        XCTAssertEqual(cleaned.fullText, "Ingredients: oats\nNutrition Facts\nSodium 140mg")
    }

    // MARK: - Allergen statements

    func testAllergenStatementsGetTheirOwnLines() {
        let text = ingredients([
            "Ingredients: wheat flour, sugar, cocoa. Contains: wheat, soy. May contain",
            "peanuts.",
        ])
        XCTAssertEqual(text, "Ingredients: wheat flour, sugar, cocoa.\nContains: wheat, soy.\nMay contain peanuts.")
    }

    func testContainsTwoPercentStaysInTheIngredientList() {
        let text = ingredients([
            "Ingredients: corn, oil,",
            "contains 2% or less of: salt, citric acid.",
            "CONTAINS MILK.",
        ])
        XCTAssertEqual(text, "Ingredients: corn, oil, contains 2% or less of: salt, citric acid.\nCONTAINS MILK.")
    }

    func testFacilityStatement() {
        let text = ingredients(["Ingredients: oats. Made in a facility that also processes tree nuts."])
        XCTAssertEqual(text, "Ingredients: oats.\nMade in a facility that also processes tree nuts.")
    }

    func testAllergenStatementEndsAtItsSentenceEnd() {
        let text = ingredients([
            "Ingredients: corn, salt.",
            "CONTAINS MILK INGREDIENTS. FRITO-LAY, INC. PLANO, TX 75024-4099",
        ])
        XCTAssertEqual(text, "Ingredients: corn, salt.\nCONTAINS MILK INGREDIENTS.")
    }

    func testAllergenStatementWithoutPeriodEndsAfterIngredientsOrAtAStopPhrase() {
        XCTAssertEqual(ingredients(["Ingredients: corn.", "CONTAINS MILK INGREDIENTS FRITO-LAY, INC. PLANO, TX"]),
                       "Ingredients: corn.\nCONTAINS MILK INGREDIENTS")
        XCTAssertEqual(ingredients(["Ingredients: cream.", "CONTAINS: MILK, EGG Rainforest Alliance Certified"]),
                       "Ingredients: cream.\nCONTAINS: MILK, EGG")
    }

    func testTextAfterTheLastStatementIsDropped() {
        XCTAssertEqual(ingredients(["Ingredients: oats.", "MAY CONTAIN WHEAT.", "WHOLE FOODS Old-Fashioned ROLLED OATS"]),
                       "Ingredients: oats.\nMAY CONTAIN WHEAT.")
    }

    func testContainsInsideBracketsStaysInTheList() {
        XCTAssertEqual(ingredients(["Ingredients: vegetable oil (contains: canola or sunflower), salt."]),
                       "Ingredients: vegetable oil (contains: canola or sunflower), salt.")
    }

    func testContainsLineIsFoundAfterAnUnclosedBracket() {
        XCTAssertEqual(ingredients(["Ingredients: cheese (milk, salt, enzymes, water.", "CONTAINS: MILK."]),
                       "Ingredients: cheese (milk, salt, enzymes, water.\nCONTAINS: MILK.")
    }

    // MARK: - Stop phrases

    func testStopsAtCompanyContactCertificationAndClaims() {
        let cases: [(String, String)] = [
            ("Ingredients: chili, salt. *PROCESSING AID DIST. & SOLD EXCLUSIVELY BY: TRADER JOE'S",
             "Ingredients: chili, salt. *PROCESSING AID"),
            ("Ingredients: corn, salt. CONTAINS MILK. Dist. & Sold Exclusively By: Trader Joe's SKU# 53371 GLUTEN FREE",
             "Ingredients: corn, salt.\nCONTAINS MILK."),
            ("Ingredients: corn, stevia leaf extract. FRITO-LAY, INC. PLANO, TX", "Ingredients: corn, stevia leaf extract."),
            ("Ingredients: corn, salt smartlabel® scan here", "Ingredients: corn, salt"),
            ("Ingredients: corn, salt Questions or comments? 1-800-352-4477", "Ingredients: corn, salt"),
            ("Ingredients: corn, salt 1-800-352-4477", "Ingredients: corn, salt"),
            ("Ingredients: cream, sugar. Find out more at ra.org.", "Ingredients: cream, sugar."),
            ("Ingredients: oats, honey © 2019 Quaker", "Ingredients: oats, honey"),
            ("Ingredients: oats. Best if used by date on package", "Ingredients: oats."),
            ("Ingredients: water, salt DO NOT PURCHASE IF SAFETY BUTTON IS UP", "Ingredients: water, salt"),
            ("Ingredients: corn, soy. BIOENGINEERED FOOD INGREDIENTS", "Ingredients: corn, soy."),
            ("Ingredients: corn, soy. Partially produced with genetic engineering.", "Ingredients: corn, soy."),
            ("Ingredients: oats. SERVING SUGGESTION. Recreate the pic", "Ingredients: oats."),
            ("Ingredients: oats. Good Source of Fiber & Iron", "Ingredients: oats."),
            ("Ingredients: oats. HEART HEALTHY Diets rich in whole grain", "Ingredients: oats."),
            ("Ingredients: ice cream. KEEP FROZEN.", "Ingredients: ice cream."),
            ("Ingredients: creatine. Warnings: do not exceed the recommended dose", "Ingredients: creatine."),
            ("Ingredients: corn, salt. www.example.com", "Ingredients: corn, salt."),
        ]
        for (line, expected) in cases {
            XCTAssertEqual(ingredients([line]), expected, line)
        }
    }

    func testStopPhrasesDoNotCutRealIngredients() {
        let list = "Ingredients: zinc oxide, cocoa processed with alkali, sodium phosphate, gluten-free oats, "
            + "certified organic cane sugar, fair trade cocoa, packed in water, natural flavor."
        XCTAssertEqual(ingredients([list]), list)
    }

    // MARK: - Truncated header and copies

    func testTruncatedHeaderAtThePhotoEdge() {
        XCTAssertEqual(ingredients(["DAILY INTAKE OF 3 G OF CREATINE GREDIENTS: CREA MONOHYDRATE."]),
                       "Ingredients: CREA MONOHYDRATE.")
        XCTAssertEqual(ingredients(["NGREDIENTS", "oats, salt"]), "Ingredients: oats, salt")
    }

    func testListReadTwiceInOnePhotoKeepsTheBestCopy() {
        let cleaned = OCRTextCleaner.clean(lines: [
            "Ingredients: CREAM, 590 Per serving Per Container ALMONDS, COCOA PROCESE I CORN STARCH, SAFE ONE 0. B",
            "TARTAR, SALT, PECTIN, NATAL Calories",
            "CONTAINS: MILX, ALMOND AND ET",
            "Ingredients: CREAM, SKIM MILK, SUGAR, ALMONDS, COCOA, CORN STARCH, CREAM OF TARTAR, SALT, PECTIN.",
            "CONTAINS: MILK, ALMOND AND EGG INGREDIENTS.",
        ])
        XCTAssertEqual(cleaned.ingredientText, """
            Ingredients: CREAM, SKIM MILK, SUGAR, ALMONDS, COCOA, CORN STARCH, CREAM OF TARTAR, SALT, PECTIN.
            CONTAINS: MILK, ALMOND AND EGG INGREDIENTS.
            """)
    }

    func testSecondComponentListIsNotACopy() {
        XCTAssertEqual(ingredients(["Crust ingredients: flour, butter, salt.", "Filling ingredients: apples, cinnamon."]),
                       "Ingredients: flour, butter, salt. Filling ingredients: apples, cinnamon.")
    }

    // MARK: - Nutrition Facts mixed into the list

    func testRemovesNutritionFragmentsFromTheList() {
        XCTAssertEqual(
            ingredients(["Ingredients: cream, Per serving Per Container almonds, Calories 190 salt, % DV* % DV*",
                         "sugar, Total Fat 5g 6%, Sodium 390mg, Amount/serving pectin"]),
            "Ingredients: cream, almonds, salt, sugar, pectin")
    }

    func testKeepsPercentAndVitaminAmountsThatBelongToTheList() {
        let list = "Ingredients: corn, and less than 2% of salt, contains 2% or less of: whey, "
            + "vitamin A palmitate (1,000 IU), Red 40, sodium phosphate, milk protein isolate."
        XCTAssertEqual(ingredients([list]), list)
    }

    func testNutritionRowsAreKeptAsDataNotInTheIngredientText() {
        let cleaned = OCRTextCleaner.clean(lines: ["Ingredients: oats.", "Nutrition Facts", "Calories 190", "Sodium 140mg"])
        XCTAssertEqual(cleaned.ingredientText, "Ingredients: oats.")
        XCTAssertEqual(cleaned.nutritionRows.map(\.line), ["Calories 190", "Sodium 140mg"])
    }

    func testListEndsTellsWhetherTheListMayCarryOn() {
        XCTAssertFalse(OCRTextCleaner.clean(lines: ["Ingredients: oats, sugar,"]).listEnds)
        XCTAssertTrue(OCRTextCleaner.clean(lines: ["Ingredients: oats, sugar."]).listEnds)
        XCTAssertTrue(OCRTextCleaner.clean(lines: ["Ingredients: oats", "Contains: wheat"]).listEnds)
        XCTAssertTrue(OCRTextCleaner.clean(lines: ["Ingredients: oats", "Distributed by Acme"]).listEnds)
    }

    // MARK: - Joining and punctuation

    func testRejoinsWordSplitAcrossLinesKeepingHyphen() {
        XCTAssertEqual(ingredients(["Ingredients: partially hydro-", "genated oil, high-", "fructose corn syrup"]),
                       "Ingredients: partially hydro-genated oil, high-fructose corn syrup")
    }

    func testTidiesSpacingAroundPunctuation() {
        XCTAssertEqual(ingredients(["Ingredients :  oats ,sugar,,salt ( sea ) ;  honey.."]),
                       "Ingredients: oats, sugar, salt (sea); honey.")
    }

    func testKeepsNumbersWithCommas() {
        XCTAssertEqual(ingredients(["Ingredients: vitamin A 1,000 IU, salt"]), "Ingredients: vitamin A 1,000 IU, salt")
    }

    func testDropsTrailingSeparators() {
        XCTAssertEqual(ingredients(["Ingredients: oats, sugar,"]), "Ingredients: oats, sugar")
    }

    // MARK: - Characters and noise

    func testNormalizesUnicodeBulletsDashesQuotesAndLigatures() {
        XCTAssertEqual(ingredients(["Ingredients: oats • sugar \u{2013} cane, ﬂour, baker\u{2019}s yeast\u{00A0}\u{00A0}"]),
                       "Ingredients: oats, sugar - cane, flour, baker's yeast")
    }

    func testDropsNoiseLines() {
        XCTAssertEqual(ingredients(["|||| 0 12345 67890 |", "Ingredients: oats", "%", "salt"]), "Ingredients: oats salt")
    }

    func testNeverChangesWords() {
        // OCR mistakes are left for the explainer; the cleaner doesn't guess.
        XCTAssertEqual(ingredients(["Ingredients: sugcr, SALT, Mi1k"]), "Ingredients: sugcr, SALT, Mi1k")
    }

    func testEmptyAndNoiseOnlyInput() {
        XCTAssertTrue(OCRTextCleaner.clean(lines: []).isEmpty)
        XCTAssertTrue(OCRTextCleaner.clean("  \n 123 \n ||| ").isEmpty)
        XCTAssertTrue(OCRTextCleaner.clean(lines: ["Ingredients:"]).isEmpty)
    }

    func testCleanedTextWorksWithMockExplainerSplit() {
        let text = ingredients(["INGREDIENTS: oats, sugar. Contains: wheat. May contain peanuts."])
        XCTAssertEqual(MockExplainer.splitIngredients(text), ["oats", "sugar"])
    }

    // MARK: - Recognizer

    func testReadLabelCleansRecognizedLines() async throws {
        let recognizer = StubTextRecognizer(lines: ["Ingredients: oats ,", "salt", "Nutrition Facts"])
        let cleaned = try await recognizer.readLabel(from: Self.image(lines: ["x"]))
        XCTAssertEqual(cleaned.ingredientText, "Ingredients: oats, salt")
    }

    func testReadLabelThrowsNoTextWhenNothingUsable() async {
        let recognizer = StubTextRecognizer(lines: ["||| 123"])
        do {
            _ = try await recognizer.readLabel(from: Self.image(lines: ["x"]))
            XCTFail("expected noText")
        } catch {
            XCTAssertEqual(error as? OCRError, .noText)
        }
    }

    func testReadLabelPassesRecognizerErrors() async {
        let recognizer = StubTextRecognizer(lines: [], error: .failed)
        do {
            _ = try await recognizer.readLabel(from: Self.image(lines: ["x"]))
            XCTFail("expected failed")
        } catch {
            XCTAssertEqual(error as? OCRError, .failed)
        }
    }

    func testReadLabelRejectsImageWithoutBitmap() async {
        do {
            _ = try await StubTextRecognizer(lines: ["oats"]).readLabel(from: UIImage())
            XCTFail("expected unreadableImage")
        } catch {
            XCTAssertEqual(error as? OCRError, .unreadableImage)
        }
    }

    func testOCRErrorsHaveFriendlyMessages() {
        for error in [OCRError.unreadableImage, .noText, .failed] {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }

    /// End-to-end on-device Vision OCR of a rendered label.
    func testVisionRecognizesRenderedLabel() async throws {
        let image = Self.image(lines: ["INGREDIENTS: OATS, SUGAR,", "SALT. CONTAINS: WHEAT."])
        let cleaned = try await VisionTextRecognizer().readLabel(from: image)
        let lower = cleaned.ingredientText.lowercased()
        XCTAssertTrue(lower.hasPrefix("ingredients:"), cleaned.ingredientText)
        for word in ["oats", "sugar", "salt", "contains", "wheat"] {
            XCTAssertTrue(lower.contains(word), "missing \(word) in \(cleaned.ingredientText)")
        }
    }

    static func image(lines: [String]) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let size = CGSize(width: 900, height: 80 + 70 * lines.count)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .semibold), .foregroundColor: UIColor.black,
            ]
            for (i, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 30, y: 40 + 70 * i), withAttributes: attrs)
            }
        }
    }
}
