import SwiftData
import UIKit
import XCTest
@testable import LabelReader

final class ProductNamePickerTests: XCTestCase {
    private func line(_ text: String, _ height: Double, _ top: Double) -> SizedTextLine {
        SizedTextLine(text: text, height: height, top: top)
    }

    func testPicksBiggestPrintTopToBottom() {
        let lines = [
            line("Whole grain goodness", 0.03, 0.70),
            line("OAT", 0.12, 0.20),
            line("CRUNCH", 0.11, 0.33),
            line("NET WT 12 OZ (340g)", 0.04, 0.90),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Oat Crunch")
    }

    func testSkipsWeightsCaloriesAndTrademarks() {
        let lines = [
            line("250 Calories", 0.2, 0.1),
            line("Choco Bites®", 0.1, 0.3),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Choco Bites")
    }

    func testKeepsMixedCaseAndCapsLength() {
        let lines = [
            line("Nature's Best", 0.1, 0.1),
            line("Super Extra Long Product Name That Goes On", 0.1, 0.2),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Nature's Best")
    }

    func testNoNameLikeText() {
        XCTAssertNil(ProductNamePicker.pick([]))
        XCTAssertNil(ProductNamePicker.pick([line("12 oz", 0.1, 0.1), line("®", 0.2, 0.2)]))
    }
}

@MainActor
final class ScanViewModelNameTests: XCTestCase {
    private func makeModel(name: String?) -> ScanViewModel {
        let defaults = UserDefaults(suiteName: "ProductNameTests-\(UUID().uuidString)")!
        return ScanViewModel(explainer: MockExplainer(), nameReader: StubProductNameReader(name: name), defaults: defaults)
    }

    func testFrontPhotoNamesTheResultAndRenamesShelfItem() async {
        let model = makeModel(name: "Oat Crunch")
        var renamed: [(String, String, Bool)] = []
        model.onProductName = { renamed.append(($0, $1, $2)) }
        model.labelText = "Ingredients: oats, sugar"
        await model.analyze().value
        XCTAssertNotNil(model.analysis)

        await model.readFrontImage(UIImage()).value
        XCTAssertEqual(model.productName, "Oat Crunch")
        XCTAssertFalse(model.isReadingName)
        XCTAssertEqual(renamed.first?.0, "Ingredients: oats, sugar")
        XCTAssertEqual(renamed.first?.1, "Oat Crunch")
        XCTAssertEqual(renamed.first?.2, false, "read from a photo, not typed")
    }

    func testReadNameNeverReplacesATypedOne() async {
        let model = makeModel(name: "Oat Crunch")
        model.applyName("Granny's oats")
        await model.readFrontImage(UIImage()).value
        XCTAssertEqual(model.productName, "Granny's oats")
        XCTAssertTrue(model.productNameIsTyped)
        XCTAssertNil(model.frontPhotoName)
    }

    func testGarbledReadNameIsRejected() async {
        let model = makeModel(name: "Oriracha sauce 1 L8 25 02)5/)g")
        await model.readFrontImage(UIImage()).value
        XCTAssertNil(model.productName)
        XCTAssertNotNil(model.nameNotice)
    }

    func testTypedNameBeforeTheResultRenamesTheSavedItem() async {
        let model = makeModel(name: nil)
        var renamed: [(String, String, Bool)] = []
        model.onProductName = { renamed.append(($0, $1, $2)) }
        model.applyName("My granola")
        model.labelText = "Ingredients: oats, honey"
        await model.analyze().value
        XCTAssertEqual(renamed.last?.1, "My granola")
        XCTAssertEqual(renamed.last?.2, true)
        XCTAssertEqual(model.resultTitle, "My granola")
    }

    func testResultTitlePrefersTheAnswersSpellingOfTheFrontName() async {
        let model = ScanViewModel(
            explainer: FixedExplainer(analysis: LabelAnalysis(
                headline: "Mostly corn, some to watch", summary: "", verdict: .caution, allergens: [],
                ingredients: [Ingredient(position: 0, name: "Corn")], productName: "Doritos Nacho Cheese")),
            nameReader: StubProductNameReader(name: "Dorites"),
            defaults: UserDefaults(suiteName: "ProductNameTests-\(UUID().uuidString)")!
        )
        model.labelText = "Ingredients: corn"
        await model.analyze().value
        XCTAssertEqual(model.resultTitle, "Doritos Nacho Cheese", "answer's name when there's no front name")
        await model.readFrontImage(UIImage()).value
        XCTAssertEqual(model.productName, "Dorites")
        XCTAssertEqual(model.resultTitle, "Doritos Nacho Cheese", "the answer fixes the photo's spelling")
    }

    func testFrontTextIsSentWithTheRequest() async {
        let recorder = RecordingExplainer()
        let model = ScanViewModel(
            explainer: recorder,
            recognizer: StubLinesRecognizer(pages: [
                ["DORITOS", "Nacho Cheese", "NET WT 9 OZ"],
                ["Ingredients: corn, oil, salt.", "FRITO-LAY, INC. PLANO, TX"],
            ]),
            nameReader: StubProductNameReader(name: "Doritos Nacho Cheese"),
            defaults: UserDefaults(suiteName: "ProductNameTests-\(UUID().uuidString)")!
        )
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        await model.readCapturedImages([image, image]).value
        let request = await recorder.last
        XCTAssertEqual(model.productName, "Doritos Nacho Cheese")
        XCTAssertNotNil(request?.frontText)
        XCTAssertTrue(request?.frontText?.hasPrefix("DORITOS") == true, "front-photo lines come first")
        XCTAssertFalse(request?.labelText.contains("DORITOS") == true)
        XCTAssertFalse(request?.frontText?.contains("corn, oil") == true, "ingredient text isn't repeated")
    }

    func testTypedTextSendsNoFrontText() async {
        let recorder = RecordingExplainer()
        let model = ScanViewModel(explainer: recorder, defaults: UserDefaults(suiteName: "PN-\(UUID().uuidString)")!)
        model.labelText = "Ingredients: oats"
        await model.analyze().value
        let request = await recorder.last
        XCTAssertNil(request?.frontText)
    }

    func testNoNameShowsNoticeAndKeepsOldName() async {
        let model = makeModel(name: nil)
        model.applyName("Typed Name")
        await model.readFrontImage(UIImage()).value
        XCTAssertEqual(model.productName, "Typed Name")
        XCTAssertNotNil(model.nameNotice)
    }

    func testResetForgetsName() {
        let model = makeModel(name: nil)
        model.applyName("Something")
        model.reset()
        XCTAssertNil(model.productName)
    }
}

/// Returns a fixed analysis.
struct FixedExplainer: LabelExplainer {
    var analysis: LabelAnalysis
    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis { analysis }
}

/// Records requests, answers with the mock.
actor RecordingExplainer: LabelExplainer {
    private(set) var requests: [ExplainRequest] = []
    var last: ExplainRequest? { requests.last }
    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis {
        requests.append(request.normalized)
        return try await MockExplainer().explain(request)
    }
}

/// Returns the next page of lines on each call, in order.
final class StubLinesRecognizer: TextRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private var pages: [[String]]
    init(pages: [[String]]) { self.pages = pages }
    func recognizeLines(in image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return pages.isEmpty ? [] : pages.removeFirst()
    }
}

final class ProductNamePickerGarbleTests: XCTestCase {
    private func line(_ text: String, _ height: Double, _ top: Double, confidence: Double = 1, alternatives: [String] = []) -> SizedTextLine {
        SizedTextLine(text: text, height: height, top: top, confidence: confidence, alternatives: alternatives)
    }

    func testRejectsDigitAndSymbolDebris() {
        XCTAssertNil(ProductNamePicker.pick([line("Oriracha sauce 1 L8 25 02)5/)g", 0.1, 0.1)]))
        XCTAssertNil(ProductNamePicker.pick([line("Dorit&s", 0.2, 0.1)]))
        XCTAssertEqual(
            ProductNamePicker.pick([line("Oriracha sauce 1 L8 25 02)5/)g", 0.12, 0.1), line("Sriracha", 0.1, 0.3)]),
            "Sriracha"
        )
    }

    func testDropsNetWeightAndVolumeLines() {
        let lines = [
            line("NET WT 9 1/4 OZ (262.2g)", 0.15, 0.8),
            line("17 FL OZ", 0.15, 0.85),
            line("1 L", 0.15, 0.9),
            line("Prego", 0.12, 0.1),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Prego")
    }

    func testUsesAnAlternativeReadingWhenTheBestOneIsDebris() {
        XCTAssertEqual(ProductNamePicker.pick([line("Dorit&s", 0.2, 0.1, alternatives: ["Doritos"])]), "Doritos")
    }

    func testPrefersConfidentLines() {
        let lines = [
            line("Dorites", 0.2, 0.1, confidence: 0.3),
            line("Nacho Cheese", 0.15, 0.3, confidence: 0.9),
        ]
        XCTAssertEqual(ProductNamePicker.pick(lines), "Nacho Cheese")
        XCTAssertEqual(ProductNamePicker.pick([line("Dorites", 0.2, 0.1, confidence: 0.3)]), "Dorites",
                       "a less sure line is still used when nothing else is left (no guessing a spelling)")
    }

    func testDropsTrailingNoiseWords() {
        XCTAssertEqual(ProductNamePicker.pick([line("White Cieddar Natur Any Flavored", 0.1, 0.1)]), "White Cieddar")
        XCTAssertEqual(ProductNamePicker.pick([line("CORN PUFFS", 0.1, 0.1), line("NATURALLY FLAVORED", 0.1, 0.2)]), "Corn Puffs")
        XCTAssertEqual(ProductNamePicker.pick([line("Häagen-Dazs", 0.2, 0.1)]), "Häagen-Dazs")
    }
}

final class ProductTitleTests: XCTestCase {
    private func analysis(_ headline: String = "Mostly corn, some to watch", productName: String? = nil,
                          ingredients: [String] = ["Corn", "Salt"]) -> LabelAnalysis {
        LabelAnalysis(headline: headline, summary: "", verdict: .okay, allergens: [],
                      ingredients: ingredients.enumerated().map { Ingredient(position: $0.offset, name: $0.element) },
                      productName: productName)
    }

    // MARK: Chain branches

    func testFrontNameWins() {
        let t = ProductTitle.make(frontName: "Prego", analysis: analysis(productName: "Campbell's Alfredo"), labelText: "")
        XCTAssertEqual(t, ProductTitle(name: "Prego", source: .front))
    }

    func testAnswerFixesTheFrontNamesSpelling() {
        let t = ProductTitle.make(frontName: "Dorites", analysis: analysis(productName: "Doritos Nacho Cheese"), labelText: "")
        XCTAssertEqual(t, ProductTitle(name: "Doritos Nacho Cheese", source: .answer))
    }

    func testGarbledFrontNameFallsToTheAnswer() {
        let t = ProductTitle.make(frontName: "Oriracha sauce 1 L8 25 02)5/)g",
                                  analysis: analysis(productName: "Trader Joe's Sriracha Sauce"), labelText: "")
        XCTAssertEqual(t, ProductTitle(name: "Trader Joe's Sriracha Sauce", source: .answer))
    }

    func testVerdictLikeAnswerNameFallsToTheMakerLine() {
        let text = "Ingredients: corn, oil. Dist. & Sold Exclusively By: Trader Joe's, Monrovia, CA 91016"
        let t = ProductTitle.make(frontName: nil, analysis: analysis(productName: "Mostly corn, some to watch"), labelText: text)
        XCTAssertEqual(t, ProductTitle(name: "Trader Joe's product", source: .maker))
    }

    func testMakerLines() {
        XCTAssertEqual(ProductTitle.makerBrand(in: "*PROCESSING AID DIST. & SOLD EXCLUSIVELY BY: TRADER JOE'S MONROVIA, CA 910"), "Trader Joe's")
        XCTAssertEqual(ProductTitle.makerBrand(in: "CONTAINS MILK INGREDIENTS FRITO-LAY, INC. PLANO, TX 75024"), "Frito-Lay")
        XCTAssertEqual(ProductTitle.makerBrand(in: "BUTED BY: CAMPBELL SOUP COMPANY, CAMDEN, NJ"), "Campbell Soup")
        XCTAssertEqual(ProductTitle.makerBrand(in: "Manufactured for: Acme Snacks LLC, Austin, TX"), "Acme Snacks")
        XCTAssertEqual(ProductTitle.makerBrand(in: "WHOLE FOODS Old-Fashioned ROLLED OATS"), "Whole Foods")
        XCTAssertEqual(ProductTitle.makerBrand(in: "QUAKER. -ESTS 1877,"), "Quaker")
        XCTAssertNil(ProductTitle.makerBrand(in: "Ingredients: water, sugar, salt. Contains: milk."))
        XCTAssertNil(ProductTitle.makerBrand(in: ""))
    }

    func testUnnamedWithAndWithoutDate() {
        let none = ProductTitle.make(frontName: nil, analysis: analysis(), labelText: "Ingredients: corn, salt")
        XCTAssertEqual(none, ProductTitle(name: "Unnamed product", source: .unnamed))
        let date = Date(timeIntervalSince1970: 1_762_500_000)
        let dated = ProductTitle.make(frontName: nil, analysis: analysis(), labelText: "corn", date: date)
        XCTAssertEqual(dated.name, "Unnamed product, \(ProductTitle.shortDate(date))")
        XCTAssertLessThanOrEqual(dated.name.count, ProductTitle.maxLength)
    }

    func testNeverTheHeadlineOrIngredientText() {
        let a = analysis("Doritos", productName: "Doritos")
        XCTAssertEqual(ProductTitle.make(frontName: "Doritos", analysis: a, labelText: "").source, .unnamed)
        let label = "Ingredients: corn, vegetable oil, salt, tomato powder, buttermilk"
        XCTAssertNil(ProductTitle.usableName("Ingredients: corn, vegetable oil", labelText: label))
        XCTAssertNil(ProductTitle.usableName("corn, vegetable oil, salt, tomato powder"))
        XCTAssertNil(ProductTitle.usableName("corn vegetable oil salt tomato powder buttermilk", labelText: label))
    }

    func testOtherTextIsSearchedForAMakerLine() {
        let t = ProductTitle.make(frontName: nil, analysis: analysis(), labelText: "Ingredients: corn",
                                  otherText: "FRITO-LAY, INC. PLANO, TX")
        XCTAssertEqual(t.name, "Frito-Lay product")
    }

    func testLongNamesAreCutBetweenWords() {
        let name = ProductTitle.usableName("Quaker Simply Granola Oats Honey Raisins and Almonds")!
        XCTAssertLessThanOrEqual(name.count, 40)
        XCTAssertEqual(name, "Quaker Simply Granola Oats Honey Raisins")
        XCTAssertEqual(ProductTitle.fit("Trader Joe's White Cheddar Corn Puffs & More"), "Trader Joe's White Cheddar Corn Puffs")
    }

    func testShoutedNamesAreTitleCased() {
        XCTAssertEqual(ProductTitle.usableName("TRADER JOE'S"), "Trader Joe's")
        XCTAssertEqual(ProductTitle.usableName("Häagen-Dazs®"), "Häagen-Dazs")
        XCTAssertEqual(ProductTitle.usableName("M&M's"), "M&M's")
        XCTAssertEqual(ProductTitle.usableName("Ben & Jerry's"), "Ben & Jerry's")
        XCTAssertEqual(ProductTitle.usableName("7UP"), "7UP")
        XCTAssertNil(ProductTitle.usableName("Naturally Flavored"))
    }

    // MARK: Real scans

    struct RealScan: Decodable {
        var savedName: String
        var labelText: String
        var headline: String
    }

    static func realScans() throws -> [RealScan] {
        let url = Bundle(for: ProductTitleTests.self).url(forResource: "real-scans", withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/real-scans.json")
        return try JSONDecoder().decode([RealScan].self, from: Data(contentsOf: url))
    }

    /// The title each real scan gets from the on-device chain with the built-in mock answer. When the saved name
    /// differs from the headline, it came from a front photo, so it's used as the front name.
    func testRealScansGetProductTitles() async throws {
        let scans = try Self.realScans()
        XCTAssertEqual(scans.count, 13)
        let date = Date(timeIntervalSince1970: 1_762_500_000)
        var titles: [String] = []
        for scan in scans {
            let answer = try await MockExplainer().explain(ExplainRequest(labelText: scan.labelText, level: .simple))
            let front = scan.savedName == scan.headline ? nil : scan.savedName
            let title = ProductTitle.make(frontName: front, analysis: answer, labelText: scan.labelText, date: date)
            titles.append(title.name)
            XCTAssertNotEqual(title.name, scan.headline)
            XCTAssertNotEqual(title.name, answer.headline)
            XCTAssertFalse(title.name.lowercased().hasPrefix("mostly"), title.name)
            XCTAssertFalse(title.name.lowercased().hasPrefix("simple stuff"), title.name)
            XCTAssertLessThanOrEqual(title.name.count, ProductTitle.maxLength, title.name)
            if title.name.count > 12 {
                XCTAssertFalse(ProductTitle.fold(scan.labelText).contains(ProductTitle.fold(title.name)),
                               "not the scan text: \(title.name)")
            }
            XCTAssertLessThanOrEqual(answer.headline.count, 50, "mock headlines stay short: \(answer.headline)")
        }
        let unnamed = "Unnamed product, \(ProductTitle.shortDate(date))"
        XCTAssertEqual(titles, [
            unnamed,            // creatine: nothing names it
            "Whole Foods",      // WHOLE FOODS Old-Fashioned ROLLED OATS
            "Trader Joe's",     // garbled front name rejected; Dist. & Sold By: Trader Joe's
            "Häagen-Dazs",
            unnamed,            // Alfredo sauce, first scan: no maker line read
            "Prego",
            "Frito-Lay",
            "Dorites",          // front photo; the real explainer can fix the spelling
            "Trader Joe's",
            "White Cieddar",    // "Natur Any Flavored" dropped
            "Frito-Lay",        // "Dorit&s" rejected
            "Quaker",
            "Quaker",
        ], titles.joined(separator: " | "))
    }

    // MARK: Decoding

    func testDecodesWithAndWithoutProductName() throws {
        let base = #""headline":"Mostly oats","summary":"S.","verdict":"good","allergens":[],"ingredients":[{"name":"Oats"}]"#
        XCTAssertNil(try LabelAnalysisDecoder.decode("{\(base)}").productName, "older answers and saved scans")
        XCTAssertEqual(try LabelAnalysisDecoder.decode(#"{"productName":"  Doritos® ","# + base + "}").productName, "Doritos")
        XCTAssertNil(try LabelAnalysisDecoder.decode(#"{"productName":"   ","# + base + "}").productName)
        XCTAssertNil(try LabelAnalysisDecoder.decode(#"{"productName":42,"# + base + "}").productName)
        XCTAssertNil(try LabelAnalysisDecoder.decode(#"{"productName":null,"# + base + "}").productName)

        let named = analysis(productName: "Doritos")
        let roundTrip = try JSONDecoder().decode(LabelAnalysis.self, from: LabelAnalysisDecoder.encode(named))
        XCTAssertEqual(roundTrip, named)
        let unnamed = String(decoding: try LabelAnalysisDecoder.encode(analysis()), as: UTF8.self)
        XCTAssertFalse(unnamed.contains("productName"), "nil is left out, so the stored JSON stays as it was")
    }

    func testUsableProductNameRejectsVerdicts() {
        XCTAssertEqual(analysis(productName: "Doritos").usableProductName, "Doritos")
        XCTAssertNil(analysis(productName: "Mostly corn, some to watch").usableProductName)
        XCTAssertNil(analysis(productName: nil).usableProductName)
    }

    // MARK: Request

    func testFrontTextIsTrimmedAndCapped() {
        XCTAssertNil(ExplainRequest(labelText: "a", frontText: "  \n ").normalized.frontText)
        let long = Array(repeating: String(repeating: "x", count: 99), count: 30).joined(separator: "\n")
        let capped = ExplainRequest(labelText: "a", frontText: long).normalized.frontText!
        XCTAssertLessThanOrEqual(capped.count, ExplainRequest.maxFrontTextLength)
        XCTAssertTrue(capped.hasSuffix("x"), "cut at a line break")
    }

    func testFrontTextFromPages() {
        let text = FrontText.make(pages: [
            (["Ingredients: corn, oil, salt.", "FRITO-LAY, INC. PLANO, TX"], false),
            (["DORITOS", "Nacho Cheese"], true),
        ], labelText: "Ingredients: corn, oil, salt.")
        XCTAssertEqual(text, "DORITOS\nNacho Cheese\nFRITO-LAY, INC. PLANO, TX")
        XCTAssertNil(FrontText.make(pages: [(["Ingredients: corn."], false)], labelText: "Ingredients: corn."))
    }

    func testMockNamesTheProductFromTheText() async throws {
        let answer = try await MockExplainer().explain(ExplainRequest(
            labelText: "Ingredients: corn, salt.", level: .simple, frontText: "DORITOS NACHO CHEESE\nNET WT 9 OZ"))
        XCTAssertEqual(answer.productName, "Doritos Nacho Cheese")
        let none = try await MockExplainer().explain(ExplainRequest(labelText: "Ingredients: corn, salt.", level: .simple))
        XCTAssertNil(none.productName)
    }
}

@MainActor
final class ShelfTitleTests: XCTestCase {
    private var container: ModelContainer!
    private var store: ShelfStore!

    override func setUp() async throws {
        container = try ShelfStore.makeContainer(inMemory: true)
        store = ShelfStore(context: container.mainContext)
    }

    override func tearDown() async throws {
        store = nil
        container = nil
    }

    private func analysis(_ headline: String = "Mostly corn, some to watch", productName: String? = nil) -> LabelAnalysis {
        LabelAnalysis(headline: headline, summary: "S.", verdict: .okay, allergens: [],
                      ingredients: [Ingredient(position: 0, name: "Corn")], productName: productName)
    }

    func testAutoSaveUsesTheChainNotTheHeadline() throws {
        let label = "Ingredients: corn. FRITO-LAY, INC. PLANO, TX"
        XCTAssertEqual(try store.autoSave(labelText: label, analysis: analysis()).name, "Frito-Lay product")
        XCTAssertEqual(try store.autoSave(labelText: "b", analysis: analysis(productName: "Doritos")).name, "Doritos")
        let front = try store.autoSave(labelText: "c", analysis: analysis(productName: "Tostitos"), frontName: "Prego")
        XCTAssertEqual(front.name, "Prego")
        XCTAssertEqual(front.nameSource, .front)
        let other = try store.autoSave(labelText: "d", analysis: analysis(), otherText: "Dist. by: Trader Joe's, Monrovia")
        XCTAssertEqual(other.name, "Trader Joe's product")
    }

    func testTypedNameIsNeverReplacedByARescanOrAPhoto() throws {
        let scan = try store.autoSave(labelText: "Ingredients: corn", analysis: analysis())
        try store.rename(scan, to: "Snack drawer chips")
        try store.autoSave(labelText: "Ingredients: corn", analysis: analysis(productName: "Doritos"), frontName: "Doritos")
        try store.replace(scan, labelText: "Ingredients: corn", analysis: analysis(productName: "Doritos"))
        try store.applyFrontName(scan, "Doritos")
        XCTAssertEqual(scan.name, "Snack drawer chips")
        XCTAssertEqual(scan.nameSource, .user)
    }

    func testAutomaticNameImprovesButNeverGetsWorse() throws {
        let scan = try store.autoSave(labelText: "Ingredients: corn", analysis: analysis())
        XCTAssertEqual(scan.nameSource, .unnamed)
        try store.replace(scan, labelText: "Ingredients: corn", analysis: analysis(productName: "Doritos"))
        XCTAssertEqual(scan.name, "Doritos")
        try store.applyFrontName(scan, "Doritos Cool Ranch")
        XCTAssertEqual(scan.name, "Doritos Cool Ranch")
        try store.replace(scan, labelText: "Ingredients: corn", analysis: analysis())
        XCTAssertEqual(scan.name, "Doritos Cool Ranch", "an unnamed rescan doesn't undo a real name")
        try store.applyFrontName(scan, "Dorit&s")
        XCTAssertEqual(scan.name, "Doritos Cool Ranch", "garbled photo names are ignored")
    }

    func testOldDefaultNamesAreRetitledOnceAndTypedNamesStay() throws {
        let date = Date(timeIntervalSince1970: 1_762_500_000)
        // Saved the old way: name == headline, no source.
        let old = try SavedScan(name: "Mostly corn, some to watch", labelText: "Ingredients: corn. FRITO-LAY, INC.",
                                analysis: analysis(), scannedAt: date)
        let typed = try SavedScan(name: "Movie night", labelText: "Ingredients: corn. FRITO-LAY, INC.",
                                  analysis: analysis(), scannedAt: date)
        let noMaker = try SavedScan(name: "Mostly corn, some to watch", labelText: "Ingredients: corn",
                                    analysis: analysis(), scannedAt: date)
        let close = try SavedScan(name: "mostly corn, some to watch", labelText: "x", analysis: analysis(), scannedAt: date)
        [old, typed, noMaker, close].forEach(container.mainContext.insert)
        try container.mainContext.save()

        XCTAssertEqual(try store.retitleOldDefaults(), 3)
        XCTAssertEqual(old.name, "Frito-Lay product")
        XCTAssertEqual(old.nameSource, .maker)
        XCTAssertEqual(noMaker.name, "Unnamed product, \(ProductTitle.shortDate(date))")
        XCTAssertEqual(typed.name, "Movie night")
        XCTAssertNil(typed.nameSource)
        XCTAssertEqual(close.name, "Unnamed product, \(ProductTitle.shortDate(date))", "a verdict sentence is never a title")
        XCTAssertEqual(try store.retitleOldDefaults(), 0, "once")

        // An older item with a typed name is treated as typed: rescans don't replace it.
        try store.replace(typed, labelText: typed.labelText, analysis: analysis(productName: "Doritos"))
        XCTAssertEqual(typed.name, "Movie night")
    }

    func testOldGarbledPhotoNamesAreCleanedOnce() throws {
        let date = Date(timeIntervalSince1970: 1_762_500_000)
        // Saved before the quality check: names read from front photos, no source.
        let debris = try SavedScan(name: "Oriracha sauce 1 L8 25 02)5/)g",
                                   labelText: "Ingredients: chili. Dist. & Sold Exclusively By: Trader Joe's",
                                   analysis: analysis(), scannedAt: date)
        let symbol = try SavedScan(name: "Dorit&s", labelText: "Ingredients: corn. FRITO-LAY, INC.",
                                   analysis: analysis(), scannedAt: date)
        let noisy = try SavedScan(name: "White Cieddar Natur Any Flavored", labelText: "Ingredients: cornmeal",
                                  analysis: analysis(), scannedAt: date)
        let fine = try SavedScan(name: "Häagen-Dazs", labelText: "Ingredients: cream", analysis: analysis(), scannedAt: date)
        [debris, symbol, noisy, fine].forEach(container.mainContext.insert)
        try container.mainContext.save()

        XCTAssertEqual(try store.retitleOldDefaults(), 3)
        XCTAssertEqual(debris.name, "Trader Joe's product")
        XCTAssertEqual(symbol.name, "Frito-Lay product")
        XCTAssertEqual(noisy.name, "White Cieddar")
        XCTAssertEqual(fine.name, "Häagen-Dazs")
        XCTAssertNil(fine.nameSource, "a clean old name is left as it was")
        XCTAssertEqual(try store.retitleOldDefaults(), 0, "once")
    }
}
