import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import {
  aboutOtherSubstance, certifiedColorAliases, commonGrasExamples, dailyValues, findCategoryLimits, findLimits,
  htmlToText, inScope, makeLimit, parseEcfrPart, parseInventory, parseNotGras, parseSweetenerAdis, plain, sectionRows,
  seedSql, sentences, spiceAliases, tableLimits,
} from "../scripts/fda-parse.ts";
import type { Section } from "../scripts/fda-parse.ts";
import { D1FdaLimits, MemoryFdaLimits, getFdaLimits } from "../src/fda.ts";
import type { FdaAlias, FdaLimit } from "../src/fda.ts";
import type { D1Like } from "../src/store.ts";

const fx = (f: string) => readFileSync(join(import.meta.dirname, "fixtures", "fda", f), "utf8");

// The excerpt file mixes parts; parse it once per part label so sectionRows applies the right rules.
const xml = fx("ecfr-sections.xml");
function section(num: string): Section {
  const part = num.split(".")[0];
  const s = parseEcfrPart(xml, part).find((x) => x.number === num);
  assert.ok(s, `fixture has § ${num}`);
  return s;
}

test("plain(): entities, footnote <sup> dropped, subscripts joined", () => {
  assert.equal(plain("Vitamin B<sub>6</sub>"), "Vitamin B6");
  assert.equal(plain("NaHCO<E T=\"52\">3</E> &#x2265; 4 &amp; up"), "NaHCO3 ≥ 4 & up");
  assert.equal(plain("<sup>1</sup> 78"), "78");
});

test("sentences() keeps decimals and 'CAS Reg. No.' together", () => {
  const s = sentences("Benzoic acid (CAS Reg. No. 65-85-0) is used. Current usage results in a maximum level of 0.1 percent in food.");
  assert.equal(s.length, 2);
  assert.match(s[1], /0\.1 percent/);
});

test("eCFR parse: headings, subparts, tables, pending amendments", () => {
  const red3 = section("74.303");
  assert.equal(red3.heading, "FD&C Red No. 3");
  assert.equal(red3.subpart, "A");
  assert.deepEqual(red3.pendingAmendments, ["90 FR 4634, Jan. 16, 2025"]);
  assert.equal(inScope(red3), true);
  assert.equal(inScope(section("74.1303")), false, "drug-use color listings (subpart B) are out of scope");
  assert.equal(section("172.110").tables[0].rows[0][0], "Food");
});

test("sodium benzoate: GMP with stated current-usage maximum of 0.1 percent", () => {
  const rows = sectionRows(section("184.1733"));
  assert.equal(rows.length, 1);
  assert.equal(rows[0].limit_type, "max_in_food");
  assert.equal(rows[0].amount, 0.1);
  assert.equal(rows[0].unit, "%");
  assert.match(rows[0].notes!, /good manufacturing practice/i);
});

test("'no limitation other than current good manufacturing practice' -> gmp, amount null", () => {
  const rows = sectionRows(section("184.1736"));
  assert.deepEqual(rows.map((r) => [r.display_name, r.limit_type, r.amount]), [["Sodium bicarbonate", "gmp", null]]);
});

test("category list sentence -> one row per food category", () => {
  const rows = sectionRows(section("184.1007"));
  const baked = rows.find((r) => r.applies_to === "baked goods");
  assert.equal(baked?.amount, 0.003);
  assert.equal(rows.find((r) => r.applies_to === "all other food categories")?.amount, 0.0005);
  assert.ok(rows.every((r) => r.limit_type === "max_in_food"));
  assert.ok(!rows.some((r) => r.amount === 10 || r.amount === 3), "spec numbers (heavy metals, arsenic) are not limits");
});

test("table with a bare 'Percent' column and '.25' values (locust bean gum)", () => {
  const rows = sectionRows(section("184.1343"));
  assert.equal(rows.find((r) => r.applies_to === "Beverages and beverage bases, nonalcoholic")?.amount, 0.25);
  assert.equal(rows.find((r) => r.applies_to === "Cheeses")?.amount, 0.8);
});

test("BHA: per-food ppm table", () => {
  const rows = tableLimits(section("172.110").tables[0]);
  assert.deepEqual(rows.find((r) => r.category === "Active dry yeast"), {
    category: "Active dry yeast", amount: 1000, unit: "ppm", gmp: false, cell: "1,000",
  });
});

test("sodium nitrite: nitrate's 500 ppm in the same sentence is not attributed to nitrite", () => {
  const rows = sectionRows(section("172.175"));
  assert.deepEqual([...new Set(rows.map((r) => r.amount))].sort((a, b) => a! - b!), [10, 200]);
  assert.ok(aboutOtherSubstance("so that the level of sodium nitrite does not exceed 200 parts per million and the level of sodium nitrate ", "Sodium nitrite"));
  assert.ok(!aboutOtherSubstance("so that the level of sodium nitrite ", "Sodium nitrite"));
});

test("TBHQ: 0.02 percent of the oil or fat content", () => {
  const rows = sectionRows(section("172.185"));
  assert.equal(rows.length, 1);
  assert.equal(rows[0].amount, 0.02);
  assert.match(rows[0].applies_to!, /oil or fat content/);
});

test("neotame: the L-leucine lubricant limit is not neotame's", () => {
  assert.ok(!sectionRows(section("172.829")).some((r) => r.amount === 3.5));
});

test("GRAS tolerance (caffeine 0.02 percent in cola-type beverages)", () => {
  const [row] = sectionRows(section("182.1180"));
  assert.equal(row.amount, 0.02);
  assert.equal(row.applies_to, "cola-type beverages");
  const bha = sectionRows(section("182.3169"));
  assert.equal(bha[0].amount, 0.02);
});

test("color additive: uses paragraph only (spec lead/arsenic ignored), certified note", () => {
  const rows = sectionRows(section("74.340"));
  assert.equal(rows.length, 1);
  assert.equal(rows[0].limit_type, "gmp");
  assert.match(rows[0].notes!, /^Certified color/);
  assert.deepEqual(certifiedColorAliases("FD&C Red No. 40", true), ["Red 40", "Red No 40", "Red #40", "FD&C Red 40", "Red 40 Lake"]);
  assert.deepEqual(certifiedColorAliases("Citrus Red No. 2", false), ["Citrus Red 2", "Citrus Red No 2", "Citrus Red #2"]);
});

test("part 189 -> prohibited", () => {
  const [row] = sectionRows(section("189.135"));
  assert.equal(row.limit_type, "prohibited");
  assert.equal(row.amount, null);
  assert.match(row.notes!, /adulterated/);
});

test("findLimits ignores spec lines and feed uses; findCategoryLimits needs 2+ categories", () => {
  assert.deepEqual(findLimits("Lead: Not to exceed 1.0 milligrams/kilogram determined by the method.", "x"), []);
  assert.deepEqual(findLimits("The quantity incorporated in the feed shall not exceed 4.41 milligrams per kilogram.", "x"), []);
  assert.deepEqual(findLimits("In carbonated beverages with juice content not to exceed 50 percent, in an amount not to exceed 250 parts per million.", "x").map((f) => f.amount), [250]);
  assert.deepEqual(findCategoryLimits("Current usage results in a maximum level of 0.1 percent in food."), []);
});

test("§ 101.9 Daily Values (adults and children ≥ 4 years)", () => {
  const raw = fx("ecfr-101-9-tables.xml");
  const sec = parseEcfrPart(raw, "101")[0];
  const dv = new Map(dailyValues(sec, raw).map((d) => [d.nutrient, d]));
  assert.deepEqual(dv.get("Sodium"), { nutrient: "Sodium", amount: 2300, unit: "mg", table: "DRV", basedOn2000: false });
  assert.deepEqual(dv.get("Added Sugars"), { nutrient: "Added Sugars", amount: 50, unit: "g", table: "DRV", basedOn2000: true });
  assert.equal(dv.get("Saturated fat")?.amount, 20);
  assert.equal(dv.get("Vitamin B12")?.amount, 2.4);
  assert.equal(dv.get("Vitamin A")?.unit, "mcg RAE");
  assert.equal(dv.get("Folate")?.unit, "mcg DFE");
  assert.equal(dv.has("Protein") && dv.get("Protein")!.table, "DRV", "RDI protein is N/A for adults; DRV protein is used");
});

test("FDA sweeteners page ADIs, incl. 'not specified' as null and not-GRAS stevia leaf", () => {
  const text = htmlToText(fx("sweeteners.html"));
  const adi = new Map(parseSweetenerAdis(text).map((a) => [a.name, a]));
  assert.equal(adi.get("Aspartame")?.amount, 50);
  assert.equal(adi.get("Sucralose")?.amount, 5);
  assert.equal(adi.get("Acesulfame potassium (Ace-K)")?.amount, 15);
  assert.equal(adi.get("Neotame")?.amount, 0.3);
  assert.equal(adi.get("Advantame")?.amount, 32.8);
  assert.equal(adi.get("Rebaudioside A")?.amount, 12);
  assert.equal(adi.get("Steviol glycosides")?.amount, 4);
  assert.equal(adi.get("monk fruit")?.amount, null);
  assert.equal(adi.get("thaumatin")?.amount, null);
  assert.ok([...adi.values()].every((a) => a.unit === "mg/kg bw/day"));
  assert.deepEqual(parseNotGras(text)?.names, ["Stevia leaf", "Crude stevia extracts"]);
  assert.match(parseNotGras(text)!.sentence, /import into the U\.S\. is not permitted/);
});

test("FDA inventory export: names, synonyms, regulation numbers", () => {
  const inv = new Map(parseInventory(fx("food-substances.csv")).map((e) => [e.substance, e]));
  const ace = inv.get("ACESULFAME POTASSIUM")!;
  assert.ok(ace.otherNames.includes("ACESULFAME K"));
  assert.deepEqual(ace.regs, ["172.800"]);
  assert.ok(inv.get("MONOSODIUM GLUTAMATE")!.otherNames.includes("MSG"));
  assert.ok(inv.get("FD&C RED NO. 40")!.otherNames.includes("ALLURA RED"));
});

test("182.1(a) examples and 182.10 spice names", () => {
  const sec: Section = {
    part: "182", subpart: "A", number: "182.1", heading: "Substances that are generally recognized as safe", tables: [], pendingAmendments: [],
    paragraphs: ["(a) It is impracticable to list all substances. However, by way of illustration, the Commissioner regards such common food ingredients as salt, pepper, vinegar, baking powder, and monosodium glutamate as safe for their intended use."],
  };
  assert.deepEqual(commonGrasExamples(sec)?.names, ["salt", "pepper", "vinegar", "baking powder", "monosodium glutamate"]);
  assert.deepEqual(spiceAliases("Basil, sweet"), ["sweet Basil", "Basil"]);
  assert.deepEqual(spiceAliases("Balm (lemon balm)"), ["lemon balm", "Balm"]);
});

// ---------- lookup ----------

const meta = { source_url: "https://www.ecfr.gov/current/title-21/section-184.1733", retrieved_at: "2026-11-07", snapshot: "s1" };
const benzoate = makeLimit(
  { display_name: "Sodium benzoate", limit_type: "max_in_food", amount: 0.1, unit: "%", applies_to: "in food", notes: null },
  { cfr: "21 CFR 184.1733", ...meta },
);
const red40 = makeLimit(
  { display_name: "FD&C Red No. 40", limit_type: "gmp", amount: null, unit: null, applies_to: null, notes: null },
  { cfr: "21 CFR 74.340", ...meta },
);
const aliases: FdaAlias[] = [
  { alias_key: "red 40", name_key: red40.name_key, alias: "Red 40", source: "21 CFR 101.22(k)(1) label name" },
  { alias_key: "benzoate of soda", name_key: "sodium benzoate", alias: "Benzoate of soda", source: "inventory" },
];

test("MemoryFdaLimits: by name, by alias, unknown names omitted", async () => {
  const store = new MemoryFdaLimits([benzoate, red40], aliases);
  const out = await store.lookup(["Sodium Benzoate", "RED 40", "benzoate of soda", "water"]);
  assert.deepEqual(out.get("sodium benzoate")?.map((r) => r.amount), [0.1]);
  assert.deepEqual(out.get("red 40")?.map((r) => r.cfr_citation), ["21 CFR 74.340"]);
  assert.equal(out.get("benzoate of soda")?.[0].id, benzoate.id);
  assert.equal(out.has("water"), false);
});

/** Tiny fake D1 that answers the two lookup queries from arrays. */
function fakeD1(limits: FdaLimit[], al: FdaAlias[]): D1Like & { queries: string[] } {
  const queries: string[] = [];
  return {
    queries,
    prepare(sql: string) {
      queries.push(sql);
      return {
        bind(...values: unknown[]) {
          const keys = new Set(values as string[]);
          return {
            async first<T>() {
              return null as T | null;
            },
            async all<T>() {
              const results = sql.includes("FROM fda_aliases")
                ? al.filter((a) => keys.has(a.alias_key))
                : limits.filter((r) => keys.has(r.name_key)).map((r) => ({ ...r, synonyms: JSON.stringify(r.synonyms) }));
              return { results: results as T[] };
            },
            async run() {
              return {};
            },
          };
        },
      };
    },
    async batch() {
      return [];
    },
  };
}

test("getFdaLimits (D1): same answers as memory; synonyms parsed back", async () => {
  const withSyn = { ...benzoate, synonyms: ["Benzoate of soda"] };
  const db = fakeD1([withSyn, red40], aliases);
  const out = await getFdaLimits(db, ["sodium benzoate", "Red 40", "nothing here"]);
  assert.deepEqual(out.get("sodium benzoate")?.[0].synonyms, ["Benzoate of soda"]);
  assert.equal(out.get("red 40")?.[0].display_name, "FD&C Red No. 40");
  assert.equal(out.size, 2);
  assert.equal(db.queries.length, 2);
  assert.ok(new D1FdaLimits(db));
});

test("seedSql: upserts, escapes quotes, drops older snapshots only in fda tables", () => {
  const odd = { ...benzoate, notes: "it's 0.1%" };
  const sql = seedSql([odd], aliases, "s1");
  assert.match(sql, /'it''s 0\.1%'/);
  assert.match(sql, /ON CONFLICT\(id\) DO UPDATE/);
  assert.match(sql, /DELETE FROM fda_limits WHERE snapshot <> 's1';/);
  assert.doesNotMatch(sql, /label_cache|ingredient_cache|card_candidates|DROP /);
});

test("checked-in snapshot: every row cites a source; amounts only where a number applies", () => {
  const snap = JSON.parse(readFileSync(join(import.meta.dirname, "..", "data", "fda-limits.json"), "utf8")) as { limits: FdaLimit[] };
  assert.ok(snap.limits.length > 300);
  for (const r of snap.limits) {
    assert.match(r.source_url, /^https:\/\/www\.(ecfr\.gov|fda\.gov|federalregister\.gov)\//, r.id);
    if (r.limit_type === "gmp" || r.limit_type === "prohibited") assert.equal(r.amount, null, r.id);
    if (r.limit_type === "max_in_food" || r.limit_type === "daily_value") assert.equal(typeof r.amount, "number", r.id);
    if (r.source_url.includes("ecfr.gov")) assert.ok(r.cfr_citation?.startsWith("21 CFR"), r.id);
  }
});
