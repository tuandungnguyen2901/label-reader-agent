import XCTest
@testable import LabelReader

/// Records what would be spoken, and lets the test end speech on its own.
@MainActor
private final class FakeSpeech: SpeechSynthesizing {
    private(set) var spoken: [String] = []
    private(set) var stopCount = 0
    private var finishers: [@MainActor () -> Void] = []

    func speak(_ text: String, onFinish: @escaping @MainActor () -> Void) {
        spoken.append(text)
        finishers.append(onFinish)
    }

    /// Like AVSpeechSynthesizer, stopping doesn't call back right away: the "cancelled" callback
    /// stays queued and arrives later (see `finishFirst` / `finishAll`).
    func stop() {
        stopCount += 1
        if finishesOnStop { finishAll() }
    }

    /// When true, `stop()` delivers the queued "finished" callbacks right away instead of later.
    var finishesOnStop = false

    /// Speech reached the end by itself.
    func finishAll() {
        let pending = finishers
        finishers.removeAll()
        pending.forEach { $0() }
    }

    /// Fires a stale "finished" from the first utterance, as AVSpeechSynthesizer may do late.
    func finishFirst() {
        guard !finishers.isEmpty else { return }
        finishers.removeFirst()()
    }
}

@MainActor
final class ReadAloudTests: XCTestCase {
    private let analysis = LabelAnalysis(
        headline: "Sweet snack with a preservative",
        summary: "Mostly sugar and water. One preservative is worth a look",
        verdict: .caution,
        allergens: ["Milk", "Soy"],
        ingredients: [
            Ingredient(position: 1, name: "Sugar", descriptor: "sweetener", whatItDoes: "Adds sweetness",
                       needIt: false, needItWhy: "Taste only", flag: .note, flagNote: "Counts as added sugar."),
            Ingredient(position: 0, name: "Water", descriptor: "base", whatItDoes: "Carries everything else"),
            Ingredient(position: 2, name: "Sodium nitrite", descriptor: "preservative",
                       whatItDoes: "Keeps meat pink and safe", flag: .watch, flagNote: "Limit processed meats"),
        ]
    )

    func testScriptReadsHeadlineSummaryVerdictAllergensThenCardsInLabelOrder() {
        let expected = """
        Sweet snack with a preservative.
        Mostly sugar and water. One preservative is worth a look.
        Verdict: Caution.
        Allergens: Milk, Soy.
        3 ingredients.
        Water. Base, carries everything else.
        Sugar. Sweetener, adds sweetness. Need it? No. Note. Counts as added sugar.
        Sodium nitrite. Preservative, keeps meat pink and safe. Watch. Limit processed meats.
        """
        XCTAssertEqual(ReadAloudScript.text(for: analysis), expected)
    }

    func testScriptSkipsEmptyParts() {
        let bare = LabelAnalysis(headline: "Just water", summary: "", verdict: .good, allergens: [],
                                 ingredients: [Ingredient(position: 0, name: "Water")])
        XCTAssertEqual(ReadAloudScript.text(for: bare), "Just water.\nVerdict: Good.\n1 ingredient.\nWater. The liquid base.")
    }

    func testFlaggedCardWithoutNoteSaysFlagOnly() {
        let card = ReadAloudScript.card(Ingredient(position: 0, name: "Red 40", flag: .watch))
        XCTAssertEqual(card, "Red 40. Food dye, only for color. Watch.")
    }

    func testCardReadsTheExplainersPlainLine() {
        let card = ReadAloudScript.card(Ingredient(position: 0, name: "Maltodextrin", plain: "A starch powder that thickens it",
                                                   descriptor: "starch", whatItDoes: "Thickens"))
        XCTAssertEqual(card, "Maltodextrin. A starch powder that thickens it.")
    }

    func testCardWithNothingToAddSaysTheNameOnly() {
        XCTAssertEqual(ReadAloudScript.card(Ingredient(position: 0, name: "Quinoa")), "Quinoa.")
    }

    func testSentenceKeepsExistingPunctuation() {
        XCTAssertEqual(ReadAloudScript.sentence("  Really? "), "Really?")
        XCTAssertEqual(ReadAloudScript.sentence("Done!"), "Done!")
        XCTAssertEqual(ReadAloudScript.sentence("Plain"), "Plain.")
        XCTAssertEqual(ReadAloudScript.sentence("   "), "")
    }

    func testToggleStartsThenStops() {
        let speech = FakeSpeech()
        let model = ReadAloudModel(synthesizer: speech)
        XCTAssertFalse(model.isSpeaking)

        model.toggle(analysis)
        XCTAssertTrue(model.isSpeaking)
        XCTAssertEqual(speech.spoken, [ReadAloudScript.text(for: analysis)])

        model.toggle(analysis)
        XCTAssertFalse(model.isSpeaking)
        XCTAssertEqual(speech.stopCount, 1)
        XCTAssertEqual(speech.spoken.count, 1, "Stopping doesn't speak again")
    }

    func testFinishingOnItsOwnResetsToReadAloud() {
        let speech = FakeSpeech()
        let model = ReadAloudModel(synthesizer: speech)
        model.start(analysis)
        speech.finishAll()
        XCTAssertFalse(model.isSpeaking)
        XCTAssertEqual(speech.stopCount, 0)
    }

    func testStopWhenIdleDoesNothing() {
        let speech = FakeSpeech()
        let model = ReadAloudModel(synthesizer: speech)
        model.stop()
        XCTAssertEqual(speech.stopCount, 0)
        XCTAssertFalse(model.isSpeaking)
    }

    func testLateFinishFromEarlierSpeechIsIgnored() {
        let speech = FakeSpeech()
        let model = ReadAloudModel(synthesizer: speech)
        model.start(analysis)
        model.start(analysis) // restart while speaking
        XCTAssertEqual(speech.stopCount, 1)
        XCTAssertTrue(model.isSpeaking, "Old utterance's finish must not flip the new one off")
        speech.finishFirst()
        XCTAssertTrue(model.isSpeaking)
    }

    func testRestartWithImmediateStopCallbackKeepsSpeaking() {
        let speech = FakeSpeech()
        speech.finishesOnStop = true
        let model = ReadAloudModel(synthesizer: speech)
        model.start(analysis)
        model.start(analysis) // the old utterance's finish fires inside stop()
        XCTAssertTrue(model.isSpeaking)
        speech.finishAll() // the new utterance ends on its own
        XCTAssertFalse(model.isSpeaking)
    }

    func testFactoryUsesSilentSpeechForUITests() {
        XCTAssertTrue(SpeechSynthesizerFactory.make(arguments: ["-UITestSilentSpeech"]) is SilentSpeechSynthesizer)
        XCTAssertTrue(SpeechSynthesizerFactory.make(arguments: []) is SystemSpeechSynthesizer)
    }
}
