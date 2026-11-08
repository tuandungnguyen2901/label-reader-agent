import XCTest
@testable import LabelReader

/// The one plain line on an ingredient card's face: `Ingredient.plainLine(at:)` and where it comes from.
final class PlainLineTests: XCTestCase {
    // MARK: Decoding

    func testPlainDecodesTrimmedAndRoundTrips() throws {
        let json = #"{"name":"Maltodextrin","plain":"  A starch powder that thickens it ","need":"okay"}"#
        let ingredient = try JSONDecoder().decode(Ingredient.self, from: Data(json.utf8))
        XCTAssertEqual(ingredient.plain, "A starch powder that thickens it")
        let again = try JSONDecoder().decode(Ingredient.self, from: JSONEncoder().encode(ingredient))
        XCTAssertEqual(again, ingredient)
    }

    func testMissingOrWrongTypePlainIsEmptyAndNeverFailsTheCard() throws {
        let missing = try JSONDecoder().decode(Ingredient.self, from: Data(#"{"name":"Salt"}"#.utf8))
        XCTAssertEqual(missing.plain, "")
        let number = try JSONDecoder().decode(Ingredient.self, from: Data(#"{"name":"Salt","plain":42}"#.utf8))
        XCTAssertEqual(number.plain, "")
        let null = try JSONDecoder().decode(Ingredient.self, from: Data(#"{"name":"Salt","plain":null}"#.utf8))
        XCTAssertEqual(null.plain, "")
    }

    func testSavedScanWithoutPlainStillDecodesInAnAnalysis() throws {
        let json = #"{"headline":"Snack","summary":"","verdict":"okay","allergens":[],"ingredients":[{"name":"Red 40","descriptor":"color","whatItDoes":"Adds bright color"}]}"#
        let analysis = try LabelAnalysisDecoder.decode(json)
        XCTAssertEqual(analysis.ingredients.first?.plain, "")
        XCTAssertEqual(analysis.ingredients.first?.plainLine(at: .simple), "Food dye, adds bright color")
    }

    // MARK: 1. The explainer's sentence

    func testExplainerSentenceWinsAtEveryLevel() {
        let malto = Ingredient(position: 0, name: "Maltodextrin", plain: "A starch powder that thickens it.",
                               descriptor: "starch", whatItDoes: "Thickens and adds body")
        for level in SimpleLevel.allCases {
            XCTAssertEqual(malto.plainLine(at: level), "A starch powder that thickens it", "\(level)")
        }
    }

    func testExplainerSentenceThatOnlyRepeatsTheNameIsIgnored() {
        let salt = Ingredient(position: 0, name: "Salt", plain: "salt.", whatItDoes: "Brings out flavor")
        XCTAssertEqual(salt.plainLine(at: .simple), "Brings out flavor")
    }

    func testSimplestCutsALongSentenceToItsFirstClause() {
        let syrup = Ingredient(position: 0, name: "Corn syrup",
                               plain: "A sugar syrup made from corn; sweetens it and keeps it soft")
        XCTAssertEqual(syrup.plainLine(at: .simplest), "A sugar syrup made from corn")
        XCTAssertEqual(syrup.plainLine(at: .simple), "A sugar syrup made from corn; sweetens it and keeps it soft")
    }

    func testSimplestCutsBetweenWordsWhenThereIsNoShortClause() {
        let item = Ingredient(position: 0, name: "Thing", plain: "Helps the dough rise and stay soft and light for days")
        XCTAssertEqual(item.plainLine(at: .simplest), "Helps the dough rise and stay soft", "no dangling 'and'")
    }

    // MARK: 2. Composed on device

    func testComposedFromEverydayNameAndWhatItDoes() {
        let malto = Ingredient(position: 0, name: "Maltodextrin", descriptor: "starch", whatItDoes: "Thickens it.")
        XCTAssertEqual(malto.plainLine(at: .simple), "Starch filler, thickens it")
        XCTAssertEqual(malto.plainLine(at: .simplest), "Starch filler, thickens it")
    }

    func testDetailedLeadsWithTheDescriptor() {
        let lecithin = Ingredient(position: 0, name: "Soy lecithin", simpleName: "Keeps it smooth",
                                  descriptor: "emulsifier from soy", whatItDoes: "Keeps oil and water mixed")
        XCTAssertEqual(lecithin.plainLine(at: .detailed), "Emulsifier from soy, keeps oil and water mixed")
        XCTAssertEqual(lecithin.plainLine(at: .simple), "Keeps it smooth, keeps oil and water mixed")
    }

    func testDescriptorIsTheHeadWhenTheEverydayNameIsTheName() {
        let sugar = Ingredient(position: 0, name: "Sugar", descriptor: "sweetener", whatItDoes: "Makes it sweet")
        XCTAssertEqual(sugar.plainLine(at: .simple), "Sweetener, makes it sweet")
    }

    func testNoHeadMeansJustWhatItDoes() {
        let quinoa = Ingredient(position: 0, name: "Quinoa", whatItDoes: "adds protein and crunch")
        XCTAssertEqual(quinoa.plainLine(at: .simple), "Adds protein and crunch")
        XCTAssertEqual(quinoa.plainLine(at: .detailed), "Adds protein and crunch")
    }

    func testHeadIsDroppedWhenTheSentenceAlreadyStartsWithIt() {
        let gum = Ingredient(position: 0, name: "Xanthan gum", descriptor: "thickener",
                             whatItDoes: "Thickener for sauces")
        XCTAssertEqual(gum.plainLine(at: .detailed), "Thickener for sauces")
    }

    func testAcronymsKeepTheirCapitals() {
        let item = Ingredient(position: 0, name: "Mixed tocopherols", descriptor: "antioxidant",
                              whatItDoes: "BHT-free way to keep oils fresh")
        XCTAssertEqual(item.plainLine(at: .detailed), "Antioxidant, BHT-free way to keep oils fresh")
    }

    // MARK: 3. Stock line, 4. plainWords

    func testStockLineForTheEverydayTermWhenNothingElseIsKnown() {
        XCTAssertEqual(Ingredient(position: 0, name: "Red 40").plainLine(at: .simple), "Food dye, only for color")
        XCTAssertEqual(Ingredient(position: 0, name: "Sodium benzoate").plainLine(at: .simplest), "Keeps it fresh for longer")
    }

    func testPlainWordsIsTheLastResort() {
        let item = Ingredient(position: 0, name: "Kombu", simpleName: "seaweed")
        XCTAssertEqual(item.plainLine(at: .simple), "Seaweed")
    }

    func testNilWhenNothingSaysMoreThanTheName() {
        XCTAssertNil(Ingredient(position: 0, name: "Quinoa").plainLine(at: .simple))
        XCTAssertNil(Ingredient(position: 0, name: "Quinoa", simpleName: "QUINOA", descriptor: "quinoa").plainLine(at: .detailed))
    }

    func testNeverJustTheNameAtAnyLevel() {
        let cards = [
            Ingredient(position: 0, name: "Salt", plain: "Salt", descriptor: "salt", whatItDoes: ""),
            Ingredient(position: 0, name: "Water", simpleName: "Water"),
            Ingredient(position: 0, name: "Red 40", plain: "red-40"),
        ]
        for card in cards {
            for level in SimpleLevel.allCases {
                if let line = card.plainLine(at: level) {
                    XCTAssertFalse(Ingredient.sameWords(line, card.name), "\(card.name) at \(level): \(line)")
                }
            }
        }
    }

    // MARK: Helpers

    func testShortenedKeepsShortLinesAndHandlesEdgeCases() {
        XCTAssertEqual(Ingredient.shortened("Food dye, only for color", maxWords: 7), "Food dye, only for color")
        XCTAssertEqual(Ingredient.shortened("Sugar, which sweetens it and keeps it soft for weeks", maxWords: 7),
                       "Sugar, which sweetens it and keeps it", "a one-word first clause is too short, so cut words")
        XCTAssertEqual(Ingredient.fragment("  Keeps it\n fresh. "), "Keeps it fresh")
        XCTAssertTrue(Ingredient.sameWords("RED-40", "Red 40"))
    }

    // MARK: Sample answers

    func testEverySampleCardHasAFaceLineThatIsNotItsName() {
        let names = ["Water", "Sugar", "Salt", "Peanuts", "Red 40", "Sodium nitrite", "Whole grain oats", "Soy lecithin",
                     "Maltodextrin", "Xanthan gum", "Quinoa", "Natural flavors"]
        let analysis = MockExplainer.analysis(for: names, avoiding: [])
        for card in analysis.ingredients {
            XCTAssertFalse(card.plain.isEmpty, card.name)
            let line = card.plainLine(at: .simple)
            XCTAssertNotNil(line, card.name)
            XCTAssertFalse(Ingredient.sameWords(line ?? "", card.name), card.name)
            XCTAssertLessThanOrEqual(line?.split(separator: " ").count ?? 0, 10, card.name)
        }
        let byName = Dictionary(uniqueKeysWithValues: analysis.ingredients.map { ($0.name, $0.plain) })
        XCTAssertEqual(byName["Red 40"], "Food dye, only for color")
        XCTAssertEqual(byName["Whole grain oats"], "The main grain; gives fiber")
        XCTAssertEqual(byName["Maltodextrin"], "A starch powder that thickens it", "no fixture: stock line for its term")
        XCTAssertEqual(byName["Xanthan gum"], "Makes it thicker")
        XCTAssertEqual(byName["Quinoa"], MockFixtures.genericPlain, "unknown: neutral, honest line")
    }
}
