import XCTest
@testable import LabelReader

final class SimpleTermsTests: XCTestCase {
    func testEverydayNamesForCommonAdditives() {
        let cases: [(String, String)] = [
            ("Red 40", "Food dye"),
            ("Yellow 5 Lake", "Food dye"),
            ("Caramel Color", "Food dye"),
            ("Natural Flavors", "Flavoring"),
            ("Artificial Flavor", "Flavoring"),
            ("Sodium Benzoate", "Preservative"),
            ("TBHQ", "Preservative"),
            ("Soy Lecithin", "Keeps it smooth"),
            ("Mono- and Diglycerides", "Keeps it smooth"),
            ("Xanthan Gum", "Thickener"),
            ("Modified Corn Starch", "Thickener"),
            ("High Fructose Corn Syrup", "Sugar"),
            ("Sucralose", "No-sugar sweetener"),
            ("Monosodium Glutamate", "Flavor booster"),
            ("Ascorbic Acid (Vitamin C)", "Added vitamin"),
            ("Citric Acid", "Sour taste"),
            ("Maltodextrin", "Starch filler"),
            ("Sodium Bicarbonate", "Rising agent"),
            ("Palm Oil", "Fat / oil"),
        ]
        for (name, expected) in cases {
            XCTAssertEqual(SimpleTerms.everyday(name: name), expected, name)
        }
    }

    func testShortKeywordsMatchWholeWordsOnly() {
        XCTAssertNil(SimpleTerms.everyday(name: "Boiled peanuts"), "oil inside boiled is not oil")
        XCTAssertNil(SimpleTerms.everyday(name: "Peanuts"))
    }

    func testDescriptorIsTheFallback() {
        XCTAssertEqual(SimpleTerms.everyday(name: "E211", descriptor: "preservative"), "Preservative")
    }
}

final class IngredientDisplayTests: XCTestCase {
    private let red = Ingredient(position: 0, name: "Red 40", simpleName: "Food dye", descriptor: "synthetic color")

    func testLevelsPickTitleAndSubtitle() {
        XCTAssertEqual(red.display(at: .simplest).title, "Food dye")
        XCTAssertNil(red.display(at: .simplest).subtitle)
        XCTAssertEqual(red.display(at: .simple).title, "Food dye")
        XCTAssertEqual(red.display(at: .simple).subtitle, "Red 40")
        XCTAssertEqual(red.display(at: .detailed).title, "Red 40")
        XCTAssertEqual(red.display(at: .detailed).subtitle, "synthetic color")
    }

    func testMissingSimpleNameIsGuessedAndPlainFoodsDontRepeat() {
        let flavor = Ingredient(position: 0, name: "Natural Flavors")
        XCTAssertEqual(flavor.display(at: .simple).title, "Flavoring")
        let salt = Ingredient(position: 1, name: "Salt")
        XCTAssertEqual(salt.display(at: .simple).title, "Salt")
        XCTAssertNil(salt.display(at: .simple).subtitle, "No 'Salt / Salt'")
    }

    func testDecodesSimpleNameAndToleratesItMissing() throws {
        let json = #"{"name":"Red 40","simpleName":" Food dye ","needIt":false,"flag":"note"}"#
        let decoded = try JSONDecoder().decode(Ingredient.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.simpleName, "Food dye")
        let old = try JSONDecoder().decode(Ingredient.self, from: Data(#"{"name":"Salt"}"#.utf8))
        XCTAssertEqual(old.simpleName, "")
    }

    func testLevelSettingAndRequestBody() throws {
        let defaults = UserDefaults(suiteName: "SimpleLevel-\(UUID().uuidString)")!
        XCTAssertEqual(SimpleLevel.current(defaults), .simple)
        defaults.set("detailed", forKey: SimpleLevel.defaultsKey)
        XCTAssertEqual(SimpleLevel.current(defaults), .detailed)

        let explainer = ClaudeProxyExplainer(baseURL: URL(string: "https://proxy.test")!)
        let request = try explainer.makeURLRequest(
            ExplainRequest(labelText: "Ingredients: salt", avoiding: [], level: .simplest), strict: false)
        let body = try JSONDecoder().decode(ClaudeProxyExplainer.Body.self, from: request.httpBody!)
        XCTAssertEqual(body.level, "simplest")
    }
}

final class NeedLevelTests: XCTestCase {
    private func decode(_ json: String) throws -> Ingredient {
        try JSONDecoder().decode(Ingredient.self, from: Data(json.utf8))
    }

    func testThreeLevelsDecodeAndNeedWinsOverLegacy() throws {
        XCTAssertEqual(try decode(#"{"name":"Oats","need":"need"}"#).need, .need)
        XCTAssertEqual(try decode(#"{"name":"Salt","need":"OKAY","needIt":false}"#).need, .okay)
        XCTAssertEqual(try decode(#"{"name":"Red 40","need":"skip"}"#).need, .skip)
    }

    func testLegacyAndUnknown() throws {
        XCTAssertEqual(try decode(#"{"name":"A","needIt":true}"#).need, .need)
        XCTAssertEqual(try decode(#"{"name":"B","needIt":"no"}"#).need, .skip)
        XCTAssertEqual(try decode(#"{"name":"C"}"#).need, .okay, "unknown is the middle, not a guessed need")
        XCTAssertEqual(try decode(#"{"name":"D","need":"whatever"}"#).need, .okay)
    }

    func testNeedItIsTrueUnlessSkip() {
        XCTAssertTrue(Ingredient(position: 0, name: "x", need: .okay).needIt)
        XCTAssertFalse(Ingredient(position: 0, name: "x", need: .skip).needIt)
        XCTAssertEqual(Ingredient(position: 0, name: "x", needIt: false).need, .skip)
    }

    func testRoundTripKeepsLevel() throws {
        let data = try JSONEncoder().encode(Ingredient(position: 2, name: "Salt", need: .okay))
        let back = try JSONDecoder().decode(Ingredient.self, from: data)
        XCTAssertEqual(back.need, .okay)
        XCTAssertEqual(back.position, 2)
    }

    func testMockUsesMiddleForUnknownAndHelpers() {
        XCTAssertEqual(MockFixtures.generic(position: 0, name: "mystery").need, .okay)
        XCTAssertEqual(MockFixtures.match("salt")?.card(position: 0, name: "salt").need, .okay)
        XCTAssertEqual(MockFixtures.match("red 40")?.card(position: 0, name: "red 40").need, .skip)
        XCTAssertEqual(MockFixtures.match("oats")?.card(position: 0, name: "oats").need, .need)
    }
}
