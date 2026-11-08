// Pure parsers for the FDA ingredient-limits dataset (no network, no file system).
// Used by scripts/fda-crawl.ts and by test/fda.test.ts on saved fixture snippets.
//
// Rule for every parser here: numbers come only from the source text. When a source states no number,
// the row carries amount = null and the limit type that applies (gmp, prohibited, other, adi).
import { isCacheableName, nameKey } from "../src/split.ts";
import type { FdaAlias, FdaLimit, LimitType } from "../src/fda.ts";

// ---------- text helpers ----------

const NAMED: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " ", diams: "♦" };

export function decodeEntities(s: string): string {
  return s.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e: string) => {
    if (e[0] === "#") {
      const code = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      return Number.isFinite(code) ? String.fromCodePoint(code) : m;
    }
    return NAMED[e.toLowerCase()] ?? m;
  });
}

/** Markup -> plain text. Footnote markers (<sup>) are dropped so "<sup>1</sup> 78" reads "78". */
export function plain(html: string): string {
  // <E> marks italics/subscripts inside words ("Vitamin B<E>6</E>", "NaHCO<E>3</E>"): remove without a space.
  return decodeEntities(html.replace(/<sup>.*?<\/sup>/gis, " ").replace(/<\/?(?:E|sub)\b[^>]*>/gi, "").replace(/<[^>]+>/g, " "))
    .replace(/\s+/g, " ")
    .trim();
}

/** Shorten to `max` characters on a word boundary. */
export function clip(s: string, max = 240): string {
  if (s.length <= max) return s;
  const cut = s.slice(0, max - 1);
  return cut.slice(0, Math.max(cut.lastIndexOf(" "), max - 40)).replace(/[\s,;:]+$/, "") + "…";
}

/** Sentences: split after . or ; followed by a space and a capital or "(" (keeps "0.02", "CAS Reg. No. 1", "§ 170.3"). */
export function sentences(text: string): string[] {
  return text
    .split(/(?<=[.;])(?<!\b(?:Reg|No|Nos|Ed|St|Co|Inc|pp|Vol|ed)\.)\s+(?=[A-Z(])/)
    .map((s) => s.trim())
    .filter(Boolean);
}

/** Small FNV-1a hash for stable row ids. */
export function hash(s: string): string {
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return (h >>> 0).toString(16).padStart(8, "0");
}

// ---------- eCFR XML ----------

export interface Section {
  part: string;
  subpart: string | null;
  number: string; // "184.1733"
  heading: string; // "Sodium benzoate"
  paragraphs: string[]; // plain text, in order (tables excluded)
  tables: Table[];
  /** "90 FR 4634, Jan. 16, 2025" from the eCFR "Link to an amendment published at ..." notes. */
  pendingAmendments: string[];
}

export interface Table {
  /** Plain text of the paragraph just before the table (gives its context, e.g. "with disodium EDTA ..."). */
  intro: string;
  rows: string[][];
}

export function ecfrSectionUrl(number: string): string {
  return `https://www.ecfr.gov/current/title-21/section-${number}`;
}

export const citation = (number: string) => `21 CFR ${number}`;

function parseTable(html: string): string[][] {
  return [...html.matchAll(/<TR[^>]*>(.*?)<\/TR>/gis)]
    .map((r) => [...r[1].matchAll(/<T[DH][^>]*>(.*?)<\/T[DH]>/gis)].map((c) => plain(c[1])))
    .filter((r) => r.some((c) => c));
}

/** Splits an eCFR "full" XML document (one part) into sections, tracking the subpart each is in. */
export function parseEcfrPart(xml: string, part: string): Section[] {
  const out: Section[] = [];
  const marks = [...xml.matchAll(/<DIV([68]) N="([^"]+)"[^>]*>/g)];
  let subpart: string | null = null;
  for (let i = 0; i < marks.length; i++) {
    const m = marks[i];
    if (m[1] === "6") {
      subpart = m[2];
      continue;
    }
    const start = m.index! + m[0].length;
    const end = xml.indexOf("</DIV8>", start);
    const body = xml.slice(start, end < 0 ? undefined : end);
    const headRaw = /<HEAD>(.*?)<\/HEAD>/is.exec(body)?.[1] ?? "";
    const heading = plain(headRaw)
      .replace(/^§+\s*[\d.]+[a-z]?\s*/, "")
      .replace(/\.$/, "")
      .trim();
    const paragraphs: string[] = [];
    const tables: Table[] = [];
    const pendingAmendments: string[] = [];
    let lastPara = "";
    for (const blk of body.matchAll(/<(P|FP)\b[^>]*>(.*?)<\/\1>|<TABLE\b.*?<\/TABLE>|amendment published at ([^<]+)/gis)) {
      if (blk[3]) {
        pendingAmendments.push(plain(blk[3]).replace(/\.$/, ""));
      } else if (blk[1]) {
        const t = plain(blk[2]);
        if (t) {
          paragraphs.push(t);
          lastPara = t;
        }
      } else {
        tables.push({ intro: lastPara, rows: parseTable(blk[0]) });
      }
    }
    out.push({ part, subpart, number: m[2], heading, paragraphs, tables, pendingAmendments });
  }
  return out;
}

// ---------- limit phrases ----------

export interface Found {
  amount: number;
  unit: string;
  basis: string; // text right after the number, e.g. "of the oil or fat content of the food"
  sentence: string;
}

const NUM = String.raw`(\d[\d,]*(?:\.\d+)?|\.\d+)`;
const UNIT = String.raw`(percent|parts? per million|ppm|parts? per billion|ppb|milligrams?|mg|micrograms?|mcg|grams?|g|IU|International Units?|part)`;
const PER = String.raw`(\s*(?:\bper\s+|/\s*)(?:(?:each|a|an|one)\s+|\d[\d,]*\s*)?(?:pound|kilogram|fluid ounce|ounce|serving|expected serving|liter|100 grams|100 g|100 parts|1,000 calories|day|gallon|ton|kg|lb|ml|milliliter|100 milliliters|tablet|capsule|stick|piece|mL|grams?|g)s?\b)?`;
const LIMIT_RE = new RegExp(
  String.raw`\b(?:not to exceed|does not exceed|do not exceed|will not exceed|shall not exceed|not exceeding|not in excess of|not more than|no more than|not over|not greater than|up to|maximum (?:use |usage )?(?:level|amount|concentration)s?(?:, as served,)?(?: of)?)\s+(?:a total of\s+|that of\s+)?` +
    NUM +
    String.raw`\s*` +
    UNIT +
    String.raw`\b` +
    PER,
  "gi",
);

/** Words that mark a specification (purity/identity), not a use limit. */
const SPEC_RE =
  /\b(arsenic|lead \(|lead,|heavy metals|mercury|cadmium|assay|specifications?|purity|impurit|melting|boiling|viscosity|molecular weight|residue on ignition|loss on drying|refractive|optical rotation|acid value|iodine value|saponification|peroxide value|hydroxyl value|identification|solubility|free (fatty acid|glycerin|acid)|monomer|residual|ash\b|moisture|water content|water-insoluble|volatile matter|sulfated ash|subsidiary colors?|total colou?r|intermediates|unreacted|degree of|contains? (?:not|no) (?:less|more)|minimum|is not less than|content of not|by the assay|nitrogen content|protein content|polymer|chain length|particle|mesh|ethylene oxide content|dioxane|ph of|extractable|soluble in|insoluble|food chemicals codex|official method|method described|limit test|residues?\b|fluoride|boron|component fatty acids|erucic)/i;
/** Specification list lines: "Lead: Not to exceed 1.0 mg/kg", "Not more than 3 parts per million as determined by ...". */
const SPEC_LINE_RE = /^(?:\([a-z0-9]+\)\s*)?(?:not more than|lead\b|arsenic\b|fat content|chemically\b)/i;
/** "with juice content not to exceed 50 percent": a condition on the food, not a limit on the ingredient. */
const CONDITION_RE = /\b(?:juice|fat|moisture|alcohol|sugar|protein|water|solids) content\s*$/i;

/** Animal feed uses (color additives in chicken or fish feed) are not about human food labels. */
const FEED_RE = /\b(feed|feeds|animal|broiler|salmonid|dog|cat foods|pet foods?)\b/i;

const USE_RE =
  /\b(used|use|added|intended|in food|foods?\b|beverages?|finished|served|product|flour|fat|oil|dough|meat|poultry|fish|candy|gum|cereal|bread|baked|juice|milk|cheese|salt|consumption|daily|serving)\b/i;

export function normUnit(u: string, per: string | undefined): string {
  const l = u.toLowerCase();
  let base =
    /^(iu|international units?)$/.test(l)
      ? "IU"
      : l === "percent"
      ? "%"
      : /million|ppm/.test(l)
        ? "ppm"
        : /billion|ppb/.test(l)
          ? "ppb"
          : /^milligram|^mg$/.test(l)
            ? "mg"
            : /^microgram|^mcg$/.test(l)
              ? "mcg"
              : /^gram|^g$/.test(l)
                ? "g"
                : l;
  if (per) base += " per " + per.replace(/^\s*(per\s+|\/\s*)/i, "").trim().toLowerCase();
  return base;
}

const toNumber = (s: string) => Number(s.replace(/,/g, ""));

/** Trailing qualifier after a number: "of the fat or oil content ..." up to the clause end. */
function basisAfter(text: string, at: number): string {
  const rest = text.slice(at);
  const stop = rest.search(/;|\.(\s|$)|,? (?:and|or|except|provided|when|if) (?:the )?(?:level|amount|quantity)\b|, (?:and|or|except|provided|when|if)\b/);
  return clip((stop < 0 ? rest : rest.slice(0, stop)).replace(/^[\s,]+/, "").trim(), 140);
}

const GENERIC_SUBJECT = /\b(additive|additives|ingredient|ingredients|substance|color|antioxidants?|mixture|preparation)\b|^(it|they|this|which|that|there|he|she)$/i;
const SUBJECT_RE =
  /(?:level|amount|quantity|concentration|content|intake|use) of (?:the |total )?([a-z][a-z0-9 ,'\-]{1,60}?)(?:\s+(?:does|do|shall|will|is|are|not|to|in|from)\b|\s*$)/gi;

/**
 * True when the words just before a number name a different substance than `subject`
 * ("... and the level of sodium nitrate does not exceed 500 ppm" inside the sodium nitrite section).
 */
/** "When neotame is used ..., L-leucine may be used as a lubricant ... at a level not to exceed 3.5 percent". */
const USED_SUBJECT_RE = /((?:[A-Z]-)?[A-Za-z][\w-]*(?: [a-z][\w-]*){0,2}) (?:may|shall) be (?:safely )?used\b/g;

export function aboutOtherSubstance(prefix: string, subject: string): boolean {
  const all = [...prefix.matchAll(SUBJECT_RE), ...prefix.matchAll(USED_SUBJECT_RE)].sort((a, b) => a.index! - b.index!);
  if (!all.length) return false;
  const found = nameKey(all[all.length - 1][1]).replace(/^(the|it|this|that|which|and|or|when) /, "");
  const want = nameKey(subject);
  if (!found || !want || GENERIC_SUBJECT.test(found)) return false;
  return !(found.includes(want) || want.includes(found) || want.split(" ").some((w) => w.length > 3 && found.includes(w) && !/^(sodium|potassium|calcium|acid)$/.test(w)));
}

/** Use-limit numbers in one sentence (spec and animal-feed sentences return nothing). */
export function findLimits(sentence: string, subject = ""): Found[] {
  if (SPEC_RE.test(sentence) || SPEC_LINE_RE.test(sentence) || FEED_RE.test(sentence) || !USE_RE.test(sentence)) return [];
  const out: Found[] = [];
  let prev = 0;
  for (const m of sentence.matchAll(LIMIT_RE)) {
    const amount = toNumber(m[1]);
    const prefix = sentence.slice(prev, m.index!);
    prev = m.index! + m[0].length;
    if (!Number.isFinite(amount)) continue;
    if (CONDITION_RE.test(prefix)) continue;
    if (subject && aboutOtherSubstance(sentence.slice(0, m.index!), subject)) continue;
    // "0.009 part of total L-cysteine per 100 parts of flour" -> parts per 100 parts = percent-like; keep words.
    const unit = m[2].toLowerCase() === "part" ? "parts per 100 parts" : normUnit(m[2], m[3]);
    out.push({ amount, unit, basis: basisAfter(sentence, m.index! + m[0].length), sentence });
  }
  return out;
}

export interface CategoryLimit {
  amount: number;
  unit: string;
  category: string;
}

/**
 * "Current good manufacturing practice results in a maximum level, as served, of 0.003 percent for baked goods as
 * defined in § 170.3(n)(1) of this chapter, 0.002 percent for alcoholic beverages ... and 0.0005 percent or less
 * for all other food categories." -> one entry per food category.
 */
export function findCategoryLimits(sentence: string): CategoryLimit[] {
  if (!/maximum level/i.test(sentence) || !/ for /i.test(sentence)) return [];
  const out: CategoryLimit[] = [];
  const re = new RegExp(
    NUM +
      String.raw`\s*` +
      UNIT +
      String.raw`(?: or less)? for ((?:(?!\d[\d.,]*\s*(?:percent|parts per million|ppm)).)+?)(?: as defined in §\s*170\.3\(n\)\(\d+\)(?: of this chapter)?|(?=[,;] (?:and )?\d)|(?=\.?$))`,
    "gi",
  );
  for (const m of sentence.matchAll(re)) {
    const category = m[3]
      .replace(/^(?:all )?(?:the )?/i, (x) => x)
      .replace(/[\s,;.]+$/, "")
      .replace(/^and /i, "")
      .trim();
    if (!category) continue;
    out.push({ amount: toNumber(m[1]), unit: normUnit(m[2], undefined), category: clip(category, 120) });
  }
  return out.length >= 2 ? out : [];
}

const GMP_RE =
  /no limitations? other than (?:current )?good manufacturing practice|in accordance with (?:current )?good manufacturing practice|not to exceed (?:current )?good manufacturing practice|in amounts? consistent with (?:current )?good manufacturing practice|(?:quantity|amount|level)s? (?:not (?:to exceed|in excess of|greater than) )?(?:that )?(?:reasonably )?(?:required|necessary) (?:to (?:accomplish|produce|achieve|effect)|for (?:an? )?(?:emulsifier|stabilizer|thickener|its intended))/i;

export const isGmpText = (s: string) => GMP_RE.test(s);

// ---------- tables ----------

/** "Soup and soup mixes, § 170.3(n)(40) of this chapter" -> "Soup and soup mixes". */
export function cleanCategory(s: string): string {
  return s
    .replace(/,?\s*(?:as defined in\s*)?§+\s*[\d.()a-z]+(?:\s*of this chapter)?/gi, "")
    .replace(/\s+and for\s+/gi, "; ")
    .replace(/\s+/g, " ")
    .replace(/[\s,;.]+$/, "")
    .trim();
}

export interface TableLimit {
  category: string;
  amount: number | null; // null when the cell says good manufacturing practice
  unit: string | null;
  gmp: boolean;
  cell: string;
}

/**
 * Tables of the form "Food/Category | Limitation (ppm) | ..." or "Category of food | Maximum level of use (percent)".
 * Returns nothing for tables that aren't use-limit tables (e.g. spice lists, specifications).
 */
export function tableLimits(t: Table): TableLimit[] {
  const headIdx = t.rows.findIndex((r) => r.length >= 2 && /food|category|product|use in/i.test(r[0]));
  if (headIdx < 0) return [];
  const head = t.rows[headIdx];
  const col = head.findIndex((h, i) => i > 0 && /limit|level|maximum|tolerance|not to exceed|^percent|^parts per million|^ppm/i.test(h));
  if (col < 0) return [];
  const headUnit = /(percent|parts per million|ppm|milligrams?|micrograms?|grams?)/i.exec(head[col])?.[1];
  const out: TableLimit[] = [];
  for (const r of t.rows.slice(headIdx + 1)) {
    if (r.length <= col) continue;
    const category = cleanCategory(r[0]);
    const cell = r[col];
    if (!category || !cell || /^do\.?$/i.test(cell)) continue;
    if (isGmpText(cell) || /good manufacturing practice/i.test(cell)) {
      out.push({ category, amount: null, unit: null, gmp: true, cell });
      continue;
    }
    const m = new RegExp("^(?:not to exceed\\s+)?" + NUM + "\\s*\\(?\\s*" + UNIT + "?\\b" + PER, "i").exec(cell);
    if (!m) continue;
    const unitWord = m[2] ?? headUnit;
    if (!unitWord) continue;
    out.push({ category, amount: toNumber(m[1]), unit: normUnit(unitWord, m[3]), gmp: false, cell });
  }
  return out;
}

// ---------- rows from a regulation section ----------

export interface RowDraft {
  display_name: string;
  limit_type: LimitType;
  amount: number | null;
  unit: string | null;
  applies_to: string | null;
  notes: string | null;
}

const CERTIFY_RE = /All batches of .+ shall be certified/i;

/** The "(c) Uses and restrictions" paragraphs of a color additive listing, up to "(d)". */
function colorUseParagraphs(sec: Section): string[] {
  const i = sec.paragraphs.findIndex((p) => /^\([a-z]\) Uses? and restrictions\b/i.test(p));
  if (i < 0) return [];
  const out = [sec.paragraphs[i]];
  for (const p of sec.paragraphs.slice(i + 1)) {
    if (/^\([d-z]\)\s/.test(p) && !/^\([d-z]\)\s*\(\d\)/.test(p) && /^\((d|e|f)\) (Labeling|Exemption|Certification)/i.test(p)) break;
    if (/^\(\d+\)|^\([ivx]+\)/.test(p)) out.push(p);
    else break;
  }
  return out;
}

/**
 * Turns one regulation section into limit rows. Order of preference:
 *   prohibited (part 189) > table limits + category lists + sentence limits > gmp > other (no number in source).
 */
export function sectionRows(sec: Section): RowDraft[] {
  const name = sec.heading;
  const rows: RowDraft[] = [];
  const isColor = sec.part === "73" || sec.part === "74";

  if (sec.part === "189") {
    const why = sec.paragraphs.find((p) => /adulterated|prohibited|not permitted/i.test(p));
    return [
      {
        display_name: name,
        limit_type: "prohibited",
        amount: null,
        unit: null,
        applies_to: "human food",
        notes: clip(why ? sentences(why).find((s) => /adulterated|prohibited/i.test(s)) ?? why : "Prohibited from use in human food."),
      },
    ];
  }

  const useParas = isColor ? colorUseParagraphs(sec) : sec.paragraphs;
  const certified = isColor && sec.paragraphs.some((p) => CERTIFY_RE.test(p));
  const colorNote = isColor ? (certified ? "Certified color: every batch is FDA-certified." : "Color exempt from certification.") : "";

  // 1. Tables.
  for (const t of sec.tables) {
    const intro = /in combination|with (?:BHA|BHT|disodium|calcium)/i.test(t.intro) ? clip(t.intro, 120) : "";
    for (const tl of tableLimits(t)) {
      rows.push({
        display_name: name,
        limit_type: tl.gmp ? "gmp" : "max_in_food",
        amount: tl.amount,
        unit: tl.unit,
        applies_to: clip(tl.category, 160),
        notes: intro || (tl.gmp ? clip(tl.cell, 160) : null),
      });
    }
  }

  // 2. Sentences (category lists first, then single limits).
  const seen = new Set<string>();
  for (const para of useParas) {
    for (const s of sentences(para)) {
      const tolerance = /^\(b\) Tolerance\.\s*(\d[\d,]*(?:\.\d+)?)\s*(percent|parts per million|ppm)\b/i.exec(s);
      if (tolerance && sec.part === "182") {
        const lim = sec.paragraphs.find((p) => /^\(c\) Limitations/i.test(p));
        rows.push({
          display_name: name,
          limit_type: "max_in_food",
          amount: toNumber(tolerance[1]),
          unit: normUnit(tolerance[2], undefined),
          applies_to: lim ? clip(/when used in (.+?) in accordance with/i.exec(lim)?.[1] ?? lim.replace(/^\(c\) Limitations, restrictions, or explanation\.\s*/i, ""), 160) : null,
          notes: "Tolerance stated in the GRAS listing.",
        });
        continue;
      }
      const cats = findCategoryLimits(s);
      if (cats.length) {
        const prefix = /good manufacturing practice/i.test(para) ? "Good manufacturing practice level; " : "";
        for (const c of cats) {
          rows.push({
            display_name: name,
            limit_type: "max_in_food",
            amount: c.amount,
            unit: c.unit,
            applies_to: c.category,
            notes: prefix + "maximum level as served.",
          });
        }
        continue;
      }
      for (const f of findLimits(s, name)) {
        const k = `${f.amount}|${f.unit}|${f.sentence}`;
        if (seen.has(k)) continue;
        seen.add(k);
        const gmpUsage = /^current (usage|good manufacturing practice)/i.test(s) ? "Allowed at good manufacturing practice levels; " : "";
        rows.push({
          display_name: name,
          limit_type: "max_in_food",
          amount: f.amount,
          unit: f.unit,
          applies_to: f.basis || null,
          notes: clip(gmpUsage + s.replace(/^\([a-z0-9]+\)\s*/i, ""), 240),
        });
      }
    }
  }

  const text = useParas.join(" ");
  if (!rows.length && isGmpText(text)) {
    const s = sentences(text).find(isGmpText) ?? text;
    rows.push({
      display_name: name,
      limit_type: "gmp",
      amount: null,
      unit: null,
      applies_to: null,
      notes: clip(s.replace(/^\([a-z0-9]+\)\s*(Uses? and restrictions\.\s*|Limitations, restrictions, or explanation\.\s*)?/i, ""), 240),
    });
  }

  if (!rows.length) {
    // The section lists the ingredient but states no single number (e.g. only qualitative conditions).
    const use =
      useParas.flatMap(sentences).find((s) => /\b(may be safely used|is used|are used|used as|used in)\b/i.test(s) && !SPEC_RE.test(s)) ??
      useParas[0] ??
      "";
    rows.push({
      display_name: name,
      limit_type: "other",
      amount: null,
      unit: null,
      applies_to: null,
      notes: clip(("See regulation for conditions of use. " + use.replace(/^\([a-z0-9]+\)\s*/i, "")).trim(), 240),
    });
  }

  if (colorNote) for (const r of rows) r.notes = r.notes ? clip(`${colorNote} ${r.notes}`, 260) : colorNote;
  return dedupeDrafts(rows);
}

function dedupeDrafts(rows: RowDraft[]): RowDraft[] {
  const m = new Map<string, RowDraft>();
  for (const r of rows) m.set([r.limit_type, r.amount, r.unit, r.applies_to].join("|"), r);
  return [...m.values()];
}

/** Sections that are group headings or lists handled elsewhere, not single ingredients. */
export const SKIP_SECTIONS = new Set([
  "172.5", "172.510", "172.515", "172.710", "182.1", "182.10", "182.20", "182.40", "182.50", "182.60", "182.70",
  "182.90", "182.99", "184.1", "180.1", "189.1", "189.5",
]);

/** Which sections are in scope for human food. Color parts: subpart A (foods) only; 189: subpart C (direct use). */
export function inScope(sec: Section): boolean {
  if (SKIP_SECTIONS.has(sec.number)) return false;
  if (!sec.heading || /^\[?reserved\]?$/i.test(sec.heading) || /^x+$/i.test(sec.heading)) return false;
  if ((sec.part === "73" || sec.part === "74") && sec.subpart !== "A") return false;
  if (sec.part === "73" && /^73\.[12]$/.test(sec.number)) return false; // general provisions
  if (sec.part === "189" && sec.subpart !== "C") return false;
  return true;
}

// ---------- 182.10 spices ----------

/** "Basil, sweet" -> ["sweet basil", "basil"]; "Balm (lemon balm)" -> ["lemon balm", "balm"]. */
export function spiceAliases(common: string): string[] {
  const out: string[] = [];
  const paren = /^(.*?)\s*\(([^)]+)\)\s*$/.exec(common);
  const base = paren ? paren[1] : common;
  if (paren) out.push(paren[2]);
  const comma = /^([^,]+),\s*(.+)$/.exec(base);
  if (comma) out.push(`${comma[2]} ${comma[1]}`, comma[1]);
  else if (paren) out.push(base);
  return out.map((s) => s.trim()).filter((s) => s && s !== common);
}

export function spiceRows(sec: Section): { name: string; aliases: string[] }[] {
  const t = sec.tables[0];
  if (!t) return [];
  return t.rows
    .slice(1)
    .map((r) => r[0])
    .filter((n) => n && !/^do\.?$/i.test(n))
    .map((name) => ({ name, aliases: spiceAliases(name) }));
}

/**
 * § 182.1(a): "the Commissioner regards such common food ingredients as salt, pepper, vinegar, baking powder, and
 * monosodium glutamate as safe for their intended use." -> those names, plus the sentence.
 */
export function commonGrasExamples(sec: Section): { names: string[]; sentence: string } | null {
  for (const p of sec.paragraphs) {
    for (const s of sentences(p)) {
      const m = /such common food ingredients as (.+?) as safe for their intended use/i.exec(s);
      if (!m) continue;
      const names = m[1]
        .split(/\s*,\s*(?:and\s+)?|\s+and\s+/)
        .map((n) => n.trim())
        .filter(Boolean);
      return { names, sentence: s.replace(/^\([a-z]\)\s*/, "") };
    }
  }
  return null;
}

// ---------- 21 CFR 101.9 Daily Values ----------

export interface DailyValue {
  nutrient: string;
  amount: number;
  unit: string;
  table: "RDI" | "DRV";
  basedOn2000: boolean;
}

/** "Micrograms RAE (mcg)" -> "mcg RAE"; "Milligrams (mg)" -> "mg". */
export function dvUnit(s: string): string {
  const abbr = /\(([a-z]+)\)/i.exec(s)?.[1] ?? s;
  const qual = /\b(RAE|NE|DFE)\b/.exec(s)?.[1];
  return qual ? `${abbr} ${qual}` : abbr;
}

/** Reads the RDI (c)(8)(iv) and DRV (c)(9) tables of § 101.9; adults and children ≥ 4 years column. */
export function dailyValues(sec: Section, rawSectionXml: string): DailyValue[] {
  const out: DailyValue[] = [];
  // Footnote "1" on DRV cells means "based on 2,000 calories"; plain() drops <sup>, so read it from the raw XML.
  const footnoted = new Set<string>();
  for (const r of rawSectionXml.matchAll(/<TR[^>]*>\s*<TD[^>]*>([^<]+)<\/TD>\s*<TD[^>]*>[^<]*<\/TD>\s*<TD[^>]*>\s*<sup>1<\/sup>/gi)) {
    footnoted.add(plain(r[1]).toLowerCase());
  }
  for (const t of sec.tables) {
    const headIdx = t.rows.findIndex((r) => /nutrient|food component/i.test(r[0] ?? ""));
    if (headIdx < 0) continue;
    const head = t.rows[headIdx];
    const adult = head.findIndex((h) => /adults and children/i.test(h));
    if (adult < 0) continue;
    const table = /food component/i.test(head[0]) ? "DRV" : "RDI";
    for (const r of t.rows.slice(headIdx + 1)) {
      if (r.length <= adult) continue;
      const value = r[adult];
      if (!/^\d[\d,]*(\.\d+)?$/.test(value)) continue; // "N/A" and footnote rows
      out.push({
        nutrient: r[0].replace(/\s+\d+$/, ""),
        amount: toNumber(value),
        unit: dvUnit(r[1]),
        table,
        basedOn2000: table === "DRV" && footnoted.has(r[0].toLowerCase()),
      });
    }
  }
  return out;
}

// ---------- FDA sweeteners page (ADIs) ----------

export interface Adi {
  name: string;
  amount: number | null;
  unit: string;
  note: string;
}

export function htmlToText(html: string): string {
  const body = html.replace(/<script\b.*?<\/script>|<style\b.*?<\/style>/gis, " ");
  return decodeEntities(body.replace(/<(br|\/p|\/li|\/h\d|\/tr|\/div)[^>]*>/gi, "\n").replace(/<[^>]+>/g, " "))
    .split("\n")
    .map((l) => l.replace(/\s+/g, " ").trim())
    .filter(Boolean)
    .join("\n");
}

/**
 * From "The ADI in milligrams per kilogram body weight per day (mg/kg bw/d) for the sweeteners in the chart:"
 * list lines like "Aspartame is 50 mg/kg bw/d", plus the steviol glycosides sentence and the
 * "An ADI has not been specified for monk fruit or thaumatin" sentence.
 */
export function parseSweetenerAdis(pageText: string): Adi[] {
  const out: Adi[] = [];
  const unit = "mg/kg bw/day";
  for (const m of pageText.matchAll(/^([A-Z][^\n]{1,80}?) is (\d+(?:\.\d+)?) mg\/kg bw\/d\b([^\n]*)$/gm)) {
    let name = m[1].replace(/,\s*a type of steviol glycoside,?$/i, "").trim();
    let note = "FDA acceptable daily intake (ADI).";
    if (/rebaudioside/i.test(name)) note = clip("FDA ADI. " + m[3].replace(/^[\s.]+/, "").trim(), 240);
    out.push({ name, amount: Number(m[2]), unit, note });
  }
  const stev = /ADI for steviol glycosides:\s*(\d+(?:\.\d+)?) mg\/kg bw\/d,? ([^.]*)/i.exec(pageText);
  if (stev) {
    out.push({
      name: "Steviol glycosides",
      amount: Number(stev[1]),
      unit,
      note: clip(`ADI ${stev[2].trim()}; FDA relies on this JECFA ADI.`, 240),
    });
  }
  const none = /An ADI has not been specified for ([^.]+)\./i.exec(pageText);
  if (none) {
    for (const n of none[1].split(/\s*(?:,|\bor\b|\band\b)\s*/).filter(Boolean)) {
      out.push({ name: n.trim(), amount: null, unit, note: "FDA states an ADI has not been specified." });
    }
  }
  return out;
}

/**
 * "The use of stevia leaf and crude stevia extracts is not considered GRAS, ..." -> the named forms and the sentence.
 * FDA states this on the sweeteners page; it is not a 21 CFR prohibition, so rows use limit_type "other".
 */
export function parseNotGras(pageText: string): { names: string[]; sentence: string } | null {
  const m = /(The use of (.+?) is not considered GRAS(?:U\.S\.|[^.\n])*\.)/i.exec(pageText);
  if (!m) return null;
  const names = m[2].split(/\s+and\s+/).map((n) => n.trim()).filter(Boolean);
  return { names: names.map((n) => n.charAt(0).toUpperCase() + n.slice(1)), sentence: m[1].replace(/\s+/g, " ") };
}

// ---------- FDA Substances Added to Food inventory (export) ----------

export interface InventoryEntry {
  cas: string;
  substance: string;
  otherNames: string[];
  regs: string[]; // "172.800", "184.1733"
  technicalEffect: string;
}

/** Minimal CSV reader: quoted fields, doubled quotes, CRLF. */
export function parseCsv(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let q = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (q) {
      if (c === '"') {
        if (text[i + 1] === '"') {
          field += '"';
          i++;
        } else q = false;
      } else field += c;
    } else if (c === '"') q = true;
    else if (c === ",") {
      row.push(field);
      field = "";
    } else if (c === "\n" || c === "\r") {
      if (c === "\r" && text[i + 1] === "\n") i++;
      row.push(field);
      rows.push(row);
      row = [];
      field = "";
    } else field += c;
  }
  if (field || row.length) {
    row.push(field);
    rows.push(row);
  }
  return rows;
}

export function parseInventory(text: string): InventoryEntry[] {
  const rows = parseCsv(text);
  const h = rows.findIndex((r) => /^CAS Reg No/i.test(r[0] ?? ""));
  if (h < 0) throw new Error("Inventory export: header row not found");
  const head = rows[h];
  const idx = (re: RegExp) => head.findIndex((c) => re.test(c));
  const iSub = idx(/^Substance$/i);
  const iOther = idx(/^Other Names$/i);
  const iEffect = idx(/Technical Effect/i);
  const regCols = head.map((c, i) => (/^Reg /i.test(c) ? i : -1)).filter((i) => i >= 0);
  const out: InventoryEntry[] = [];
  for (const r of rows.slice(h + 1)) {
    if (!r[iSub]) continue;
    const regs = regCols
      .map((i) => /(\d{2,3}\.\d+)/.exec(r[i] ?? "")?.[1])
      .filter((x): x is string => !!x);
    out.push({
      cas: (r[0] ?? "").trim(),
      substance: plain(r[iSub]),
      otherNames: (r[iOther] ?? "")
        .split(/<br\s*\/?>/i)
        .map((s) => plain(s).replace(/^♦\s*/, "").trim())
        .filter(Boolean),
      regs: [...new Set(regs)],
      technicalEffect: plain(r[iEffect] ?? ""),
    });
  }
  return out;
}

// ---------- names ----------

/** ALL CAPS inventory names -> "Sodium benzoate" style (keeps short tokens like "BHA", "EDTA", "FD&C"). */
export function tidyName(s: string): string {
  if (s !== s.toUpperCase()) return s;
  const lower = s.toLowerCase();
  return lower.charAt(0).toUpperCase() + lower.slice(1);
}

/** Label spellings allowed by 21 CFR 101.22(k)(1): drop "FD&C" and "No."; lakes as "Blue 1 Lake". */
export function certifiedColorAliases(name: string, hasLakes: boolean): string[] {
  const m = /^(?:FD&C\s+)?([A-Za-z]+(?: [A-Za-z]+)?) No\. (\d+)$/.exec(name.trim());
  if (!m) return [];
  const short = `${m[1]} ${m[2]}`;
  const out = [short, `${m[1]} No ${m[2]}`, `${m[1]} #${m[2]}`];
  if (/^FD&C/.test(name)) out.push(`FD&C ${short}`);
  if (hasLakes) out.push(`${short} Lake`);
  return out;
}

/** An alias is kept only if it's a plausible label name (same guard as the card cache). */
export function usableAlias(alias: string): string | null {
  const k = nameKey(alias);
  return isCacheableName(k) ? k : null;
}

// ---------- assembling rows ----------

export function makeLimit(
  d: RowDraft,
  extra: { cfr: string | null; source_url: string; retrieved_at: string; snapshot: string; synonyms?: string[] },
): FdaLimit {
  const name_key = nameKey(d.display_name);
  const id = `${extra.cfr ?? "web"}|${hash([name_key, d.limit_type, d.amount, d.unit, d.applies_to, extra.source_url].join("|"))}`;
  return {
    id,
    name_key,
    display_name: d.display_name,
    synonyms: extra.synonyms ?? [],
    limit_type: d.limit_type,
    amount: d.amount,
    unit: d.unit,
    applies_to: d.applies_to,
    notes: d.notes,
    cfr_citation: extra.cfr,
    source_url: extra.source_url,
    retrieved_at: extra.retrieved_at,
    snapshot: extra.snapshot,
  };
}

// ---------- seed SQL ----------

const sqlStr = (v: string | null) => (v === null ? "NULL" : `'${v.replace(/'/g, "''")}'`);
const sqlNum = (v: number | null) => (v === null ? "NULL" : String(v));

/**
 * Idempotent load: upsert every row by id, then drop rows from older snapshots. Only touches fda_limits and
 * fda_aliases.
 */
export function seedSql(limits: FdaLimit[], aliases: FdaAlias[], snapshot: string): string {
  const lines: string[] = ["-- Generated by scripts/fda-crawl.ts / fda-seed.ts. Do not edit; re-run the crawler."];
  for (const r of limits) {
    lines.push(
      "INSERT INTO fda_limits (id, name_key, display_name, synonyms, limit_type, amount, unit, applies_to, notes, cfr_citation, source_url, retrieved_at, snapshot) VALUES (" +
        [
          sqlStr(r.id), sqlStr(r.name_key), sqlStr(r.display_name), sqlStr(JSON.stringify(r.synonyms)), sqlStr(r.limit_type),
          sqlNum(r.amount), sqlStr(r.unit), sqlStr(r.applies_to), sqlStr(r.notes), sqlStr(r.cfr_citation), sqlStr(r.source_url),
          sqlStr(r.retrieved_at), sqlStr(snapshot),
        ].join(", ") +
        ") ON CONFLICT(id) DO UPDATE SET name_key = excluded.name_key, display_name = excluded.display_name, synonyms = excluded.synonyms, " +
        "limit_type = excluded.limit_type, amount = excluded.amount, unit = excluded.unit, applies_to = excluded.applies_to, notes = excluded.notes, " +
        "cfr_citation = excluded.cfr_citation, source_url = excluded.source_url, retrieved_at = excluded.retrieved_at, snapshot = excluded.snapshot;",
    );
  }
  for (const a of aliases) {
    lines.push(
      `INSERT INTO fda_aliases (alias_key, name_key, alias, source, snapshot) VALUES (${sqlStr(a.alias_key)}, ${sqlStr(a.name_key)}, ${sqlStr(a.alias)}, ${sqlStr(a.source)}, ${sqlStr(snapshot)}) ` +
        "ON CONFLICT(alias_key, name_key) DO UPDATE SET alias = excluded.alias, source = excluded.source, snapshot = excluded.snapshot;",
    );
  }
  lines.push(`DELETE FROM fda_limits WHERE snapshot <> ${sqlStr(snapshot)};`);
  lines.push(`DELETE FROM fda_aliases WHERE snapshot <> ${sqlStr(snapshot)};`);
  return lines.join("\n") + "\n";
}
