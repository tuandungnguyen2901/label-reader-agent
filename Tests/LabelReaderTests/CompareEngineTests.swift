import XCTest
@testable import LabelReader

final class CompareEngineTests: XCTestCase {
    // MARK: - Fixtures

    private func ing(
        _ position: Int, _ name: String, flag: IngredientFlag = .ok, needIt: Bool = true
    ) -> Ingredient {
        Ingredient(position: position, name: name, needIt: needIt, flag: flag)
    }

    private func product(
        _ name: String,
        verdict: Verdict = .okay,
        allergens: [String] = [],
        ingredients: [Ingredient],
        price: ProductPrice? = nil
    ) -> CompareProduct {
        CompareProduct(
            name: name,
            analysis: LabelAnalysis(
                headline: name, summary: "", verdict: verdict, allergens: allergens, ingredients: ingredients
            ),
            price: price
        )
    }

    private var plainOats: [Ingredient] { [ing(0, "Oats"), ing(1, "Salt")] }

    // MARK: - Rule 1: avoid list

    func testAvoidedAllergenMakesOtherWin() {
        let a = product("Crunch Bar", verdict: .good, allergens: ["Peanuts"], ingredients: [ing(0, "Oats"), ing(1, "Peanuts")])
        let b = product("Oat Bar", verdict: .caution, ingredients: plainOats)
        let r = CompareEngine.compare(a, b, avoiding: ["peanut allergy"])
        XCTAssertEqual(r.winner, .second)
        XCTAssertEqual(r.rule, .avoided)
        XCTAssertEqual(r.answer, "Better pick: Oat Bar")
        XCTAssertEqual(r.reasons, ["No peanuts (you're avoiding)"])
        XCTAssertEqual(r.first.avoidedMatches, ["Peanuts"])
        XCTAssertEqual(r.second.avoidedMatches, [])
    }

    func testAvoidedIngredientNameCountsEvenWithoutAllergen() {
        let a = product("A", ingredients: plainOats)
        let b = product("B", ingredients: [ing(0, "Oats"), ing(1, "Gelatin")])
        let r = CompareEngine.compare(a, b, avoiding: ["gelatin"])
        XCTAssertEqual(r.winner, .first)
        XCTAssertEqual(r.reasons, ["No gelatin (you're avoiding)"])
    }

    func testAvoidReasonsCappedAtThreeAndOnePerEntry() {
        let b = product(
            "B",
            allergens: ["Milk", "Eggs", "Soy", "Wheat"],
            ingredients: [ing(0, "Milk"), ing(1, "Milk powder"), ing(2, "Eggs"), ing(3, "Soy"), ing(4, "Wheat")]
        )
        let a = product("A", ingredients: plainOats)
        let r = CompareEngine.compare(a, b, avoiding: ["milk", "eggs", "soy", "wheat"])
        XCTAssertEqual(r.winner, .first)
        XCTAssertEqual(r.second.avoidedMatches, ["Milk", "Eggs", "Soy", "Wheat"])
        XCTAssertEqual(r.reasons, ["No milk (you're avoiding)", "No eggs (you're avoiding)", "No soy (you're avoiding)"])
    }

    func testBothAvoided() {
        let a = product("A", verdict: .good, allergens: ["Peanuts"], ingredients: [ing(0, "Peanuts")])
        let b = product("B", verdict: .caution, allergens: ["Milk"], ingredients: [ing(0, "Milk")])
        let r = CompareEngine.compare(a, b, avoiding: ["peanuts", "dairy", "milk"])
        XCTAssertNil(r.winner)
        XCTAssertEqual(r.rule, .bothAvoided)
        XCTAssertEqual(r.answer, "Neither fits what you're avoiding.")
        XCTAssertEqual(r.reasons, [])
    }

    func testAvoidOverridesBetterVerdict() {
        let a = product("A", verdict: .good, allergens: ["Sesame"], ingredients: [ing(0, "Sesame")])
        let b = product("B", verdict: .caution, ingredients: [ing(0, "Sugar", flag: .watch)])
        XCTAssertEqual(CompareEngine.compare(a, b, avoiding: ["sesame"]).winner, .second)
    }

    func testEmptyAvoidListSkipsRuleOne() {
        let a = product("A", verdict: .good, allergens: ["Peanuts"], ingredients: [ing(0, "Peanuts")])
        let b = product("B", verdict: .okay, ingredients: plainOats)
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(r.rule, .verdict)
        XCTAssertEqual(r.winner, .first)
    }

    // MARK: - Rule 2: verdict

    func testBetterVerdictWins() {
        for (va, vb, expected) in [
            (Verdict.good, Verdict.okay, CompareSide.first),
            (.okay, .caution, .first),
            (.caution, .good, .second),
            (.okay, .good, .second),
        ] {
            let r = CompareEngine.compare(
                product("A", verdict: va, ingredients: plainOats),
                product("B", verdict: vb, ingredients: plainOats),
                avoiding: []
            )
            XCTAssertEqual(r.winner, expected, "\(va) vs \(vb)")
            XCTAssertEqual(r.rule, .verdict)
        }
    }

    func testVerdictReasonText() {
        let r = CompareEngine.compare(
            product("A", verdict: .caution, ingredients: plainOats),
            product("B", verdict: .good, ingredients: plainOats),
            avoiding: []
        )
        XCTAssertEqual(r.answer, "Better pick: B")
        XCTAssertEqual(r.reasons, ["Better verdict (good vs. caution)"])
    }

    func testVerdictBeatsFlagCounts() {
        let a = product("A", verdict: .good, ingredients: [ing(0, "X", flag: .watch), ing(1, "Y", flag: .watch)])
        let b = product("B", verdict: .okay, ingredients: plainOats)
        XCTAssertEqual(CompareEngine.compare(a, b, avoiding: []).winner, .first)
    }

    // MARK: - Rule 3: flags then Need it? No

    func testFewerWatchFlagsWins() {
        let a = product("A", ingredients: [ing(0, "Sugar", flag: .watch), ing(1, "Red 40", flag: .watch)])
        let b = product("B", ingredients: [ing(0, "Sugar", flag: .watch), ing(1, "Salt", flag: .note), ing(2, "Gum", flag: .note)])
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(r.winner, .second)
        XCTAssertEqual(r.rule, .watchFlags)
        XCTAssertEqual(r.reasons, ["Fewer ingredients to watch (1 vs. 2)"])
    }

    func testFewerNoteFlagsWinsWhenWatchTied() {
        let a = product("A", ingredients: [ing(0, "Sugar", flag: .watch), ing(1, "Salt", flag: .note)])
        let b = product("B", ingredients: [ing(0, "Sugar", flag: .watch)])
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(r.winner, .second)
        XCTAssertEqual(r.rule, .noteFlags)
        XCTAssertEqual(r.reasons, ["Fewer ingredients worth a note (0 vs. 1)"])
    }

    func testFewerNeedItNoWinsWhenFlagsTied() {
        let a = product("A", ingredients: [ing(0, "Oats"), ing(1, "Gum", needIt: false)])
        let b = product("B", ingredients: [ing(0, "Oats"), ing(1, "Gum", needIt: false), ing(2, "Color", needIt: false)])
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(r.winner, .first)
        XCTAssertEqual(r.rule, .needItNo)
        XCTAssertEqual(r.reasons, ["Fewer ingredients you don't need (1 vs. 2)"])
    }

    // MARK: - Rule 4: ties

    func testFullTieWithoutPricesIsAboutTheSame() {
        let r = CompareEngine.compare(product("A", ingredients: plainOats), product("B", ingredients: plainOats), avoiding: [])
        XCTAssertNil(r.winner)
        XCTAssertEqual(r.rule, .tie)
        XCTAssertEqual(r.answer, "About the same")
        XCTAssertEqual(r.reasons, ["Same verdict and flag counts"])
        XCTAssertEqual(r.price, .missing)
    }

    func testFullTieCheaperPerUnitWins() {
        let a = product("A", ingredients: plainOats, price: ProductPrice(price: 4.20, size: 500, unit: .g))
        let b = product("B", ingredients: plainOats, price: ProductPrice(price: 3.00, size: 500, unit: .g))
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(r.winner, .second)
        XCTAssertEqual(r.rule, .cheaper)
        XCTAssertEqual(r.answer, "Better pick: B")
        XCTAssertEqual(r.reasons, ["Same stuff, cheaper"])
        XCTAssertEqual(
            r.price,
            .differs(pricier: .first, percentMore: 40, unitLabel: "per 100 g", verdict: .notWorthIt,
                     why: "Same stuff, 40% more per 100 g.")
        )
    }

    func testFullTieSamePriceStaysAboutTheSame() {
        let a = product("A", ingredients: plainOats, price: ProductPrice(price: 2, size: 1, unit: .kg))
        let b = product("B", ingredients: plainOats, price: ProductPrice(price: 1, size: 500, unit: .g))
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertNil(r.winner)
        XCTAssertEqual(r.answer, "About the same")
        XCTAssertEqual(r.price, .same(unitLabel: "per 100 g"))
    }

    func testFullTieWithMismatchedUnitsStaysAboutTheSame() {
        let a = product("A", ingredients: plainOats, price: ProductPrice(price: 2, size: 500, unit: .g))
        let b = product("B", ingredients: plainOats, price: ProductPrice(price: 1, size: 500, unit: .ml))
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertNil(r.winner)
        XCTAssertEqual(r.price, .mismatchedUnits)
        XCTAssertEqual(r.price.message, "Different units, so they can't be compared on price.")
    }

    func testPriceNeverOverridesIngredientRules() {
        let a = product("A", verdict: .good, ingredients: plainOats, price: ProductPrice(price: 10, size: 100, unit: .g))
        let b = product("B", verdict: .okay, ingredients: plainOats, price: ProductPrice(price: 1, size: 100, unit: .g))
        XCTAssertEqual(CompareEngine.compare(a, b, avoiding: []).winner, .first)
    }

    // MARK: - Price verdicts

    func testWorthItWhenBetterPickAtMostFiftyPercentMore() {
        let a = product("A", verdict: .good, ingredients: plainOats, price: ProductPrice(price: 1.50, size: 100, unit: .g))
        let b = product("B", verdict: .okay, ingredients: plainOats, price: ProductPrice(price: 1.00, size: 100, unit: .g))
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(
            r.price,
            .differs(pricier: .first, percentMore: 50, unitLabel: "per 100 g", verdict: .worthIt,
                     why: "Better pick for 50% more per 100 g.")
        )
    }

    func testTossUpWhenBetterPickOverFiftyPercentMore() {
        let a = product("A", verdict: .good, ingredients: plainOats, price: ProductPrice(price: 1.51, size: 100, unit: .g))
        let b = product("B", verdict: .okay, ingredients: plainOats, price: ProductPrice(price: 1.00, size: 100, unit: .g))
        guard case .differs(let pricier, let pct, _, let verdict, let why) = CompareEngine.compare(a, b, avoiding: []).price else {
            return XCTFail("expected a price difference")
        }
        XCTAssertEqual(pricier, .first)
        XCTAssertEqual(pct, 51)
        XCTAssertEqual(verdict, .tossUp)
        XCTAssertEqual(why, "Better pick, but 51% more per 100 g.")
    }

    func testNotWorthItWhenPricierIsNotBetterPick() {
        let a = product("A", verdict: .caution, ingredients: plainOats, price: ProductPrice(price: 2, size: 100, unit: .g))
        let b = product("B", verdict: .good, ingredients: plainOats, price: ProductPrice(price: 1, size: 100, unit: .g))
        guard case .differs(let pricier, let pct, _, let verdict, let why) = CompareEngine.compare(a, b, avoiding: []).price else {
            return XCTFail("expected a price difference")
        }
        XCTAssertEqual(pricier, .first)
        XCTAssertEqual(pct, 100)
        XCTAssertEqual(verdict, .notWorthIt)
        XCTAssertEqual(why, "100% more per 100 g, and the other is the better pick.")
    }

    func testBothAvoidedPricierIsNotWorthIt() {
        let a = product("A", allergens: ["Milk"], ingredients: [ing(0, "Milk")], price: ProductPrice(price: 3, size: 1, unit: .l))
        let b = product("B", allergens: ["Soy"], ingredients: [ing(0, "Soy")], price: ProductPrice(price: 2, size: 1, unit: .l))
        let r = CompareEngine.compare(a, b, avoiding: ["milk", "soy"])
        XCTAssertNil(r.winner)
        guard case .differs(let pricier, _, let unit, let verdict, let why) = r.price else {
            return XCTFail("expected a price difference")
        }
        XCTAssertEqual(pricier, .first)
        XCTAssertEqual(unit, "per 100 ml")
        XCTAssertEqual(verdict, .notWorthIt)
        XCTAssertEqual(why, "50% more per 100 ml, and neither fits your list.")
    }

    func testMissingPrices() {
        let priced = ProductPrice(price: 2, size: 100, unit: .g)
        let pairs: [(ProductPrice?, ProductPrice?)] = [(priced, nil), (nil, priced), (nil, nil)]
        for (pa, pb) in pairs {
            let r = CompareEngine.compare(
                product("A", verdict: .good, ingredients: plainOats, price: pa),
                product("B", ingredients: plainOats, price: pb),
                avoiding: []
            )
            XCTAssertEqual(r.price, .missing)
            XCTAssertNil(r.price.message)
            XCTAssertEqual(r.winner, .first)
        }
    }

    func testOnePriceStillShowsItsOwnUnitPrice() {
        let r = CompareEngine.compare(
            product("A", ingredients: plainOats, price: ProductPrice(price: 3, size: 6, unit: .count)),
            product("B", ingredients: plainOats),
            avoiding: []
        )
        XCTAssertEqual(r.first.unitPrice ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(r.first.unitPriceLabel, "per item")
        XCTAssertNil(r.second.unitPrice)
        XCTAssertNil(r.second.unitPriceLabel)
    }

    func testInvalidPriceTreatedAsMissing() {
        let r = CompareEngine.compare(
            product("A", ingredients: plainOats, price: ProductPrice(price: 0, size: 100, unit: .g)),
            product("B", ingredients: plainOats, price: ProductPrice(price: 2, size: 0, unit: .g)),
            avoiding: []
        )
        XCTAssertEqual(r.price, .missing)
        XCTAssertEqual(r.answer, "About the same")
    }

    func testMismatchedUnitsAcrossAllDimensions() {
        let units: [PriceUnit] = [.g, .ml, .count]
        for ua in units {
            for ub in units where ua != ub {
                let r = CompareEngine.compare(
                    product("A", ingredients: plainOats, price: ProductPrice(price: 1, size: 1, unit: ua)),
                    product("B", ingredients: plainOats, price: ProductPrice(price: 9, size: 1, unit: ub)),
                    avoiding: []
                )
                XCTAssertEqual(r.price, .mismatchedUnits, "\(ua) vs \(ub)")
            }
        }
    }

    // MARK: - Unit price conversions

    func testUnitPriceConversions() {
        XCTAssertEqual(ProductPrice(price: 5, size: 1, unit: .kg).unitPrice ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(ProductPrice(price: 2, size: 250, unit: .g).unitPrice ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertEqual(ProductPrice(price: 2.8349523125, size: 1, unit: .oz).unitPrice ?? 0, 10, accuracy: 1e-9)
        XCTAssertEqual(ProductPrice(price: 3, size: 1.5, unit: .l).unitPrice ?? 0, 0.2, accuracy: 1e-9)
        XCTAssertEqual(ProductPrice(price: 1, size: 500, unit: .ml).unitPrice ?? 0, 0.2, accuracy: 1e-9)
        XCTAssertEqual(ProductPrice(price: 2.95735295625, size: 1, unit: .flOz).unitPrice ?? 0, 10, accuracy: 1e-9)
        XCTAssertEqual(ProductPrice(price: 6, size: 12, unit: .count).unitPrice ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertNil(ProductPrice(price: -1, size: 1, unit: .g).unitPrice)
        XCTAssertNil(ProductPrice(price: .nan, size: 1, unit: .g).unitPrice)
    }

    func testOuncesCompareWithGrams() {
        // 16 oz ≈ 453.6 g. Same price per 100 g within tolerance → same.
        let a = product("A", ingredients: plainOats, price: ProductPrice(price: 4.536, size: 453.59237, unit: .g))
        let b = product("B", ingredients: plainOats, price: ProductPrice(price: 4.536, size: 16, unit: .oz))
        XCTAssertEqual(CompareEngine.compare(a, b, avoiding: []).price, .same(unitLabel: "per 100 g"))
    }

    func testFluidOuncesCompareWithLitres() {
        let a = product("A", verdict: .good, ingredients: plainOats, price: ProductPrice(price: 2, size: 1, unit: .l))
        let b = product("B", ingredients: plainOats, price: ProductPrice(price: 2, size: 12, unit: .flOz))
        // 12 fl oz ≈ 355 ml, so B costs ~182% more per 100 ml. A is better and cheaper → B "Not worth it".
        guard case .differs(let pricier, let pct, _, let verdict, _) = CompareEngine.compare(a, b, avoiding: []).price else {
            return XCTFail("expected a price difference")
        }
        XCTAssertEqual(pricier, .second)
        XCTAssertEqual(pct, 182)
        XCTAssertEqual(verdict, .notWorthIt)
    }

    // MARK: - Side facts

    func testSideSummaryCountsAndOnlyHere() {
        let a = product("A", verdict: .okay, allergens: ["Milk"], ingredients: [
            ing(0, "Whole milk"), ing(1, "Sugar", flag: .watch, needIt: false), ing(2, "Salt."), ing(3, "Gum", flag: .note, needIt: false),
        ])
        let b = product("B", ingredients: [ing(0, "Oat milk"), ing(1, "sugar"), ing(2, "Salt"), ing(3, "Oat milk")])
        let r = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(r.first.watchCount, 1)
        XCTAssertEqual(r.first.noteCount, 1)
        XCTAssertEqual(r.first.needItNoCount, 2)
        XCTAssertEqual(r.first.allergens, ["Milk"])
        XCTAssertEqual(r.first.onlyHere, ["Whole milk", "Gum"])
        XCTAssertEqual(r.second.onlyHere, ["Oat milk"])
    }

    func testNamesFallBackAndIdenticalNamesAreToldApart() {
        for (a, b, expected) in [
            (" ", "", ["First product", "Second product"]),
            ("Oat Bar", "oat bar", ["Oat Bar (1st)", "oat bar (2nd)"]),
            ("A", "B", ["A", "B"]),
        ] {
            let names = CompareEngine.displayNames(a, b)
            XCTAssertEqual([names.0, names.1], expected)
        }
    }

    // MARK: - Limits, determinism, spoken text

    func testReasonsRespectWordLimit() {
        let long = "Partially hydrogenated soybean and cottonseed oil blend"
        let b = product("B", allergens: [long], ingredients: [ing(0, long)])
        let r = CompareEngine.compare(product("A", ingredients: plainOats), b, avoiding: ["soybean"])
        XCTAssertEqual(r.winner, .first)
        for reason in r.reasons {
            XCTAssertLessThanOrEqual(reason.split(separator: " ").count, CompareEngine.maxReasonWords, reason)
        }
        XCTAssertTrue(r.reasons[0].hasSuffix("(you're avoiding)"))
    }

    func testWhyRespectsWordLimit() {
        for (va, vb) in [(Verdict.good, Verdict.okay), (.okay, .good), (.okay, .okay)] {
            for priceA in [1.2, 1.9, 3.0] {
                let r = CompareEngine.compare(
                    product("A", verdict: va, ingredients: plainOats, price: ProductPrice(price: priceA, size: 100, unit: .g)),
                    product("B", verdict: vb, ingredients: plainOats, price: ProductPrice(price: 1, size: 100, unit: .g)),
                    avoiding: []
                )
                if case .differs(_, _, _, _, let why) = r.price {
                    XCTAssertLessThanOrEqual(why.split(separator: " ").count, CompareEngine.maxWhyWords, why)
                } else {
                    XCTFail("expected a price difference")
                }
            }
        }
    }

    func testDeterministicAndSymmetric() {
        let a = product("A", ingredients: [ing(0, "Sugar", flag: .watch)])
        let b = product("B", ingredients: plainOats)
        let r1 = CompareEngine.compare(a, b, avoiding: [])
        XCTAssertEqual(r1, CompareEngine.compare(a, b, avoiding: []))
        let swapped = CompareEngine.compare(b, a, avoiding: [])
        XCTAssertEqual(r1.winner, .second)
        XCTAssertEqual(swapped.winner, .first)
        XCTAssertEqual(r1.answer, swapped.answer)
        XCTAssertEqual(r1.reasons, swapped.reasons)
    }

    func testSpokenTextReadsAnswerReasonsThenPrice() {
        let a = product("Oat Bar", verdict: .good, ingredients: plainOats, price: ProductPrice(price: 1.2, size: 100, unit: .g))
        let b = product("Choc Bar", verdict: .okay, ingredients: plainOats, price: ProductPrice(price: 1, size: 100, unit: .g))
        XCTAssertEqual(
            CompareEngine.compare(a, b, avoiding: []).spokenText,
            "Better pick: Oat Bar. Better verdict (good vs. okay). Oat Bar: Worth it. Better pick for 20% more per 100 g."
        )
    }
}
