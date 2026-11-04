import XCTest
@testable import LabelReader

final class LabelAnalysisDecodingTests: XCTestCase {

    private let validJSON = """
    {
      "headline": "Mostly oats, a bit of sugar",
      "summary": "Simple cereal with whole oats. Sugar is the third ingredient.",
      "verdict": "okay",
      "allergens": ["oats", "milk"],
      "ingredients": [
        {
          "name": "Whole grain oats",
          "descriptor": "the base",
          "whatItDoes": "Main grain, gives fiber",
          "inYourBody": "Slow energy and fiber that keeps you full.",
          "needIt": true,
          "needItWhy": "It's the actual food",
          "flag": "ok"
        },
        {
          "name": "Sugar",
          "descriptor": "sweetener",
          "whatItDoes": "Makes it sweet",
          "inYourBody": "Quick energy; adds to your daily added sugar.",
          "needIt": false,
          "needItWhy": "Taste only",
          "flag": "note",
          "flagNote": "Third ingredient, so a fair amount."
        },
        {
          "name": "BHT",
          "descriptor": "preservative",
          "whatItDoes": "Keeps fats from going stale",
          "inYourBody": "Nothing you'll notice at these amounts.",
          "needIt": false,
          "needItWhy": "Shelf life, not nutrition",
          "flag": "watch",
          "flagNote": "Some people prefer to avoid it."
        }
      ]
    }
    """

    // MARK: Valid

    func testDecodesValidJSON() throws {
        let a = try LabelAnalysisDecoder.decode(validJSON)
        XCTAssertEqual(a.headline, "Mostly oats, a bit of sugar")
        XCTAssertEqual(a.verdict, .okay)
        XCTAssertEqual(a.allergens, ["oats", "milk"])
        XCTAssertEqual(a.ingredients.count, 3)
        XCTAssertEqual(a.ingredients.map(\.name), ["Whole grain oats", "Sugar", "BHT"], "label order kept")
        XCTAssertEqual(a.ingredients.map(\.position), [0, 1, 2])

        let sugar = a.ingredients[1]
        XCTAssertFalse(sugar.needIt)
        XCTAssertEqual(sugar.flag, .note)
        XCTAssertEqual(sugar.flagNote, "Third ingredient, so a fair amount.")
        XCTAssertNil(a.ingredients[0].flagNote)
        XCTAssertEqual(a.ingredients[2].flag, .watch)
    }

    func testWorthKnowingFilter() throws {
        let a = try LabelAnalysisDecoder.decode(validJSON)
        XCTAssertEqual(a.worthKnowing.map(\.name), ["Sugar", "BHT"])
    }

    func testRoundTripEncodeDecode() throws {
        let a = try LabelAnalysisDecoder.decode(validJSON)
        let data = try LabelAnalysisDecoder.encode(a)
        let b = try LabelAnalysisDecoder.decode(data)
        XCTAssertEqual(a, b)
    }

    func testStripsCodeFencesAndProse() throws {
        let wrapped = "Here you go:\n```json\n\(validJSON)\n```\nHope that helps {not json}"
        let a = try LabelAnalysisDecoder.decode(wrapped)
        XCTAssertEqual(a.ingredients.count, 3)
    }

    func testBracesInsideStringsDoNotBreakExtraction() throws {
        let json = #"{"headline":"Odd {name} here}","ingredients":[{"name":"Salt \"{x}\""}]}"#
        let a = try LabelAnalysisDecoder.decode(json)
        XCTAssertEqual(a.headline, "Odd {name} here}")
        XCTAssertEqual(a.ingredients.first?.name, #"Salt "{x}""#)
    }

    // MARK: Partial

    func testPartialJSONGetsSafeDefaults() throws {
        let json = #"{"headline":"Just salt","ingredients":[{"name":"Salt"}]}"#
        let a = try LabelAnalysisDecoder.decode(json)
        XCTAssertEqual(a.summary, "")
        XCTAssertEqual(a.verdict, .okay, "missing verdict is neutral, never 'good'")
        XCTAssertEqual(a.allergens, [])
        let salt = try XCTUnwrap(a.ingredients.first)
        XCTAssertEqual(salt.flag, .ok)
        XCTAssertTrue(salt.needIt)
        XCTAssertEqual(salt.whatItDoes, "")
    }

    func testSkipsBadIngredientsButKeepsTheRest() throws {
        let json = """
        {"headline":"h","ingredients":[
          {"name":"Water"},
          {"descriptor":"no name"},
          42,
          {"name":"   "},
          {"name":"Salt","flag":"watch"}
        ]}
        """
        let a = try LabelAnalysisDecoder.decode(json)
        XCTAssertEqual(a.ingredients.map(\.name), ["Water", "Salt"])
        XCTAssertEqual(a.ingredients.map(\.position), [0, 1], "positions renumbered after skipping")
    }

    func testLenientEnumsAndNeedIt() throws {
        let json = """
        {"headline":"h","verdict":" CAUTION ","ingredients":[
          {"name":"A","needIt":"No","flag":"Watch"},
          {"name":"B","needIt":"yes","flag":"something-new"},
          {"name":"C","needIt":"maybe","flag":"OK"}
        ]}
        """
        let a = try LabelAnalysisDecoder.decode(json)
        XCTAssertEqual(a.verdict, .caution)
        XCTAssertEqual(a.ingredients[0].needIt, false)
        XCTAssertEqual(a.ingredients[0].flag, .watch)
        XCTAssertEqual(a.ingredients[1].needIt, true)
        XCTAssertEqual(a.ingredients[1].flag, .note, "unknown flag surfaces as note")
        XCTAssertEqual(a.ingredients[2].needIt, true, "unparseable needIt defaults to yes")
        XCTAssertEqual(a.ingredients[2].flag, .ok)
    }

    func testUnknownVerdictIsNeutral() throws {
        let a = try LabelAnalysisDecoder.decode(#"{"headline":"h","verdict":"amazing!!"}"#)
        XCTAssertEqual(a.verdict, .okay)
    }

    func testAllergensDropNonStringsBlanksAndDuplicates() throws {
        let json = #"{"headline":"h","allergens":["Milk", 3, "", " milk ", "Soy", null]}"#
        let a = try LabelAnalysisDecoder.decode(json)
        XCTAssertEqual(a.allergens, ["Milk", "Soy"])
    }

    func testEmptyFlagNoteBecomesNil() throws {
        let a = try LabelAnalysisDecoder.decode(#"{"headline":"h","ingredients":[{"name":"X","flag":"note","flagNote":"  "}]}"#)
        XCTAssertNil(a.ingredients[0].flagNote)
    }

    func testWrongTypesForTextFieldsFallBackToEmpty() throws {
        let a = try LabelAnalysisDecoder.decode(#"{"headline":"h","summary":7,"allergens":"milk","ingredients":{"name":"x"}}"#)
        XCTAssertEqual(a.summary, "")
        XCTAssertEqual(a.allergens, [])
        XCTAssertEqual(a.ingredients, [])
    }

    // MARK: Malformed

    func testNoJSONThrowsNoJSON() {
        XCTAssertThrowsError(try LabelAnalysisDecoder.decode("Sorry, I can't read that label.")) { error in
            XCTAssertEqual(error as? LabelAnalysisDecodingError, .noJSON)
        }
    }

    func testTruncatedJSONThrows() {
        let truncated = String(validJSON.prefix(200))
        XCTAssertThrowsError(try LabelAnalysisDecoder.decode(truncated))
    }

    func testSyntaxErrorThrowsInvalid() {
        XCTAssertThrowsError(try LabelAnalysisDecoder.decode(#"{"headline": "h", "ingredients": [,]}"#)) { error in
            guard case .invalid = error as? LabelAnalysisDecodingError else {
                return XCTFail("expected .invalid, got \(error)")
            }
        }
    }

    func testEmptyObjectIsInvalid() {
        XCTAssertThrowsError(try LabelAnalysisDecoder.decode("{}")) { error in
            guard case .invalid = error as? LabelAnalysisDecodingError else {
                return XCTFail("expected .invalid, got \(error)")
            }
        }
    }

    func testNonUTF8DataThrows() {
        XCTAssertThrowsError(try LabelAnalysisDecoder.decode(Data([0xFF, 0xFE, 0xFD])))
    }

    // MARK: Ordering

    func testVerdictOrdering() {
        XCTAssertLessThan(Verdict.good, Verdict.okay)
        XCTAssertLessThan(Verdict.okay, Verdict.caution)
        XCTAssertEqual([Verdict.caution, .good, .okay].sorted(), [.good, .okay, .caution])
    }
}
