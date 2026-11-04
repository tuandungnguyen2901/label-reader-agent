import XCTest
@testable import LabelReader

final class MockExplainerTests: XCTestCase {
    private let mock = MockExplainer()

    func testSplitsInLabelOrderAndKeepsBracketedSubIngredients() {
        let names = MockExplainer.splitIngredients(
            "INGREDIENTS: Whole grain oats, sugar, chocolate (cocoa, sugar; soy lecithin), salt.\nContains: soy."
        )
        XCTAssertEqual(names, ["Whole grain oats", "sugar", "chocolate (cocoa, sugar; soy lecithin)", "salt"])
    }

    func testIsDeterministic() async throws {
        let request = ExplainRequest(labelText: "oats, sugar, BHT", avoiding: ["low sugar"])
        let a = try await mock.explain(request)
        let b = try await mock.explain(request)
        XCTAssertEqual(a, b)
    }

    func testFillsEveryFieldFromFixtures() async throws {
        let result = try await mock.explain(ExplainRequest(labelText: "Ingredients: oats, sugar, BHT"))
        XCTAssertEqual(result.ingredients.map(\.name), ["oats", "sugar", "BHT"])
        XCTAssertEqual(result.ingredients.map(\.position), [0, 1, 2])
        XCTAssertEqual(result.ingredients.map(\.flag), [.ok, .note, .watch])
        XCTAssertEqual(result.verdict, .caution)
        XCTAssertFalse(result.headline.isEmpty)
        XCTAssertEqual(result.summary.split(separator: ".").count, 2, "two sentences")
        for card in result.ingredients {
            XCTAssertFalse(card.descriptor.isEmpty)
            XCTAssertLessThanOrEqual(card.whatItDoes.split(separator: " ").count, 10)
            XCTAssertLessThanOrEqual(card.inYourBody.split(separator: " ").count, 16)
            XCTAssertLessThanOrEqual(card.needItWhy.split(separator: " ").count, 8)
            if card.flag != .ok { XCTAssertNotNil(card.flagNote) }
        }
    }

    func testVerdicts() async throws {
        let good = try await mock.explain(ExplainRequest(labelText: "oats, salt"))
        XCTAssertEqual(good.verdict, .good)
        let okay = try await mock.explain(ExplainRequest(labelText: "oats, sugar"))
        XCTAssertEqual(okay.verdict, .okay)
    }

    func testAllergensAreCollectedOnce() async throws {
        let result = try await mock.explain(ExplainRequest(labelText: "peanuts, milk, whey, wheat flour, rice flour"))
        XCTAssertEqual(result.allergens, ["peanuts", "milk", "wheat"])
    }

    func testAvoidListFlagsMatchingIngredients() async throws {
        let result = try await mock.explain(ExplainRequest(
            labelText: "oats, peanuts, milk, sugar",
            avoiding: ["peanut allergy", "vegan", "low sugar"]
        ))
        XCTAssertEqual(result.ingredients.map(\.flag), [.ok, .watch, .watch, .watch])
        XCTAssertEqual(result.ingredients[1].flagNote, "You said you're avoiding this.")
        XCTAssertEqual(result.verdict, .caution)
    }

    func testUnknownIngredientGetsHonestGenericCard() async throws {
        let result = try await mock.explain(ExplainRequest(labelText: "xanthan gum"))
        let card = try XCTUnwrap(result.ingredients.first)
        XCTAssertEqual(card.inYourBody, "Nothing you'll notice.")
        XCTAssertEqual(card.flag, .ok)
    }

    func testEmptyTextThrows() async {
        for text in ["", "   ", "Ingredients: ."] {
            do {
                _ = try await mock.explain(ExplainRequest(labelText: text))
                XCTFail("Expected emptyLabel for \(text.debugDescription)")
            } catch {
                XCTAssertEqual(error as? ExplainerError, .emptyLabel)
            }
        }
    }

    func testConfiguredFailure() async {
        do {
            _ = try await MockExplainer(failure: .offline).explain(ExplainRequest(labelText: "oats"))
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? ExplainerError, .offline)
        }
    }

    func testResultSurvivesJSONRoundTrip() async throws {
        let result = try await mock.explain(ExplainRequest(labelText: "oats, sugar, red 40, sodium nitrite"))
        let decoded = try LabelAnalysisDecoder.decode(try LabelAnalysisDecoder.encode(result))
        XCTAssertEqual(decoded, result)
    }
}
