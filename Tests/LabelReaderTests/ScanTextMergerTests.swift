import XCTest
@testable import LabelReader

final class ScanTextMergerTests: XCTestCase {
    // MARK: - Dedup

    func testDropsLinesRepeatedFromAnEarlierPage() {
        let pages = [
            ["Ingredients: oats, sugar,", "salt, honey,"],
            ["SALT, HONEY", "cinnamon, natural flavor."],
        ]
        XCTAssertEqual(ScanTextMerger.dedupe(pages), [
            ["Ingredients: oats, sugar,", "salt, honey,"],
            ["cinnamon, natural flavor."],
        ])
    }

    func testKeepsRepeatsInsideOnePageAndShortLines() {
        let pages = [["milk", "milk", "of"], ["of", "soy"]]
        XCTAssertEqual(ScanTextMerger.dedupe(pages), [["milk", "milk", "of"], ["of", "soy"]])
    }

    func testKeyIgnoresCaseSpacesAndPunctuation() {
        XCTAssertEqual(ScanTextMerger.key("Sugar,  Salt."), ScanTextMerger.key("SUGAR SALT"))
    }

    // MARK: - Merge

    func testSinglePageIsTheIngredientListOnly() {
        let merged = ScanTextMerger.merge(pageLines: [["Ingredients: water, sugar,", "salt.", "Nutrition Facts", "Sodium 5mg"]])
        XCTAssertEqual(merged.text, "Ingredients: water, sugar, salt.")
        XCTAssertTrue(merged.fullText.contains("Sodium 5mg"))
    }

    func testPagesJoinInOrderWithABlankLineAndOverlapRemoved() {
        let merged = ScanTextMerger.merge(pageLines: [
            ["INGREDIENTS: WHOLE GRAIN OATS,", "SUGAR, SALT,"],
            ["SUGAR, SALT,", "NATURAL FLAVOR, PEANUTS.", "CONTAINS: PEANUTS."],
        ])
        XCTAssertEqual(merged.text, "Ingredients: WHOLE GRAIN OATS, SUGAR, SALT,\n\nNATURAL FLAVOR, PEANUTS.\nCONTAINS: PEANUTS.")
        XCTAssertEqual(merged.text.components(separatedBy: "SALT").count - 1, 1)
    }

    func testNutritionOnlyPageAddsItsLinesWhenThereAreSeveralPages() {
        let merged = ScanTextMerger.merge(pageLines: [
            ["Ingredients: oats, salt."],
            ["Nutrition Facts", "Sodium 200mg", "Added Sugars 4g"],
        ])
        XCTAssertTrue(merged.text.hasPrefix("Ingredients: oats, salt.\n\n"), merged.text)
        XCTAssertTrue(merged.text.contains("Sodium 200mg"), merged.text)
    }

    func testCommaKeptOnlyWhenTheNextPageContinuesTheList() {
        XCTAssertEqual(ScanTextMerger.continuingLists(["Ingredients: oats, salt", "honey."]),
                       ["Ingredients: oats, salt,", "honey."])
        XCTAssertEqual(ScanTextMerger.continuingLists(["Ingredients: oats, salt", "Contains: milk."]),
                       ["Ingredients: oats, salt", "Contains: milk."])
        XCTAssertEqual(ScanTextMerger.continuingLists(["Ingredients: oats.", "Nutrition Facts"]),
                       ["Ingredients: oats.", "Nutrition Facts"])
    }

    func testEmptyPagesAreSkipped() {
        let merged = ScanTextMerger.merge(pageLines: [["|||", "12"], ["Ingredients: rice."]])
        XCTAssertEqual(merged.text, "Ingredients: rice.")
        XCTAssertEqual(ScanTextMerger.joinPages([" a ", "", "b"]), "a\n\nb")
    }

    // MARK: - Front of package

    func testFrontOfPackageLooksLikeFront() {
        XCTAssertTrue(ScanTextMerger.looksLikeFront(["CRUNCHY", "Honey Oat Clusters", "NET WT 12 OZ (340g)"]))
    }

    func testLabelPagesDoNotLookLikeFront() {
        XCTAssertFalse(ScanTextMerger.looksLikeFront(["Ingredients: oats, sugar"]))
        XCTAssertFalse(ScanTextMerger.looksLikeFront(["Nutrition Facts", "Calories 120"]))
        XCTAssertFalse(ScanTextMerger.looksLikeFront(["salt, honey, cinnamon, natural flavor, soy lecithin"]),
                       "An ingredient list without its header is a comma list, not a front")
        XCTAssertFalse(ScanTextMerger.looksLikeFront([]))
    }

    // MARK: - Poor OCR

    func testGoodTextIsNotPoor() {
        XCTAssertEqual(ScanTextQuality.problems("Ingredients: whole grain oats, sugar, salt, natural flavor."), [])
        XCTAssertFalse(ScanTextQuality.isPoor("Ingredients: water"))
    }

    func testVeryLittleTextIsPoor() {
        XCTAssertTrue(ScanTextQuality.problems("Ingredients: tea").contains(.tooLittleText))
    }

    func testMissingIngredientsKeywordIsPoor() {
        let problems = ScanTextQuality.problems("whole grain oats, sugar, salt, natural flavor")
        XCTAssertEqual(problems, [.noIngredientsKeyword])
        XCTAssertNotNil(ScanTextQuality.notice(for: problems))
    }

    func testGarbageCharactersArePoor() {
        let problems = ScanTextQuality.problems("Ingredients: o@ts, s#g~r, s^lt, ©¥§ fl@v#r ¶¶ ¤¤ ~~ ^^")
        XCTAssertTrue(problems.contains(.garbled), "\(problems)")
    }

    func testNoticeIsNilWhenFine() {
        XCTAssertNil(ScanTextQuality.notice(for: []))
    }
}
