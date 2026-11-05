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

    func testNutritionBlockAfterIngredients() {
        let cleaned = OCRTextCleaner.clean(lines: [
            "Ingredients: oats, sugar.", "Nutrition Facts", "8 servings per container", "Calories", "230",
            "Sodium 160mg", "Distributed by Acme Foods",
        ])
        XCTAssertEqual(cleaned.ingredientText, "Ingredients: oats, sugar.")
        XCTAssertEqual(cleaned.nutritionText, "8 servings per container\nCalories\n230\nSodium 160mg")
        XCTAssertFalse(cleaned.isNutritionOnly)
    }

    func testNutritionBlockBeforeIngredientsStopsAtTheList() {
        let cleaned = OCRTextCleaner.clean(lines: [
            "Nutrition Facts 4 servings per container", "Sodium 5mg", "INGREDIENTS: water, salt.",
        ])
        XCTAssertEqual(cleaned.ingredientText, "Ingredients: water, salt.")
        XCTAssertEqual(cleaned.nutritionText, "4 servings per container\nSodium 5mg")
    }

    func testPanelWithoutIngredientsIsNutritionOnly() {
        let cleaned = OCRTextCleaner.clean(lines: ["ACME FOODS", "Nutrition Facts", "Sodium 160mg"])
        XCTAssertEqual(cleaned.ingredientText, "", "Brand text next to a panel isn't guessed to be ingredients")
        XCTAssertTrue(cleaned.isNutritionOnly)
        XCTAssertEqual(cleaned.nutritionText, "Sodium 160mg")
    }

    func testNoNutritionPanelMeansNoNutritionText() {
        XCTAssertEqual(OCRTextCleaner.clean(lines: ["Ingredients: oats"]).nutritionText, "")
    }

    func testReadLabelThrowsNutritionOnlyForAPanel() async {
        let recognizer = StubTextRecognizer(lines: ["Nutrition Facts", "Sodium 160mg"])
        do {
            _ = try await recognizer.readLabel(from: Self.image(lines: ["x"]))
            XCTFail("expected nutritionOnly")
        } catch {
            XCTAssertEqual(error as? OCRError, .nutritionOnly(nutritionText: "Sodium 160mg"))
        }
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
        for error in [OCRError.unreadableImage, .noText, .nutritionOnly(nutritionText: ""), .failed] {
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
