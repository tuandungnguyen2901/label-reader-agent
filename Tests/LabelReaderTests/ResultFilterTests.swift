import XCTest
@testable import LabelReader

final class ResultFilterTests: XCTestCase {
    private let ingredients = [
        Ingredient(position: 2, name: "Red 40", flag: .watch, flagNote: "Synthetic dye."),
        Ingredient(position: 0, name: "Water", flag: .ok),
        Ingredient(position: 1, name: "Sugar", flag: .note, flagNote: "Added sugar."),
        Ingredient(position: 3, name: "Salt", flag: .ok),
        Ingredient(position: 4, name: "BHT", flag: .watch, flagNote: "Some people prefer to avoid it."),
    ]

    func testLabelOrderKeepsLabelOrder() {
        XCTAssertEqual(ResultGrouping.labelOrder(ingredients).map(\.name), ["Water", "Sugar", "Red 40", "Salt", "BHT"])
    }

    func testGroupsAreWatchNoteThenRestEachInLabelOrder() {
        let groups = ResultGrouping.groups(ingredients)
        XCTAssertEqual(groups.map(\.group), [.watch, .note, .rest])
        XCTAssertEqual(groups[0].items.map(\.name), ["Red 40", "BHT"])
        XCTAssertEqual(groups[1].items.map(\.name), ["Sugar"])
        XCTAssertEqual(groups[2].items.map(\.name), ["Water", "Salt"])
    }

    func testEmptyGroupsAreLeftOut() {
        let plain = [Ingredient(position: 1, name: "Salt"), Ingredient(position: 0, name: "Water")]
        let groups = ResultGrouping.groups(plain)
        XCTAssertEqual(groups.map(\.group), [.rest])
        XCTAssertEqual(groups[0].items.map(\.name), ["Water", "Salt"])
        XCTAssertTrue(ResultGrouping.groups([]).isEmpty)
    }

    func testRestFoldsOnlyWhenSomethingIsAboveIt() {
        XCTAssertTrue(ResultGrouping.restStartsCollapsed(ingredients))
        XCTAssertFalse(ResultGrouping.restStartsCollapsed([Ingredient(position: 0, name: "Water")]))
    }

    func testTopWatchIsAtMostThreeWithAvoidedFirst() {
        var list = ingredients
        list.append(Ingredient(position: 5, name: "Yellow 5", flag: .watch))
        list.append(Ingredient(position: 6, name: "Peanuts", flag: .watch, flagNote: "You said you're avoiding this."))
        let top = ResultGrouping.topWatch(list, avoiding: ["peanuts"])
        XCTAssertEqual(top.map(\.name), ["Peanuts", "Red 40", "BHT"])
        XCTAssertTrue(ResultGrouping.topWatch([Ingredient(position: 0, name: "Water")], avoiding: []).isEmpty)
    }

    func testTopWatchIncludesAvoidedEvenIfNotFlagged() {
        let list = [Ingredient(position: 0, name: "Water"), Ingredient(position: 1, name: "Milk", flag: .ok)]
        XCTAssertEqual(ResultGrouping.topWatch(list, avoiding: ["milk"]).map(\.name), ["Milk"])
    }

    func testOrderTitles() {
        XCTAssertEqual(ResultOrder.importance.title, "By importance")
        XCTAssertEqual(ResultOrder.label.title, "Label order")
        XCTAssertEqual(ResultOrder.allCases.first, .importance, "Importance is the default, listed first")
    }

    func testVerdictAndFlagHaveWordsAndIcons() {
        for verdict in Verdict.allCases {
            XCTAssertFalse(verdict.title.isEmpty)
            XCTAssertNotNil(UIImage(systemName: verdict.symbolName), verdict.symbolName)
        }
        for flag in IngredientFlag.allCases {
            XCTAssertFalse(flag.title.isEmpty)
            XCTAssertNotNil(UIImage(systemName: flag.symbolName), flag.symbolName)
        }
    }
}

final class AvoidMatcherTests: XCTestCase {
    func testPluralAndCaseInsensitive() {
        XCTAssertTrue(AvoidMatcher.matches("Peanut", avoiding: ["peanuts"]))
        XCTAssertTrue(AvoidMatcher.matches("PEANUTS", avoiding: ["peanut allergy"]))
    }

    func testMultiWordAllergenMatchesSingleWordEntry() {
        XCTAssertTrue(AvoidMatcher.matches("Tree nuts", avoiding: ["nuts"]))
        XCTAssertTrue(AvoidMatcher.matches("Soy", avoiding: ["soy free"]))
    }

    func testNoFalseMatches() {
        XCTAssertFalse(AvoidMatcher.matches("Milk", avoiding: ["peanuts", "low sugar"]))
        XCTAssertFalse(AvoidMatcher.matches("Tree nuts", avoiding: ["peanuts"]))
        XCTAssertFalse(AvoidMatcher.matches("Wheat", avoiding: []))
        XCTAssertFalse(AvoidMatcher.matches("Wheat", avoiding: ["", "allergy"]))
    }

    func testMatchedAllergensKeepsOrder() {
        XCTAssertEqual(
            AvoidMatcher.matchedAllergens(["Milk", "Eggs", "Peanuts"], avoiding: ["peanut", "egg"]),
            ["Eggs", "Peanuts"]
        )
    }

    func testSingularRules() {
        XCTAssertEqual(AvoidMatcher.words("berries"), ["berry"])
        XCTAssertEqual(AvoidMatcher.words("Shellfish"), ["shellfish"])
        XCTAssertEqual(AvoidMatcher.words("glass"), ["glass"])
    }
}

final class AvoidCheckTests: XCTestCase {
    func testNameMatchesAvoidList() {
        let peanuts = Ingredient(position: 0, name: "Peanuts", flag: .note, flagNote: "Peanut allergen.")
        XCTAssertTrue(AvoidCheck.isAvoided(peanuts, avoiding: ["peanut"]))
        XCTAssertFalse(AvoidCheck.isAvoided(peanuts, avoiding: []))
        XCTAssertFalse(AvoidCheck.isAvoided(peanuts, avoiding: ["milk"]))
    }

    func testProxyWatchNoteNamingTheListEntry() {
        let whey = Ingredient(position: 0, name: "Whey", flag: .watch, flagNote: "Whey is from milk, so it's not vegan.")
        XCTAssertTrue(AvoidCheck.isAvoided(whey, avoiding: ["vegan"]))
        XCTAssertTrue(AvoidCheck.isAvoided(whey, avoiding: ["dairy", "milk"]))
        XCTAssertFalse(AvoidCheck.isAvoided(whey, avoiding: ["gluten"]))
    }

    func testSampleExplainerPersonalNote() {
        let item = Ingredient(position: 0, name: "Honey", flag: .watch, flagNote: "You said you're avoiding this.")
        XCTAssertTrue(AvoidCheck.isAvoided(item, avoiding: ["sugar"]))
    }

    func testGeneralWatchNoteIsNotAnAvoidMatch() {
        let bht = Ingredient(position: 0, name: "BHT", flag: .watch, flagNote: "Some people prefer to avoid it.")
        XCTAssertFalse(AvoidCheck.isAvoided(bht, avoiding: ["peanuts"]))
        // A note-only mention doesn't count unless the proxy flagged it "watch".
        let sugar = Ingredient(position: 0, name: "Cane syrup", flag: .note, flagNote: "Added sugar.")
        XCTAssertFalse(AvoidCheck.isAvoided(sugar, avoiding: ["sugar"]))
    }

    func testAvoidedKeepsLabelOrderAndBannerWording() {
        let list = [
            Ingredient(position: 1, name: "Milk"),
            Ingredient(position: 0, name: "Peanuts"),
            Ingredient(position: 2, name: "Water"),
        ]
        XCTAssertEqual(AvoidCheck.avoided(list, avoiding: ["milk", "peanuts"]).map(\.name), ["Peanuts", "Milk"])
        XCTAssertEqual(AvoidCheck.bannerTitle(count: 1), "Contains 1 ingredient you're avoiding")
        XCTAssertEqual(AvoidCheck.bannerTitle(count: 2), "Contains 2 ingredients you're avoiding")
    }

    func testMockAvoidMatchIsFound() {
        let analysis = MockExplainer.analysis(for: ["water", "peanuts", "red 40"], avoiding: ["peanuts"])
        XCTAssertEqual(AvoidCheck.avoided(analysis.ingredients, avoiding: ["peanuts"]).map(\.name), ["peanuts"])
    }
}

@MainActor
final class ResultSampleBannerTests: XCTestCase {
    private let analysis = MockExplainer.analysis(for: ["water"], avoiding: [])

    func testFreshScanWithSampleExplainerShowsBanner() {
        XCTAssertTrue(ResultView(analysis: analysis, compareExplainer: MockExplainer()).showsSampleBanner)
    }

    func testRealExplainerOrNoExplainerHidesBanner() {
        let real = ClaudeProxyExplainer(baseURL: URL(string: "https://proxy.example.com")!)
        XCTAssertFalse(ResultView(analysis: analysis, compareExplainer: real).showsSampleBanner)
        XCTAssertFalse(ResultView(analysis: analysis).showsSampleBanner)
    }

    func testShelfItemNeedsAnExplicitFlag() {
        let shelf = ResultView(analysis: analysis, compareExplainer: MockExplainer(), purchaseShelfItemID: UUID())
        XCTAssertFalse(shelf.showsSampleBanner, "A saved scan doesn't record where its answer came from")
        XCTAssertTrue(ResultView(analysis: analysis, isSampleAnswer: true).showsSampleBanner)
    }

    func testReadAloudSaysItsASample() {
        XCTAssertTrue(ReadAloudScript.text(for: analysis, isSample: true).hasPrefix(ReadAloudScript.sampleNotice))
        XCTAssertFalse(ReadAloudScript.text(for: analysis).contains(ReadAloudScript.sampleNotice))
    }
}
