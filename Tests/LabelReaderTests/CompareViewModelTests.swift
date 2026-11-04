import XCTest
@testable import LabelReader

@MainActor
final class CompareViewModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        suiteName = "CompareViewModelTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func makeModel(firstLabel: String, avoiding: [String] = []) -> CompareViewModel {
        let first = MockExplainer.analysis(for: MockExplainer.splitIngredients(firstLabel), avoiding: avoiding)
        let second = ScanViewModel(explainer: MockExplainer(), defaults: defaults)
        return CompareViewModel(first: first, avoiding: avoiding, second: second)
    }

    func testNoResultUntilSecondProductIsExplained() {
        let model = makeModel(firstLabel: "water, sugar, red 40")
        XCTAssertFalse(model.hasSecond)
        XCTAssertNil(model.result)
    }

    func testExplainSecondThenCompare() async throws {
        // First: red 40 → watch → caution. Second: oats, salt → good.
        let model = makeModel(firstLabel: "water, sugar, red 40")
        model.second.labelText = "Ingredients: oats, salt"
        await model.second.analyze().value

        let result = try XCTUnwrap(model.result)
        XCTAssertEqual(result.winner, .second)
        XCTAssertEqual(result.answer, "Better pick: Second product")
        XCTAssertEqual(result.rule, .verdict)
    }

    func testNamesAndPricesFeedTheEngine() async {
        let model = makeModel(firstLabel: "oats, salt")
        model.second.labelText = "oats, salt"
        await model.second.analyze().value
        model.firstName = "Store brand"
        model.secondName = "Fancy brand"
        model.firstPrice = PriceInput(priceText: "3,00", sizeText: "500", unit: .g)
        model.secondPrice = PriceInput(priceText: "4.20", sizeText: "0.5", unit: .kg)

        let result = model.result
        XCTAssertEqual(result?.answer, "Better pick: Store brand")
        XCTAssertEqual(result?.reasons, ["Same stuff, cheaper"])
        XCTAssertEqual(
            result?.price,
            .differs(pricier: .second, percentMore: 40, unitLabel: "per 100 g", verdict: .notWorthIt,
                     why: "Same stuff, 40% more per 100 g.")
        )
    }

    func testAvoidListGoesToSecondRequestWithoutTouchingScanDefaults() async {
        let scanTabAvoiding = UserDefaults.standard.string(forKey: ScanViewModel.avoidingDefaultsKey)
        let model = makeModel(firstLabel: "oats, salt", avoiding: ["peanuts"])
        XCTAssertEqual(model.second.avoiding, ["peanuts"])
        XCTAssertEqual(UserDefaults.standard.string(forKey: ScanViewModel.avoidingDefaultsKey), scanTabAvoiding)
        model.second.labelText = "peanuts, salt"
        await model.second.analyze().value
        XCTAssertEqual(model.result?.winner, .first)
        XCTAssertEqual(model.result?.reasons, ["No peanuts (you're avoiding)"])
    }

    func testChangeSecondGoesBackToInputAndKeepsText() async {
        let model = makeModel(firstLabel: "oats")
        model.second.labelText = "sugar"
        await model.second.analyze().value
        XCTAssertTrue(model.hasSecond)
        model.changeSecond()
        XCTAssertFalse(model.hasSecond)
        XCTAssertNil(model.result)
        XCTAssertEqual(model.second.labelText, "sugar")
    }

    func testSecondAnalysisGivenUpFront() {
        let first = MockExplainer.analysis(for: ["sugar"], avoiding: [])
        let other = MockExplainer.analysis(for: ["oats"], avoiding: [])
        let model = CompareViewModel(first: first, secondAnalysis: other, avoiding: [], explainer: MockExplainer())
        XCTAssertEqual(model.result?.winner, .second)
    }

    // MARK: - Price input

    func testPriceInputParsing() {
        XCTAssertEqual(PriceInput(priceText: "3.50", sizeText: "250", unit: .g).price,
                       ProductPrice(price: 3.5, size: 250, unit: .g))
        XCTAssertEqual(PriceInput(priceText: "$3,50", sizeText: " 1 ", unit: .l).price,
                       ProductPrice(price: 3.5, size: 1, unit: .l))
        XCTAssertNil(PriceInput(priceText: "", sizeText: "250").price)
        XCTAssertNil(PriceInput(priceText: "2", sizeText: "").price)
        XCTAssertNil(PriceInput(priceText: "0", sizeText: "250").price)
        XCTAssertNil(PriceInput(priceText: "-2", sizeText: "250").price)
        XCTAssertNil(PriceInput(priceText: "abc", sizeText: "250").price)
        XCTAssertTrue(PriceInput().isEmpty)
        XCTAssertFalse(PriceInput(priceText: "2").isEmpty)
    }
}
