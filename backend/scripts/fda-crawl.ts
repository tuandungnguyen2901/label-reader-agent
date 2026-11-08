// Builds the FDA ingredient-limits dataset from official US government sources.
//   npm run fda:crawl                 (uses cached downloads in data/raw/ when present)
//   npm run fda:crawl -- --refresh    (re-download everything)
//   npm run fda:crawl -- --offline    (cache only; fail if something is missing)
// Writes data/fda-limits.json (checked-in snapshot) and data/fda-seed.sql. Load with `npm run fda:seed -- --local`.
//
// Sources (all official):
//   eCFR API, title 21 parts 172, 180, 182, 184 (additives / GRAS), 73 + 74 subpart A (color additives for food),
//     189 subpart C (prohibited), 101 (§ 101.9 Daily Values, § 101.22(k)(1) color label names).
//   FDA "Aspartame and Other Sweeteners in Food" page (acceptable daily intakes).
//   FDA Substances Added to Food inventory export (synonyms, regulation numbers).
//   Federal Register API, only for amendments the eCFR text links as published but not yet in the text.
import { mkdir, readFile, stat, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { nameKey } from "../src/split.ts";
import type { FdaAlias, FdaLimit, FdaSnapshot } from "../src/fda.ts";
import {
  certifiedColorAliases, citation, clip, commonGrasExamples, dailyValues, ecfrSectionUrl, hash, htmlToText, inScope, makeLimit,
  parseEcfrPart, parseInventory, parseNotGras, parseSweetenerAdis, sectionRows, seedSql, spiceRows, tidyName, usableAlias,
} from "./fda-parse.ts";
import type { Section } from "./fda-parse.ts";

const UA = "LabelReader-dataset/1.0";
const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const DATA = join(ROOT, "data");
const RAW = join(DATA, "raw");
const args = new Set(process.argv.slice(2));
const REFRESH = args.has("--refresh");
const OFFLINE = args.has("--offline");
const CONCURRENCY = 2;
const PAUSE_MS = 500;

const ECFR = "https://www.ecfr.gov/api/versioner/v1";
const SWEETENERS_URL = "https://www.fda.gov/food/food-additives-petitions/aspartame-and-other-sweeteners-food";
const INVENTORY_PAGE = "https://www.hfpappexternal.fda.gov/scripts/fdcc/?set=FoodSubstances";
const INVENTORY_EXPORT = "https://www.hfpappexternal.fda.gov/scripts/fdcc/cfc/XMLService.cfm?method=downloadxls&set=FoodSubstances";
const FR_API = "https://www.federalregister.gov/api/v1/documents.json";

const ADDITIVE_PARTS = ["172", "180", "182", "184", "73", "74", "189"];
const ALL_PARTS = [...ADDITIVE_PARTS, "101"];

interface Fetched {
  text: string;
  retrieved_at: string; // YYYY-MM-DD
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** Download once into data/raw/<file> (+ .meta.json); later runs reuse it unless --refresh. */
async function cached(url: string, file: string): Promise<Fetched> {
  const path = join(RAW, file);
  const meta = path + ".meta.json";
  if (!REFRESH && existsSync(path) && existsSync(meta)) {
    const m = JSON.parse(await readFile(meta, "utf8")) as { retrieved_at: string };
    return { text: await readFile(path, "utf8"), retrieved_at: m.retrieved_at };
  }
  if (OFFLINE) throw new Error(`--offline and not cached: ${url}`);
  let last: unknown;
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      // eCFR refuses uncompressed responses; fetch() sends Accept-Encoding and decompresses.
      const res = await fetch(url, { headers: { "User-Agent": UA, Accept: "*/*", "Accept-Encoding": "gzip, deflate, br" } });
      if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
      const text = await res.text();
      const retrieved_at = new Date().toISOString().slice(0, 10);
      await mkdir(dirname(path), { recursive: true });
      await writeFile(path, text);
      await writeFile(meta, JSON.stringify({ url, retrieved_at, bytes: text.length }, null, 2));
      await sleep(PAUSE_MS);
      return { text, retrieved_at };
    } catch (e) {
      last = e;
      await sleep(1000 * (attempt + 1));
    }
  }
  throw last;
}

/** Small worker pool so we never hit a server with more than CONCURRENCY requests at once. */
async function pool<T, R>(items: T[], fn: (t: T) => Promise<R>): Promise<R[]> {
  const out: R[] = new Array(items.length);
  let next = 0;
  await Promise.all(
    Array.from({ length: Math.min(CONCURRENCY, items.length) }, async () => {
      while (next < items.length) {
        const i = next++;
        out[i] = await fn(items[i]);
      }
    }),
  );
  return out;
}

type SourceStatus = FdaSnapshot["sources"][number];

async function tryFetch(name: string, url: string, file: string, sources: SourceStatus[]): Promise<Fetched | null> {
  try {
    const f = await cached(url, file);
    sources.push({ name, url, retrieved_at: f.retrieved_at, ok: true });
    return f;
  } catch (e) {
    sources.push({ name, url, retrieved_at: null, ok: false, note: String((e as Error).message ?? e) });
    console.warn(`! ${name}: ${(e as Error).message ?? e}`);
    return null;
  }
}

const MONTHS: Record<string, string> = {
  jan: "01", feb: "02", mar: "03", apr: "04", may: "05", jun: "06", jul: "07", aug: "08", sep: "09", oct: "10", nov: "11", dec: "12",
};

/** "90 FR 4634, Jan. 16, 2025" -> { cite: "90 FR 4634", date: "2025-01-16" } */
function parseAmendment(s: string): { cite: string; date: string } | null {
  const m = /^(\d+ FR \d+),\s*([A-Za-z]{3})[a-z]*\.?\s+(\d{1,2}),\s*(\d{4})/.exec(s);
  if (!m) return null;
  const mm = MONTHS[m[2].toLowerCase()];
  return mm ? { cite: m[1], date: `${m[4]}-${mm}-${m[3].padStart(2, "0")}` } : null;
}

async function main() {
  await mkdir(RAW, { recursive: true });
  const sources: SourceStatus[] = [];

  // ---- eCFR ----
  const titles = await tryFetch("eCFR titles", `${ECFR}/titles.json`, "ecfr-titles.json", sources);
  if (!titles) throw new Error("eCFR unreachable; nothing to build from.");
  const t21 = (JSON.parse(titles.text).titles as { number: number; latest_issue_date: string }[]).find((t) => t.number === 21);
  if (!t21) throw new Error("eCFR: title 21 missing");
  const date = t21.latest_issue_date;
  console.log(`eCFR title 21 as of ${date}`);

  const parts = await pool(ALL_PARTS, async (p) => ({
    part: p,
    doc: await tryFetch(`eCFR 21 CFR part ${p}`, `${ECFR}/full/${date}/title-21.xml?part=${p}`, `ecfr-${date}-part-${p}.xml`, sources),
  }));
  const sections = new Map<string, Section>();
  const rawXml = new Map<string, string>();
  const partDate = new Map<string, string>();
  for (const { part, doc } of parts) {
    if (!doc) continue;
    rawXml.set(part, doc.text);
    partDate.set(part, doc.retrieved_at);
    for (const s of parseEcfrPart(doc.text, part)) sections.set(s.number, s);
  }

  const [sweet, inventoryRaw] = [
    await tryFetch("FDA sweeteners page (ADIs)", SWEETENERS_URL, "fda-sweeteners.html", sources),
    await tryFetch("FDA Substances Added to Food inventory", INVENTORY_EXPORT, "fda-food-substances.csv", sources),
  ];

  const limits: FdaLimit[] = [];
  const aliases: FdaAlias[] = [];
  const snapshotPending = "pending";
  /** Section number -> name_key of the rows it produced. */
  const sectionKey = new Map<string, string>();
  /** Section number -> every key that names the section's own subject (heading, its parts, label names). */
  const sectionNames = new Map<string, Set<string>>();
  const nameSection = (num: string, ...names: string[]) => {
    if (!sectionNames.has(num)) sectionNames.set(num, new Set());
    for (const n of names) if (n) sectionNames.get(num)!.add(nameKey(n));
  };

  const inventory = inventoryRaw ? parseInventory(inventoryRaw.text) : [];
  if (inventoryRaw) console.log(`inventory: ${inventory.length} substances`);
  const inventoryKeys = new Set(inventory.flatMap((e) => [e.substance, ...e.otherNames].map(nameKey)));
  const addAlias = (alias: string, target: string, source: string) => {
    const k = usableAlias(alias);
    if (!k || k === target) return;
    aliases.push({ alias_key: k, name_key: target, alias: alias.trim(), source });
  };

  // ---- additive / GRAS / color / prohibited sections ----
  const colorRule = /not necessary to include the “FD&C” prefix or the term “No\.”/.test(
    (rawXml.get("101") ?? "").replace(/&#x201C;/g, "“").replace(/&#x201D;/g, "”").replace(/&amp;/g, "&"),
  );
  if (!colorRule) console.warn("! 21 CFR 101.22(k)(1) wording not found; skipping 'Red 40' style aliases");

  for (const sec of sections.values()) {
    if (!ADDITIVE_PARTS.includes(sec.part)) continue;
    const url = ecfrSectionUrl(sec.number);
    const retrieved_at = partDate.get(sec.part)!;
    if (sec.number === "182.1") {
      const ex = commonGrasExamples(sec);
      if (!ex) console.warn("! 21 CFR 182.1(a) examples sentence not found");
      for (const n of ex?.names ?? []) {
        limits.push(
          makeLimit(
            {
              display_name: n.charAt(0).toUpperCase() + n.slice(1),
              limit_type: "gmp",
              amount: null,
              unit: null,
              applies_to: null,
              notes: clip(ex!.sentence, 240),
            },
            { cfr: "21 CFR 182.1(a)", source_url: url, retrieved_at, snapshot: snapshotPending },
          ),
        );
      }
      continue;
    }
    if (sec.number === "182.10") {
      for (const sp of spiceRows(sec)) {
        const row = makeLimit(
          {
            display_name: sp.name,
            limit_type: "gmp",
            amount: null,
            unit: null,
            applies_to: "spice, natural seasoning or flavoring",
            notes: "Listed as generally recognized as safe for its intended use (spices and natural seasonings).",
          },
          { cfr: citation(sec.number), source_url: url, retrieved_at, snapshot: snapshotPending },
        );
        limits.push(row);
        for (const a of sp.aliases) addAlias(a, row.name_key, "21 CFR 182.10 name");
      }
      continue;
    }
    if (!inScope(sec)) continue;
    const drafts = sectionRows(sec);
    if (!drafts.length) continue;
    const key = nameKey(sec.heading);
    sectionKey.set(sec.number, key);
    nameSection(sec.number, sec.heading);
    for (const d of drafts) limits.push(makeLimit(d, { cfr: citation(sec.number), source_url: url, retrieved_at, snapshot: snapshotPending }));

    // "Natamycin (pimaricin)", "Acacia (gum arabic)" -> both names.
    const paren = /^(.*?)\s*\(([^)]+)\)$/.exec(sec.heading);
    if (paren) {
      addAlias(paren[1], key, `${citation(sec.number)} heading`);
      nameSection(sec.number, paren[1]);
      // The bracketed part is a second name only when it is an abbreviation or FDA's inventory also uses it as a
      // name; otherwise it is a qualifier ("(sodium)", "(bovine liver)", "(mean molecular weight ...)").
      const inner = paren[2].trim();
      const abbr = /^[A-Z0-9-]{3,}$/.test(inner);
      if (!/\d/.test(inner) || abbr) {
        if (abbr || inventoryKeys.has(nameKey(inner))) {
          addAlias(inner, key, `${citation(sec.number)} heading`);
          nameSection(sec.number, inner);
        }
      }
    }
    // "Cochineal extract; carmine" -> both names.
    if (sec.heading.includes(";")) {
      for (const a of sec.heading.split(/\s*;\s*/)) {
        addAlias(a, key, `${citation(sec.number)} heading`);
        nameSection(sec.number, a);
      }
    }
    // "Locust (carob) bean gum" -> "Locust bean gum", "Carob bean gum".
    const mid = /^(.+?)\s*\(([^)]+)\)\s+(.+)$/.exec(sec.heading);
    if (mid && !/\d/.test(mid[2])) {
      for (const a of [`${mid[1]} ${mid[3]}`, `${mid[2]} ${mid[3]}`]) {
        addAlias(a, key, `${citation(sec.number)} heading`);
        nameSection(sec.number, a);
      }
    }
    if (colorRule && sec.part === "74") {
      const lakes = sec.paragraphs.some((p) => /includes lakes/i.test(p));
      for (const a of certifiedColorAliases(sec.heading, lakes)) {
        addAlias(a, key, "21 CFR 101.22(k)(1) label name");
        nameSection(sec.number, a);
      }
    }

    // Amendments the eCFR links as published but not yet in this text (e.g. a revocation with a future date).
    for (const am of sec.pendingAmendments) {
      const p = parseAmendment(am);
      if (!p) continue;
      const q =
        `${FR_API}?conditions[publication_date][is]=${p.date}&conditions[term]=${encodeURIComponent(`"${sec.heading}"`)}` +
        "&conditions[type][]=RULE&fields[]=title&fields[]=html_url&fields[]=effective_on&fields[]=citation";
      const fr = await tryFetch(`Federal Register ${p.cite}`, q, `fr-${hash(q)}.json`, sources);
      const docs = fr ? ((JSON.parse(fr.text).results ?? []) as { title: string; html_url: string; effective_on: string | null; citation: string }[]) : [];
      const doc = docs.length === 1 ? docs[0] : null;
      const note = doc
        ? `Amendment ${doc.citation} (${p.date}): ${doc.title}${doc.effective_on ? `; effective ${doc.effective_on}` : ""}.`
        : `An amendment was published at ${am}; not yet reflected in this text.`;
      for (const r of limits.filter((r) => r.cfr_citation === citation(sec.number))) r.notes = clip(`${r.notes ?? ""} ${note}`.trim(), 400);
      if (doc && /revok/i.test(doc.title)) {
        limits.push(
          makeLimit(
            {
              display_name: sec.heading,
              limit_type: "prohibited",
              amount: null,
              unit: null,
              applies_to: doc.effective_on ? `food, from ${doc.effective_on}` : "food",
              notes: clip(doc.title, 240),
            },
            { cfr: `${citation(sec.number)}; ${doc.citation}`, source_url: doc.html_url, retrieved_at: fr!.retrieved_at, snapshot: snapshotPending },
          ),
        );
      }
    }
  }

  // ---- Daily Values (21 CFR 101.9) ----
  const dvSec = sections.get("101.9");
  if (dvSec) {
    const xml = rawXml.get("101")!;
    const start = xml.indexOf('<DIV8 N="101.9"');
    const raw = xml.slice(start, xml.indexOf("</DIV8>", start));
    for (const dv of dailyValues(dvSec, raw)) {
      limits.push(
        makeLimit(
          {
            display_name: dv.nutrient,
            limit_type: "daily_value",
            amount: dv.amount,
            unit: dv.unit,
            applies_to: dv.basedOn2000 ? "adults and children 4 years and older (2,000 calorie reference)" : "adults and children 4 years and older",
            notes: `Daily Value (${dv.table}) used for % DV on the Nutrition Facts label; a reference amount, not a legal limit.`,
          },
          {
            cfr: dv.table === "RDI" ? "21 CFR 101.9(c)(8)(iv)" : "21 CFR 101.9(c)(9)",
            source_url: ecfrSectionUrl("101.9"),
            retrieved_at: partDate.get("101")!,
            snapshot: snapshotPending,
          },
        ),
      );
    }
  }

  // ---- ADIs (FDA sweeteners page) ----
  if (sweet) {
    const adis = parseSweetenerAdis(htmlToText(sweet.text));
    if (!adis.length) console.warn("! sweeteners page: no ADIs parsed (layout changed?)");
    // Link each ADI to the sweetener's own listing in 21 CFR when one exists (matched by name, not hard-coded).
    const listing = (n: string) => {
      const k = nameKey(n);
      for (const s of sections.values()) {
        if (!["172", "180"].includes(s.part)) continue;
        const h = nameKey(s.heading);
        if (h === k || h.startsWith(k + " ")) return s.number;
      }
      return null;
    };
    for (const a of adis) {
      const paren = /^(.*?)\s*\(([^)]+)\)$/.exec(a.name);
      const display = tidyName(paren ? paren[1] : a.name).replace(/^./, (c) => c.toUpperCase());
      const sec = listing(display);
      const row = makeLimit(
        {
          display_name: display,
          limit_type: "adi",
          amount: a.amount,
          unit: a.unit,
          applies_to: "per kg of body weight per day, lifetime",
          notes: a.note,
        },
        { cfr: sec ? citation(sec) : null, source_url: SWEETENERS_URL, retrieved_at: sweet.retrieved_at, snapshot: snapshotPending },
      );
      limits.push(row);
      if (paren) addAlias(paren[2], row.name_key, "FDA sweeteners page");
      if (sec) {
        const target = sectionKey.get(sec);
        if (target && target !== row.name_key) addAlias(display, target, "FDA sweeteners page");
      }
    }
  }

  if (sweet) {
    const ng = parseNotGras(htmlToText(sweet.text));
    if (!ng) console.warn("! sweeteners page: 'not considered GRAS' sentence not found");
    for (const n of ng?.names ?? []) {
      limits.push(
        makeLimit(
          { display_name: n, limit_type: "other", amount: null, unit: null, applies_to: "not GRAS (FDA statement)", notes: clip(ng!.sentence, 240) },
          { cfr: null, source_url: SWEETENERS_URL, retrieved_at: sweet.retrieved_at, snapshot: snapshotPending },
        ),
      );
    }
  }

  // ---- Synonyms from the FDA inventory ----
  // An inventory entry lists every regulation that mentions the substance (sodium nitrite also points at the
  // anticaking-agent section for sodium nitrite). Link it only to sections whose subject it names.
  const rowKeys = new Set(limits.map((r) => r.name_key));
  if (inventoryRaw) {
    for (const e of inventory) {
      const names = [e.substance, ...e.otherNames];
      const keys = new Set(names.map(nameKey));
      const targets = new Set<string>();
      // The entry's own name is a row's name (its regulation list is sometimes incomplete, e.g. FD&C Red No. 40).
      if (rowKeys.has(nameKey(e.substance))) targets.add(nameKey(e.substance));
      for (const r of e.regs) {
        const target = sectionKey.get(r);
        const subject = sectionNames.get(r);
        if (target && subject && [...subject].some((k) => keys.has(k))) targets.add(target);
      }
      for (const target of targets) {
        for (const n of names) addAlias(tidyName(n), target, "FDA Substances Added to Food inventory");
      }
    }
  } else {
    sources.push({ name: "FDA inventory page", url: INVENTORY_PAGE, retrieved_at: null, ok: false });
  }

  // ---- finish ----
  const aliasMap = new Map<string, FdaAlias>();
  for (const a of aliases) if (!aliasMap.has(`${a.alias_key}|${a.name_key}`)) aliasMap.set(`${a.alias_key}|${a.name_key}`, a);
  const finalAliases = [...aliasMap.values()].sort((a, b) => a.alias_key.localeCompare(b.alias_key) || a.name_key.localeCompare(b.name_key));

  const byId = new Map<string, FdaLimit>();
  for (const r of limits) byId.set(r.id, r);
  const synonyms = new Map<string, Set<string>>();
  for (const a of finalAliases) {
    if (!synonyms.has(a.name_key)) synonyms.set(a.name_key, new Set());
    synonyms.get(a.name_key)!.add(a.alias);
  }
  const finalLimits = [...byId.values()].sort((a, b) => a.name_key.localeCompare(b.name_key) || a.id.localeCompare(b.id));
  for (const r of finalLimits) r.synonyms = [...(synonyms.get(r.name_key) ?? [])].sort((a, b) => a.length - b.length).slice(0, 12);

  const snapshot = `fda-${date}-${hash(JSON.stringify([finalLimits, finalAliases]))}`;
  for (const r of finalLimits) r.snapshot = snapshot;

  const out: FdaSnapshot = {
    snapshot,
    generated_at: new Date().toISOString().slice(0, 10),
    sources: sources.filter((s, i, all) => !s.name.startsWith("Federal Register") || all.findIndex((x) => x.url === s.url) === i),
    limits: finalLimits,
    aliases: finalAliases,
  };
  await writeFile(join(DATA, "fda-limits.json"), JSON.stringify(out, null, 1) + "\n");
  await writeFile(join(DATA, "fda-seed.sql"), seedSql(finalLimits, finalAliases, snapshot));

  const counts: Record<string, number> = {};
  for (const r of finalLimits) counts[r.limit_type] = (counts[r.limit_type] ?? 0) + 1;
  console.log(`snapshot ${snapshot}: ${finalLimits.length} rows, ${finalAliases.length} aliases`, counts);
  const failed = sources.filter((s) => !s.ok);
  if (failed.length) console.warn("failed sources:", failed.map((s) => `${s.name}: ${s.note}`).join("; "));
  const size = (await stat(join(DATA, "fda-limits.json"))).size;
  console.log(`wrote data/fda-limits.json (${Math.round(size / 1024)} KB) and data/fda-seed.sql`);
}

await main();
