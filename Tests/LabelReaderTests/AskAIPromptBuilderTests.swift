import XCTest
@testable import LabelReader

final class AskAIPromptBuilderTests: XCTestCase {
    private let builder = AskAIPromptBuilder()

    private var analysis: LabelAnalysis {
        LabelAnalysis(
            headline: "Sweet drink",
            summary: "Mostly sugar water. A dye too.",
            verdict: .caution,
            allergens: [],
            ingredients: [
                Ingredient(position: 0, name: "Water"),
                Ingredient(position: 1, name: "Sugar", flag: .note),
                Ingredient(position: 2, name: "Red 40", flag: .watch),
            ]
        )
    }

    // MARK: - Prompt text

    func testProductPromptListsIngredientsInOrderThenQuestion() {
        let prompt = builder.prompt(for: analysis)
        XCTAssertEqual(prompt, "Product ingredients: Water, Sugar, Red 40.\n\n" + AskAIPromptBuilder.productQuestion)
    }

    func testIngredientPromptAsksAboutThatIngredient() {
        let prompt = builder.prompt(for: analysis.ingredients[2], in: analysis)
        XCTAssertTrue(prompt.hasPrefix("Product ingredients: Water, Sugar, Red 40."))
        XCTAssertTrue(prompt.hasSuffix(
            "Explain Red 40 in plain words. What do regulators say about safe daily amounts?"
        ))
    }

    func testNoIngredientsGivesJustTheQuestion() {
        XCTAssertEqual(builder.prompt(ingredients: [], focus: nil), AskAIPromptBuilder.productQuestion)
        XCTAssertEqual(builder.prompt(ingredients: ["  ", "\n"], focus: "Salt"), AskAIPromptBuilder.ingredientQuestion("Salt"))
    }

    func testBlankFocusFallsBackToProductQuestion() {
        XCTAssertTrue(builder.prompt(ingredients: ["Salt"], focus: "   ").hasSuffix(AskAIPromptBuilder.productQuestion))
    }

    func testWhitespaceAndControlCharactersCollapsed() {
        let prompt = builder.prompt(ingredients: ["  Citric\n\tacid ", "Salt\u{0007}"], focus: nil)
        XCTAssertTrue(prompt.hasPrefix("Product ingredients: Citric acid, Salt."))
    }

    // MARK: - Length cap

    func testLongIngredientListIsCappedAndSaysHowManyMore() {
        let names = (1...300).map { "Ingredient number \($0)" }
        let prompt = builder.prompt(ingredients: names, focus: "Ingredient number 7")
        XCTAssertLessThanOrEqual(prompt.count, builder.maxLength)
        XCTAssertTrue(prompt.hasPrefix("Product ingredients: Ingredient number 1, Ingredient number 2"))
        XCTAssertTrue(prompt.contains(" more.\n\n"))
        XCTAssertTrue(prompt.hasSuffix(AskAIPromptBuilder.ingredientQuestion("Ingredient number 7")), "question kept whole")
    }

    func testCapHoldsForManyLimits() {
        let names = (1...100).map { "Thing \($0)" }
        for limit in [0, 1, 10, 50, 130, 200, 400, 2_000] {
            var b = AskAIPromptBuilder()
            b.maxLength = limit
            let prompt = b.prompt(ingredients: names, focus: "Thing 3")
            XCTAssertLessThanOrEqual(prompt.count, max(limit, 0), "limit \(limit)")
        }
    }

    func testVeryLongFocusNameIsTruncated() {
        let longName = String(repeating: "very long name ", count: 40)
        let prompt = builder.prompt(ingredients: ["Salt"], focus: longName)
        XCTAssertLessThanOrEqual(prompt.count, builder.maxLength)
        XCTAssertTrue(prompt.contains("…"))
    }

    func testSingleHugeIngredientStillFits() {
        let huge = String(repeating: "word ", count: 600)
        let prompt = builder.prompt(ingredients: [huge, "Salt"], focus: nil)
        XCTAssertLessThanOrEqual(prompt.count, builder.maxLength)
        XCTAssertTrue(prompt.contains(", and 1 more."))
    }

    // MARK: - No photo data

    func testDataURIIsStripped() {
        let png = Data(repeating: 0xAB, count: 300).base64EncodedString()
        let prompt = builder.prompt(ingredients: ["Sugar data:image/png;base64,\(png)", "Salt"], focus: nil)
        XCTAssertFalse(prompt.contains("data:image"))
        XCTAssertFalse(prompt.contains("base64"))
        XCTAssertFalse(prompt.contains(String(png.prefix(20))))
        XCTAssertTrue(prompt.hasPrefix("Product ingredients: Sugar, Salt."))
    }

    func testLongBase64RunIsStripped() {
        let blob = Data((0..<200).map { UInt8($0) }).base64EncodedString()
        let prompt = builder.prompt(ingredients: ["Water", blob], focus: blob)
        XCTAssertFalse(prompt.contains(String(blob.prefix(20))))
        XCTAssertEqual(prompt, "Product ingredients: Water.\n\n" + AskAIPromptBuilder.productQuestion)
    }

    func testPromptContainsOnlyIngredientTextAndQuestion() {
        // The analysis' headline and summary are not shared; only ingredient names go.
        let prompt = builder.prompt(for: analysis)
        XCTAssertFalse(prompt.contains("Sweet drink"))
        XCTAssertFalse(prompt.contains("Mostly sugar water"))
    }

    func testNormalIngredientNamesSurviveSanitizing() {
        let names = ["Mono- and diglycerides", "Vitamin B12 (cyanocobalamin)", "E330", "Crème fraîche", "Soy lecithin (E322)"]
        XCTAssertEqual(names.map(AskAIPromptBuilder.sanitize), names)
    }

    func testJoinedEmojiIsKept() {
        let name = "Berry 👨‍👩‍👧"
        XCTAssertEqual(AskAIPromptBuilder.sanitize(name), name)
    }

    func testPromptIsShortPlainText() {
        let prompt = builder.prompt(for: analysis)
        XCTAssertFalse(prompt.unicodeScalars.contains { $0.properties.generalCategory == .control && $0 != "\n" })
        XCTAssertLessThanOrEqual(prompt.count, builder.maxLength)
    }
}

final class AskAIConfigTests: XCTestCase {
    private let config = AskAIConfig.standard

    func testChatGPTPrefillURL() {
        let url = config.prefillURL(for: .chatGPT, prompt: "Explain salt")
        XCTAssertEqual(url?.absoluteString, "https://chatgpt.com/?q=Explain%20salt")
    }

    func testClaudePrefillURL() {
        let url = config.prefillURL(for: .claude, prompt: "Explain salt")
        XCTAssertEqual(url?.absoluteString, "https://claude.ai/new?q=Explain%20salt")
    }

    func testGeminiHasNoPrefillSoCopiesAndOpensApp() {
        XCTAssertNil(config.prefillURL(for: .gemini, prompt: "Explain salt"))
        let handoff = config.handoff(for: .gemini, prompt: "Explain salt")
        XCTAssertEqual(handoff, .copyAndOpen(URL(string: "https://gemini.google.com/app")!))
        XCTAssertEqual(handoff?.needsCopy, true)
        XCTAssertEqual(AskAIConfig.copiedMessage, "Prompt copied. Paste it.")
    }

    func testPrefillHandoffForChatGPTAndClaude() {
        for provider in [AskAIProvider.chatGPT, .claude] {
            let handoff = config.handoff(for: provider, prompt: "Hi")
            XCTAssertEqual(handoff?.needsCopy, false, provider.displayName)
        }
    }

    func testReservedCharactersAreEncoded() {
        let prompt = "Salt & sugar? 100% #1 a+b=c / d\nnext"
        let url = config.prefillURL(for: .claude, prompt: prompt)!
        let query = url.absoluteString.components(separatedBy: "?q=")[1]
        for raw in ["&", "?", "#", "+", "=", " ", "\n", "/"] {
            XCTAssertFalse(query.contains(raw), "unencoded \(raw.debugDescription)")
        }
        XCTAssertEqual(
            query,
            "Salt%20%26%20sugar%3F%20100%25%20%231%20a%2Bb%3Dc%20%2F%20d%0Anext"
        )
        // Round-trips to the exact prompt.
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.count, 1)
        XCTAssertEqual(items?.first?.value, prompt)
    }

    func testUnicodeIsEncodedAndRoundTrips() {
        let prompt = "Crème fraîche — 日本 🍓"
        let url = config.prefillURL(for: .chatGPT, prompt: prompt)!
        XCTAssertTrue(url.absoluteString.allSatisfy(\.isASCII))
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, prompt)
    }

    func testBuiltPromptRoundTripsThroughURL() {
        let prompt = AskAIPromptBuilder().prompt(ingredients: ["Water", "Sugar", "Red 40"], focus: "Red 40")
        let url = config.prefillURL(for: .claude, prompt: prompt)!
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, prompt)
    }

    func testTooLongURLFallsBackToCopyAndOpen() {
        var small = AskAIConfig()
        small.maxURLLength = 40
        XCTAssertNil(small.prefillURL(for: .chatGPT, prompt: String(repeating: "a", count: 50)))
        XCTAssertEqual(
            small.handoff(for: .chatGPT, prompt: String(repeating: "a", count: 50)),
            .copyAndOpen(URL(string: "https://chatgpt.com/")!)
        )
    }

    func testMaxLengthPromptFitsDefaultURLCap() {
        // A worst-case capped prompt of multi-byte characters must still prefill.
        let prompt = String(repeating: "日", count: AskAIPromptBuilder().maxLength)
        XCTAssertNotNil(config.prefillURL(for: .claude, prompt: prompt))
    }

    func testEmptyPromptDoesNotPrefill() {
        XCTAssertNil(config.prefillURL(for: .chatGPT, prompt: ""))
    }

    func testEveryProviderHasAnEndpointAndFallback() {
        for provider in AskAIProvider.allCases {
            XCTAssertNotNil(config.fallbackURL(for: provider), provider.displayName)
            XCTAssertNotNil(config.handoff(for: provider, prompt: "x"), provider.displayName)
        }
        XCTAssertEqual(AskAIProvider.allCases.map(\.displayName), ["ChatGPT", "Claude", "Gemini"])
    }
}
