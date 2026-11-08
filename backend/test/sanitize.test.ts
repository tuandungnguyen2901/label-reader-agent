import { test } from "node:test";
import assert from "node:assert/strict";
import { cleanName, cleanPlain, cleanProductName, clampWords, MAX_PRODUCT_NAME_CHARS, PLAIN_MAX_CHARS, labelFingerprint, limitViolations, sanitizeAnswer, saysItsFine } from "../src/sanitize.ts";

const card = (n: number, extra: Record<string, unknown> = {}) => ({
  n, name: `ing ${n}`, simpleName: "Thing", plain: "Holds the snack together", descriptor: "a thing", whatItDoes: "Does a thing.",
  inYourBody: "Nothing you'll notice.", need: "need", needItWhy: "Holds it together.", flag: "ok", flagNote: null,
  ...extra,
});
const answer = (extra: Record<string, unknown> = {}) => ({
  isFoodLabel: true, headline: "Fruit snacks", summary: "Mostly sugar. Colored with dyes.", verdict: "okay",
  allergens: [], cards: [card(1), card(2)], avoidMatches: [], ...extra,
});

test("clampWords cuts between words, adds nothing, drops dangling joiners", () => {
  assert.equal(clampWords("  one   two three ", 5), "one two three");
  assert.equal(clampWords("Keeps the mix smooth and creamy for weeks", 5), "Keeps the mix smooth");
  assert.equal(clampWords("Adds color, flavor, and shine", 2), "Adds color");
  assert.equal(clampWords("Supercalifragilistic", 1), "Supercalifragilistic");
});

test("every field is clamped to its prompt limit", () => {
  const long = (k: number) => Array.from({ length: k }, (_, i) => `w${i}`).join(" ");
  const r = sanitizeAnswer(
    answer({
      headline: `${long(12)}.`,
      summary: "First one has 2.5 g sugar, e.g. a lot. Second one. Third one.",
      cards: [card(1, {
        simpleName: "food dye made from petroleum.", descriptor: `${long(6)}.`, whatItDoes: long(14),
        inYourBody: long(20), needItWhy: long(10), flag: "watch", flagNote: `line one\n${long(30)}`,
      })],
    }),
    { count: 1 },
  )!;
  const c = r.answer.cards[0];
  assert.equal(r.answer.headline, long(8));
  assert.equal(r.answer.summary, "First one has 2.5 g sugar, e.g. a lot. Second one.");
  assert.equal(c.simpleName, "Food dye made");
  assert.equal(c.descriptor, long(4));
  assert.equal(c.whatItDoes, long(10));
  assert.equal(c.inYourBody, long(16));
  assert.equal(c.needItWhy, long(8));
  assert.equal(c.flagNote, `line one ${long(18)}`);
  assert.deepEqual(limitViolations(answer({ cards: [card(1, { whatItDoes: long(11), simpleName: "Dye." })] })), {
    whatItDoes: 1, trailingPeriod: 1,
  });
});

test("short label fields lose trailing periods and simpleName gets a capital", () => {
  const r = sanitizeAnswer(answer({ headline: "Fruit snacks.", cards: [card(1, { simpleName: "\"food dye\".", descriptor: "red dye." })] }), { count: 1 })!;
  assert.equal(r.answer.headline, "Fruit snacks");
  assert.equal(r.answer.cards[0].simpleName, "Food dye");
  assert.equal(r.answer.cards[0].descriptor, "red dye");
});

test("bad enums are coerced; cards with no name or a bad number are dropped", () => {
  const r = sanitizeAnswer(
    answer({
      verdict: "terrible",
      cards: [card(1, { flag: "danger", flagNote: "Worth a look." }), card(2, { name: "  " }), card(9), card(1), card(3, { need: "SKIP" })],
    }),
    { count: 3 },
  )!;
  assert.equal(r.answer.verdict, "okay");
  assert.deepEqual(r.answer.cards.map((c) => c.n), [1, 3]);
  assert.equal(r.answer.cards[0].flag, "note");
  assert.equal(r.answer.cards[0].flagNote, "Worth a look.");
  assert.equal(r.answer.cards[1].needIt, false);
});

test("avoid matches out of range, duplicated or saying it's fine are dropped", () => {
  const r = sanitizeAnswer(
    answer({
      avoidMatches: [
        { n: 0, note: "x" }, { n: 3, note: "x" }, { n: 1.5, note: "x" },
        { n: 2, note: "Whey is from milk, so it's not vegan." },
        { n: 2, note: "dup" },
        { n: 1, note: "Soy is plant-based, but check for milk in shared products." },
      ],
    }),
    { count: 2 },
  )!;
  assert.deepEqual(r.answer.avoidMatches, [{ n: 2, note: "Whey is from milk, so it's not vegan." }]);
});

test("the it's-fine guard is conservative", () => {
  assert.equal(saysItsFine("Soy lecithin is plant-based."), true);
  assert.equal(saysItsFine("Sugar is vegan, but check for milk in shared products."), true);
  assert.equal(saysItsFine("This is fine for vegans."), true);
  assert.equal(saysItsFine("Whey is from milk, so it's not vegan."), false);
  assert.equal(saysItsFine("Honey isn't vegan."), false);
  assert.equal(saysItsFine("Gelatin is made from animal bones."), false);
  assert.equal(saysItsFine("Natural flavor is vegan only if no animal source is used."), false);
  assert.equal(saysItsFine("Contains milk."), false);
});

test("not a food label: no cards, no matches, not cacheable", () => {
  const r = sanitizeAnswer(
    answer({ isFoodLabel: false, headline: "Not a food label", summary: "This looks like shampoo. Scan a food label.", verdict: "caution", allergens: ["Milk"], avoidMatches: [{ n: 1, note: "x" }] }),
    { count: 2 },
  )!;
  assert.equal(r.cacheable, false);
  assert.equal(r.answer.isFoodLabel, false);
  assert.deepEqual(r.answer.cards, []);
  assert.deepEqual(r.answer.avoidMatches, []);
  assert.deepEqual(r.answer.allergens, []);
  assert.equal(r.answer.verdict, "okay");
});

test("degenerate answers are shown but not cached", () => {
  assert.equal(sanitizeAnswer(answer(), { count: 2, need: [1, 2] })!.cacheable, true);
  assert.equal(sanitizeAnswer(answer(), { count: 3, need: [1, 2, 3] })!.cacheable, false, "a card is missing");
  assert.equal(sanitizeAnswer(answer({ summary: " " }), { count: 2 })!.cacheable, false);
  assert.equal(sanitizeAnswer(answer({ cards: [card(1, { simpleName: "" })] }), { count: 1 })!.cacheable, false);
  assert.equal(sanitizeAnswer("nope", { count: 1 }), null);
  assert.equal(sanitizeAnswer({ headline: "", cards: [] }, { count: 1 }), null);
});

test("unsplit lists: avoid matches are checked against the model's own card numbers", () => {
  const r = sanitizeAnswer(answer({ avoidMatches: [{ n: 2, note: "From milk." }, { n: 3, note: "x" }] }), { count: 0 })!;
  assert.deepEqual(r.answer.avoidMatches.map((m) => m.n), [2]);
});

test("label fingerprint ignores OCR noise outside the ingredients and allergen lines", () => {
  const names = ["Sugar", "Corn Syrup", "Red 40"];
  const a = labelFingerprint("BRAND X Gummies NET WT 5oz\nIngredients: Sugar, Corn Syrup, Red 40.\nContains: Milk.", names);
  const b = labelFingerprint("8RAND X Gumm1es  net wt\n\nIngredients: Sugar, Corn Syrup, Red 40.\nCONTAINS: milk", ["sugar", "corn  syrup", "red 40."]);
  assert.equal(a, b);
  assert.notEqual(a, labelFingerprint("Ingredients: Sugar, Corn Syrup, Red 40. Contains: Milk. May contain peanuts.", names));
  assert.notEqual(a, labelFingerprint("Ingredients: Sugar, Corn Syrup, Red 40. Contains: Soy.", names));
  assert.notEqual(a, labelFingerprint("Ingredients: Sugar, Red 40. Contains: Milk.", ["Sugar", "Red 40"]));
  assert.match(labelFingerprint("Shampoo", []), /^t:shampoo$/);
});

test("card names lose label text the splitter left attached, nothing else", () => {
  assert.equal(cleanName("Salt. Contains: wheat"), "Salt");
  assert.equal(cleanName("Soy. ~~ :: Best by 0S/2!"), "Soy");
  assert.equal(cleanName("CARNAUBA WAX. Nutrition Facts Serving size 15 pieces (40g)"), "CARNAUBA WAX");
  assert.equal(cleanName("Cocoa (processed with alkali)"), "Cocoa (processed with alkali)");
  assert.equal(cleanName("Mono- and diglycerides"), "Mono- and diglycerides");
  assert.equal(cleanName("Contains 2% or less of salt"), "Contains 2% or less of salt");
});

test("need: three levels, legacy needIt mapped, unknown is the middle", () => {
  const one = (extra: Record<string, unknown>) => {
    const r = sanitizeAnswer(
      { isFoodLabel: true, headline: "Snack", summary: "One. Two.", verdict: "okay", allergens: [], avoidMatches: [],
        cards: [{ n: 1, name: "Salt", simpleName: "Salt", descriptor: "d", whatItDoes: "w", inYourBody: "b", needItWhy: "y", flag: "ok", flagNote: null, ...extra }] },
      { count: 1, need: [1] },
    );
    return r!.answer.cards[0];
  };
  assert.equal(one({ need: "okay" }).need, "okay");
  assert.equal(one({ need: "okay" }).needIt, true);
  assert.equal(one({ need: "skip" }).needIt, false);
  assert.equal(one({ needIt: false }).need, "skip");
  assert.equal(one({ needIt: true }).need, "need");
  assert.equal(one({}).need, "okay");
  assert.equal(one({ need: "maybe" }).need, "okay");
});

test("fingerprint: same ingredients but different printed calories don't share a cache entry", () => {
  const names = ["oats", "sugar"];
  const a = labelFingerprint("Ingredients: oats, sugar. Calories 190", names);
  const b = labelFingerprint("Ingredients: oats, sugar. Calories 250", names);
  const c = labelFingerprint("INGREDIENTS: OATS, SUGAR.  calories: 190", names);
  assert.notEqual(a, b);
  assert.equal(a, c);
});

test("productName: trimmed, marks stripped, ALL CAPS title-cased, missing is empty", () => {
  assert.equal(cleanProductName("  Doritos® Nacho Cheese™  "), "Doritos Nacho Cheese");
  assert.equal(cleanProductName('"Trader Joe\'s White Cheddar Corn Puffs".'), "Trader Joe's White Cheddar Corn Puffs");
  assert.equal(cleanProductName("QUAKER SIMPLY GRANOLA"), "Quaker Simply Granola");
  assert.equal(cleanProductName("FRITO-LAY"), "Frito-Lay");
  assert.equal(cleanProductName("Häagen-Dazs"), "Häagen-Dazs");
  assert.equal(cleanProductName("Prego Alfredo ©"), "Prego Alfredo");
  for (const v of [undefined, null, 7, "", "   ", "®", "123 456"]) assert.equal(cleanProductName(v), "", String(v));
});

test("productName: sentences, verdicts, descriptions, long text and the headline are rejected", () => {
  const bad = [
    "Mostly corn, some to watch",
    "Simple stuff, mostly organic rolled oats",
    "Mostly water, a few extras",
    "This looks like a granola bar",
    "A crunchy corn snack. Made with cheese.",
    "Is this healthy?",
    "Unknown",
    "N/A",
    "Not shown on the label",
    "Ingredients: corn, oil",
    "Creatine monohydrate supplement in powder containing creatine for performance",
    "x".repeat(MAX_PRODUCT_NAME_CHARS + 1),
    "Oriracha sauce 1 L8 25 02)5/)g",
  ];
  for (const v of bad) assert.equal(cleanProductName(v), "", v);
  assert.equal(cleanProductName("Sour fruit chews", "Sour fruit chews"), "", "same as the headline");
  assert.equal(cleanProductName("Doritos", "Sour fruit chews"), "Doritos");
});

test("productName flows through sanitizeAnswer; non-food answers never carry one", () => {
  const ok = sanitizeAnswer(answer({ productName: "DORITOS®" }), { count: 2 })!;
  assert.equal(ok.answer.productName, "Doritos");
  assert.equal(sanitizeAnswer(answer(), { count: 2 })!.answer.productName, "", "older answers have none");
  assert.equal(sanitizeAnswer(answer({ productName: "Fruit snacks" }), { count: 2 })!.answer.productName, "");
  const nonFood = sanitizeAnswer(answer({ isFoodLabel: false, productName: "Head & Shoulders" }), { count: 2 })!;
  assert.equal(nonFood.answer.productName, "");
  assert.equal(sanitizeAnswer(answer({ productName: "Mostly sugar" }), { count: 2, need: [1, 2] })!.cacheable, true,
    "a bad name is dropped, not a reason to skip caching");
});

test("plain line: trimmed, one line, sentence case, no trailing period", () => {
  assert.equal(cleanPlain("  \"a starch powder\n that thickens it.\"  ", "Maltodextrin"), "A starch powder that thickens it");
  assert.equal(cleanPlain("Food dye, only for color", "Red 40"), "Food dye, only for color");
  assert.equal(cleanPlain("The main grain; gives fiber.", "Whole grain oats"), "The main grain; gives fiber");
});

test("plain line: capped at 12 words and 80 characters, cut between words", () => {
  const long = Array.from({ length: 15 }, (_, i) => `w${i}`).join(" ");
  assert.equal(cleanPlain(long, "X"), "W0 " + Array.from({ length: 11 }, (_, i) => `w${i + 1}`).join(" "));
  const wordy = "Extraordinarily concentrated sweetener manufactured industrially from fermented cornstarch residues";
  const out = cleanPlain(wordy, "X");
  assert.ok(out.length <= PLAIN_MAX_CHARS && out.length > 0, out);
  assert.ok(wordy.startsWith(out));
  assert.equal(cleanPlain("x".repeat(90), "X"), "", "one unbreakable blob is dropped");
});

test("plain line: rejected when it only repeats the name, or is empty or not text", () => {
  assert.equal(cleanPlain("Sugar.", "Sugar"), "");
  assert.equal(cleanPlain("RED 40", "Red 40"), "");
  assert.equal(cleanPlain("red-40", "Red 40"), "");
  assert.equal(cleanPlain("", "Salt"), "");
  assert.equal(cleanPlain(undefined, "Salt"), "");
  assert.equal(cleanPlain(42, "Salt"), "");
  assert.equal(cleanPlain("...", "Salt"), "");
  assert.equal(cleanPlain("Salt for taste", "Salt"), "Salt for taste", "naming it in a sentence is fine");
});

test("cards carry the cleaned plain line; a missing one becomes \"\" without breaking the card", () => {
  const r = sanitizeAnswer(
    answer({ cards: [card(1, { name: "Maltodextrin", plain: "a starch powder that thickens it." }), card(2, { name: "Salt", plain: "Salt" }), card(3, { plain: undefined })] }),
    { count: 3 },
  )!;
  assert.deepEqual(r.answer.cards.map((c) => c.plain), ["A starch powder that thickens it", "", ""]);
  assert.equal(r.cacheable, true, "a missing plain line alone doesn't stop the label answer from being cached");
  assert.deepEqual(limitViolations(answer({ cards: [card(1, { plain: "ing 1" }), card(2, { plain: Array(11).fill("w").join(" ") })] })), {
    plain: 1, plainMissing: 1,
  });
});
