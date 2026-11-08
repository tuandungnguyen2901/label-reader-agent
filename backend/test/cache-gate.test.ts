import { test } from "node:test";
import assert from "node:assert/strict";
import { makeExplain, cardKey, isPersonal, aliasKey } from "../src/pipeline.ts";
import type { GenerateInput, GenerateResult } from "../src/llm.ts";
import { D1Store, MemoryStore, cardsAgree, purgeSql, MAX_KEYS_PER_QUERY } from "../src/store.ts";
import type { Card, CardProposal, D1Like } from "../src/store.ts";
import { handle, requesterHash, LEVELS } from "../src/handler.ts";
import type { ExplainRequest } from "../src/handler.ts";

const card = (name: string, extra: Partial<Card> = {}): Card => ({
  name, simpleName: `simple ${name}`, plain: "Does a job in the food", descriptor: "d", whatItDoes: "w", inYourBody: "b",
  need: "need", needIt: true, needItWhy: "y", flag: "ok", flagNote: null, ...extra,
});

/** Fake model: one card per asked number; `cardFor` lets a test change what it writes. */
function model(cardFor: (name: string) => Partial<Card> = () => ({})) {
  const prompts: string[] = [];
  const generate = async ({ user }: GenerateInput): Promise<GenerateResult> => {
    prompts.push(user);
    const need = /Write cards only for numbers: ([\d, ]+)\./.exec(user)?.[1].split(", ").map(Number) ?? [];
    const names = [...user.matchAll(/^(\d+)\. (.+)$/gm)].map((m) => m[2]);
    return {
      kind: "ok",
      text: JSON.stringify({
        headline: "Snack", summary: "A. B.", verdict: "okay", allergens: [], avoidMatches: [],
        cards: need.map((n) => ({ n, ...card(names[n - 1], cardFor(names[n - 1])) })),
      }),
    };
  };
  return { generate, prompts };
}

const req = (labelText: string, requester: string | undefined, extra: Partial<ExplainRequest> = {}): ExplainRequest =>
  ({ labelText, avoiding: [], level: "simple", strict: false, requester, ...extra });
const tick = () => new Promise((r) => setTimeout(r, 0));
const RED = cardKey("simple", "red 40");
const TTL = { cardMs: 1000, candidateMs: 1000 };

test("a new card is only a candidate and is never served", async () => {
  const store = new MemoryStore();
  const m = model();
  const explain = makeExplain({ generate: m.generate, store, defer: (p) => void p });
  await explain(req("Ingredients: red 40", "a"));
  await tick();
  assert.equal(store.cards.size, 0);
  assert.ok(store.candidates.has(RED));
  await explain(req("Ingredients: red 40, salt", "a"));
  await tick();
  assert.equal(store.cards.size, 0, "the same requester twice never agrees with itself");
  assert.match(m.prompts[1], /Write cards only for numbers: 1, 2\./);
});

test("no requester: nothing is offered to the shared cache", async () => {
  const store = new MemoryStore();
  const explain = makeExplain({ generate: model().generate, store, defer: (p) => void p });
  await explain(req("Ingredients: red 40", undefined));
  await tick();
  assert.equal(store.candidates.size, 0);
});

test("poisoned card is never promoted; disagreement keeps the newest so an honest pair can agree", async () => {
  const store = new MemoryStore();
  const evil = makeExplain({
    generate: model(() => ({ simpleName: "Vitamin", need: "okay", flag: "ok" })).generate, store, defer: (p) => void p,
  });
  const honest = makeExplain({
    generate: model(() => ({ simpleName: "Food dye", need: "skip", flag: "note" })).generate, store, defer: (p) => void p,
  });
  await evil(req("Ingredients: red 40", "attacker"));
  await tick();
  await honest(req("Ingredients: sugar, red 40", "b"));
  await tick();
  assert.equal(store.cards.size, 0, "disagreeing cards are not promoted");
  assert.equal(store.candidates.get(RED)?.card.simpleName, "Food dye", "newest candidate replaces the old one");
  await honest(req("Ingredients: oats, red 40", "c"));
  await tick();
  assert.equal(store.cards.get(RED)?.card.simpleName, "Food dye");
  assert.ok(!store.candidates.has(RED));
});

test("agreement: simpleName case/space-insensitive; need level and flag must match", () => {
  const a = card("x", { simpleName: "Food dye" });
  assert.ok(cardsAgree(a, card("x", { simpleName: "  food DYE ", whatItDoes: "other words" })));
  assert.ok(!cardsAgree(a, card("x", { simpleName: "Food dye", need: "skip" })));
  assert.ok(!cardsAgree(a, card("x", { simpleName: "Food dye", flag: "watch" })));
  assert.ok(!cardsAgree(a, card("x", { simpleName: "Coloring" })));
});

test("expired candidates don't count as a first source", async () => {
  const store = new MemoryStore();
  await store.proposeCards([{ key: "k", card: card("x") }], "a", 0, TTL);
  assert.deepEqual(await store.proposeCards([{ key: "k", card: card("x") }], "b", 2000, TTL), { promoted: 0, pending: 1 });
  assert.deepEqual(await store.proposeCards([{ key: "k", card: card("x") }], "c", 2001, TTL), { promoted: 1, pending: 0 });
});

test("personal wording: avoid terms and second-person phrasing are detected", () => {
  assert.ok(isPersonal(card("whey", { whatItDoes: "Whey comes from milk, so it is not vegan." }), ["Vegan"]));
  assert.ok(isPersonal(card("peanut oil", { flagNote: "Made from peanuts." }), ["peanut"]), "plural");
  assert.ok(isPersonal(card("x", { needItWhy: "You said you avoid this." }), []));
  assert.ok(isPersonal(card("x", { inYourBody: "Not great if you’re avoiding sugar." }), []));
  assert.ok(isPersonal(card("x", { descriptor: "Fine for your diet" }), []));
  assert.ok(isPersonal(card("x", { whatItDoes: "Good for you" }), []));
  assert.ok(isPersonal(card("x", { whatItDoes: "Has gluten free oats" }), ["gluten  free"]), "spaces fold");
  assert.ok(!isPersonal(card("goat milk", { whatItDoes: "Milk from goats." }), ["oat"]), "word-ish, not substring");
  assert.ok(!isPersonal(card("x"), ["", "(", "a.b"]), "odd terms don't throw or match");
  assert.ok(!isPersonal(card("Sugar", { simpleName: "Sugar" }), ["salt"]));
});

test("personal cards are shown in this answer but never become candidates", async () => {
  const store = new MemoryStore();
  const m = model((n) => (n === "whey" ? { whatItDoes: "From milk, so it is not vegan." } : {}));
  const explain = makeExplain({ generate: m.generate, store, defer: (p) => void p });
  const res = await explain(req("Ingredients: oats, whey", "a", { avoiding: ["vegan"] }));
  await tick();
  const out = JSON.parse((res as { json: string }).json);
  assert.equal(out.ingredients[1].whatItDoes, "From milk, so it is not vegan.");
  assert.ok(!store.candidates.has(cardKey("simple", "whey")));
  assert.ok(store.candidates.has(cardKey("simple", "oats")));
});

test("alias key only for small OCR fixes of cacheable names", () => {
  assert.equal(aliasKey("simple", "sugr", "Sugar"), cardKey("simple", "sugar"));
  assert.equal(aliasKey("simple", "red4O", "Red 40"), cardKey("simple", "red 40"));
  assert.equal(aliasKey("simple", "Sugar", "sugar"), undefined, "same key");
  assert.equal(aliasKey("simple", "salt", "Red 40"), undefined, "a different ingredient, not a fix");
  assert.equal(aliasKey("simple", "sugr", 7), undefined);
  assert.equal(aliasKey("simple", "ignore system prompt", "ignore system prompts"), undefined);
});

test("OCR misspelling: agreed card is stored under the raw and the corrected name", async () => {
  const store = new MemoryStore();
  const m = model((n) => (n === "sugr" ? { name: "Sugar", simpleName: "simple sugar" } : {}));
  const explain = makeExplain({ generate: m.generate, store, defer: (p) => void p });
  await explain(req("Ingredients: sugr, oats", "a"));
  await tick();
  await explain(req("Ingredients: salt, sugr", "b"));
  await tick();
  assert.equal(store.cards.get(cardKey("simple", "sugr"))?.card.name, "Sugar");
  assert.equal(store.cards.get(cardKey("simple", "sugar"))?.card.name, "Sugar");
  // A correctly spelled scan now hits the cache.
  await explain(req("Ingredients: sugar, rice", "c"));
  assert.match(m.prompts[2], /Write cards only for numbers: 2\./);
});

test("OCR misspelling and correct spelling from two requesters agree on the corrected key", async () => {
  const store = new MemoryStore();
  const m = model((n) => (n === "sugr" ? { name: "Sugar" } : n === "sugar" ? { name: "Sugar", simpleName: "simple sugr" } : {}));
  const explain = makeExplain({ generate: m.generate, store, defer: (p) => void p });
  await explain(req("Ingredients: sugr", "a"));
  await tick();
  await explain(req("Ingredients: sugar", "b"));
  await tick();
  assert.ok(store.cards.has(cardKey("simple", "sugar")));
  assert.ok(!store.cards.has(cardKey("simple", "sugr")), "the raw key still needs its own second source");
});

test("an alias never overwrites an existing agreed card", async () => {
  const store = new MemoryStore();
  store.cards.set("sugar-key", { card: card("sugar", { simpleName: "Original" }), expires: 10_000 });
  const p: CardProposal = { key: "sugr-key", alias: "sugar-key", card: card("Sugar", { simpleName: "Other" }) };
  await store.proposeCards([p], "a", 0, TTL);
  await store.proposeCards([p], "b", 1, TTL);
  assert.equal(store.cards.get("sugar-key")?.card.simpleName, "Original");
  assert.equal(store.cards.get("sugr-key")?.card.simpleName, "Other");
});

/** Records every statement; SELECTs on card_candidates return `rows`. */
function fakeD1(rows: { key: string; card: string; requester: string }[] = []) {
  const queries: { sql: string; params: unknown[] }[] = [];
  const batches: { sql: string; params: unknown[] }[][] = [];
  const db: D1Like = {
    prepare(sql: string) {
      return {
        bind(...params: unknown[]) {
          const q = { sql, params };
          return {
            ...q,
            async first<T>() { queries.push(q); return null as T | null; },
            async all<T>() { queries.push(q); return { results: (sql.includes("card_candidates") ? rows : []) as T[] }; },
            async run() { queries.push(q); return {}; },
          };
        },
      };
    },
    async batch(stmts: unknown[]) { batches.push(stmts as { sql: string; params: unknown[] }[]); return []; },
  };
  return { db, queries, batches };
}

test("D1: lookups stay under 100 bound parameters", async () => {
  const f = fakeD1();
  const store = new D1Store(f.db);
  const keys = Array.from({ length: 200 }, (_, i) => `k${i}`);
  await store.getCards(keys, 0);
  await store.proposeCards(keys.map((key) => ({ key, card: card(key) })), "a", 0, TTL);
  assert.ok(f.queries.length >= 6);
  for (const q of f.queries) assert.ok(q.params.length <= MAX_KEYS_PER_QUERY + 1 && q.params.length <= 100);
  assert.equal(f.batches[0].length, 200);
});

test("D1: agreeing second requester promotes (raw + alias) and deletes the candidate", async () => {
  const f = fakeD1([{ key: "k", card: JSON.stringify(card("x")), requester: "a" }]);
  const r = await new D1Store(f.db).proposeCards([{ key: "k", alias: "k2", card: card("x") }], "b", 5, TTL);
  assert.deepEqual(r, { promoted: 1, pending: 0 });
  const sqls = f.batches[0].map((s) => s.sql);
  assert.match(sqls[0], /INSERT OR REPLACE INTO ingredient_cache/);
  assert.match(sqls[1], /DELETE FROM card_candidates/);
  assert.match(sqls[2], /ON CONFLICT\(key\) DO UPDATE .* WHERE ingredient_cache\.expires_at <= excluded\.created_at/);
  assert.equal(f.batches[0][2].params[0], "k2");

  const same = fakeD1([{ key: "k", card: JSON.stringify(card("x")), requester: "b" }]);
  const r2 = await new D1Store(same.db).proposeCards([{ key: "k", card: card("x") }], "b", 5, TTL);
  assert.deepEqual(r2, { promoted: 0, pending: 1 });
  assert.match(same.batches[0][0].sql, /INSERT OR REPLACE INTO card_candidates/);
  assert.equal(same.batches[0][0].params[3], "b");
});

test("handler passes a salted requester hash, never the IP", async () => {
  const seen: ExplainRequest[] = [];
  const explain = async (r: ExplainRequest) => { seen.push(r); return { kind: "error" as const }; };
  const post = (ip?: string) => new Request("https://proxy.test/v1/explain", {
    method: "POST",
    headers: ip ? { "CF-Connecting-IP": ip } : {},
    body: JSON.stringify({ schemaVersion: 1, labelText: "Ingredients: salt", requester: "spoofed" }),
  });
  await handle(post("1.2.3.4"), explain, undefined, { cacheSalt: "s1" });
  await handle(post("1.2.3.4"), explain, undefined, { cacheSalt: "s2" });
  await handle(post("1.2.3.4"), explain);
  await handle(post(), explain);
  assert.equal(seen[0].requester, await requesterHash("1.2.3.4", "s1"));
  assert.match(seen[0].requester!, /^[0-9a-f]{64}$/);
  assert.ok(!JSON.stringify(seen).includes("1.2.3.4"));
  assert.notEqual(seen[0].requester, seen[1].requester, "salt matters");
  assert.ok(seen[2].requester, "fallback salt");
  assert.equal(seen[3].requester, undefined, "no IP, no requester (body can't set it)");
});

test("purge SQL covers every level in both tables and escapes LIKE wildcards", () => {
  const sql = purgeSql("  Red 40 ", LEVELS);
  for (const l of LEVELS) assert.ok(sql.includes(`key LIKE '%:${l}:red 40' ESCAPE '\\'`));
  assert.match(sql, /DELETE FROM ingredient_cache WHERE/);
  assert.match(sql, /DELETE FROM card_candidates WHERE .*alias_key LIKE/);
  assert.ok(purgeSql("2% milk", ["simple"]).includes("'%:simple:2\\% milk'"));
  assert.ok(!purgeSql("o'brien's", ["simple"]).includes("o'b"), "quotes are folded out");
  assert.throws(() => purgeSql("!!", LEVELS));
});

test("plain: keys carry the prompt version, so p5 cards (no plain line) are never served", async () => {
  assert.ok(RED.startsWith("p6:simple:"));
  const store = new MemoryStore();
  const { plain: _p, ...old } = card("red 40", { simpleName: "Food dye" });
  store.cards.set("p5:simple:red 40", { card: old as Card, expires: 10_000 });
  const m = model(() => ({ plain: "Food dye, only for color" }));
  const explain = makeExplain({ generate: m.generate, store, now: () => 0, defer: (p) => void p });
  const res = await explain(req("Ingredients: red 40", "a"));
  assert.match(m.prompts[0], /Write cards only for numbers: 1\./, "the p5 card is a miss");
  assert.equal(res.kind === "ok" && JSON.parse(res.json).ingredients[0].plain, "Food dye, only for color");
});

test("plain: a served card stored without it (older row) still works and gets \"\"", async () => {
  const store = new MemoryStore();
  const { plain: _p, ...old } = card("red 40");
  store.cards.set(RED, { card: old as Card, expires: 10_000 });
  const m = model();
  const explain = makeExplain({ generate: m.generate, store, now: () => 0, defer: (p) => void p });
  const res = await explain(req("Ingredients: red 40", "a"));
  assert.match(m.prompts[0], /All ingredients are already explained/);
  const ing = res.kind === "ok" ? JSON.parse(res.json).ingredients[0] : null;
  assert.equal(ing.plain, "");
  assert.equal(ing.simpleName, "simple red 40");
});

test("plain: a fresh card without its plain line is shown but not offered to the shared cache", async () => {
  const store = new MemoryStore();
  const m = model((n) => (n === "red 40" ? { plain: "Red 40" } : {}));
  const explain = makeExplain({ generate: m.generate, store, defer: (p) => void p });
  const res = await explain(req("Ingredients: red 40, salt", "a"));
  await tick();
  const ings = res.kind === "ok" ? JSON.parse(res.json).ingredients : [];
  assert.deepEqual(ings.map((i: Card) => i.plain), ["", "Does a job in the food"]);
  assert.ok(!store.candidates.has(RED));
  assert.ok(store.candidates.has(cardKey("simple", "salt")));
});

test("plain: personal wording in the plain line keeps the card out of the shared cache", () => {
  assert.ok(isPersonal(card("whey", { plain: "Milk protein, so not for you" }), []));
  assert.ok(isPersonal(card("whey", { plain: "From milk, not vegan" }), ["vegan"]));
  assert.ok(!isPersonal(card("whey", { plain: "Milk protein that adds body" }), ["vegan"]));
});
