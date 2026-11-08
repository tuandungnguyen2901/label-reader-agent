// Cleans the model's answer before anything is shown or cached. Structured outputs guarantee the JSON shape
// but not the word limits (Gemini ignores maxLength), and the model sometimes slips on enums or numbering.
// Pure functions only: no I/O, so the pipeline and the eval script can both use them.
import type { Card } from "./store.ts";

/** Word limits from the prompt. Keep in sync with SYSTEM_PROMPT. */
export const LIMITS = {
  headline: 8,
  summarySentences: 2,
  summaryWords: 45,
  simpleName: 3,
  descriptor: 4,
  whatItDoes: 10,
  inYourBody: 16,
  needItWhy: 8,
  note: 20, // flagNote and avoid-match notes: one line
} as const;

export type Verdict = "good" | "okay" | "caution";
export type NumberedCard = Card & { n: number };

export interface CleanAnswer {
  isFoodLabel: boolean;
  headline: string;
  summary: string;
  verdict: Verdict;
  allergens: string[];
  cards: NumberedCard[];
  avoidMatches: { n: number; note: string }[];
  nutrition?: Record<string, unknown>;
}

export interface SanitizeOptions {
  /** Size of the <ingredients> list sent to the model; 0 when the list couldn't be split. */
  count: number;
  /** Numbers the model was asked to write cards for. A missing one makes the answer uncacheable. */
  need?: number[];
}

export interface SanitizeResult {
  answer: CleanAnswer;
  /** False for non-food text and degenerate answers: show them, but don't store the label or its cards. */
  cacheable: boolean;
}

/**
 * Returns null when the value isn't an answer at all (not an object, or no headline and no cards):
 * the pipeline treats that like unparseable JSON.
 */
export function sanitizeAnswer(raw: unknown, opts: SanitizeOptions): SanitizeResult | null {
  if (!isObject(raw)) return null;
  const headline = label(clampWords(str(raw.headline), LIMITS.headline));
  const summary = clampSummary(str(raw.summary));
  const rawCards = Array.isArray(raw.cards) ? raw.cards : [];
  if (!headline && !rawCards.length) return null;

  // A missing flag (older prompt) means food; only an explicit false turns the cards off.
  const isFoodLabel = raw.isFoodLabel !== false;
  if (!isFoodLabel) {
    return {
      answer: { isFoodLabel, headline, summary, verdict: "okay", allergens: [], cards: [], avoidMatches: [] },
      cacheable: false,
    };
  }

  const inRange = (n: number) => Number.isInteger(n) && n >= 1 && (opts.count === 0 || n <= opts.count);
  const seen = new Set<number>();
  const cards: NumberedCard[] = [];
  for (const c of rawCards) {
    const card = cleanCard(c);
    if (!card || !inRange(card.n) || seen.has(card.n)) continue;
    seen.add(card.n);
    cards.push(card);
  }

  // When the list wasn't split, avoid matches point into the model's own numbering of its cards.
  const max = opts.count || cards.reduce((m, c) => Math.max(m, c.n), 0);
  const matched = new Set<number>();
  const avoidMatches: { n: number; note: string }[] = [];
  for (const m of Array.isArray(raw.avoidMatches) ? raw.avoidMatches : []) {
    if (!isObject(m)) continue;
    const n = toInt(m.n);
    if (n === null || n < 1 || n > max || matched.has(n)) continue;
    const note = sentence(clampWords(oneLine(str(m.note)), LIMITS.note));
    if (saysItsFine(note)) continue;
    matched.add(n);
    avoidMatches.push({ n, note });
  }

  const answer: CleanAnswer = {
    isFoodLabel,
    headline,
    summary,
    verdict: oneOf(raw.verdict, ["good", "okay", "caution"] as const, "okay"),
    allergens: uniqueStrings(raw.allergens),
    cards,
    avoidMatches,
  };
  if (isObject(raw.nutrition) && Object.keys(raw.nutrition).length) answer.nutrition = raw.nutrition;

  const missing = (opts.need ?? []).some((n) => !seen.has(n));
  const thin = cards.some((c) => !c.simpleName || !c.whatItDoes);
  return { answer, cacheable: Boolean(headline && summary) && !missing && !thin };
}

function cleanCard(c: unknown): NumberedCard | null {
  if (!isObject(c)) return null;
  const name = cleanName(str(c.name));
  const n = toInt(c.n);
  if (!name || n === null) return null;
  const flag = oneOf(c.flag, ["ok", "note", "watch"] as const, "note");
  // Older shape: needIt true/false. Unknown is the neutral middle, never a guessed "need".
  const legacy = c.needIt === true ? "need" : c.needIt === false ? "skip" : "okay";
  const need = oneOf(c.need, ["need", "okay", "skip"] as const, legacy);
  const note = sentence(clampWords(oneLine(str(c.flagNote)), LIMITS.note));
  return {
    n,
    name,
    simpleName: capitalize(label(clampWords(unquote(str(c.simpleName)), LIMITS.simpleName))),
    descriptor: label(clampWords(str(c.descriptor), LIMITS.descriptor)),
    whatItDoes: clampWords(str(c.whatItDoes), LIMITS.whatItDoes),
    inYourBody: clampWords(str(c.inYourBody), LIMITS.inYourBody),
    need,
    needIt: need !== "skip",
    needItWhy: clampWords(str(c.needItWhy), LIMITS.needItWhy),
    flag,
    flagNote: flag === "ok" || !note ? null : note,
  };
}

/**
 * Card names sometimes carry label text the splitter couldn't separate ("Salt. Contains: wheat",
 * "Carnauba wax. Nutrition Facts ..."). Cut at those markers and drop trailing OCR debris.
 */
export function cleanName(text: string): string {
  return oneLine(text)
    .replace(/[\s.,;:~!*|-]+(contains\b|may contain|nutrition facts|allergens?\s*:|best (by|before)|distributed by|manufactured (by|for)|net w).*$/i, "")
    .replace(/[\s.,;:~!*|-]+$/, "");
}

// Words a truncated phrase shouldn't end on ("Keeps the mix smooth and" -> "Keeps the mix smooth").
const DANGLING = new Set(
  "a an the and or but nor so of to for with in on at by from as that which who than if because like".split(" "),
);

/** At most `max` words, cut only between words. Adds nothing (no ellipsis). Whitespace is collapsed. */
export function clampWords(text: string, max: number): string {
  const words = text.trim().split(/\s+/).filter(Boolean);
  if (words.length <= max) return words.join(" ");
  let kept = words.slice(0, max);
  while (kept.length > 1 && DANGLING.has(bare(kept[kept.length - 1]))) kept = kept.slice(0, -1);
  return kept.join(" ").replace(/[\s,;:(\-–—]+$/, "");
}

/** First two sentences; a decimal or "e.g." doesn't end a sentence. Then a word cap as a backstop. */
function clampSummary(text: string): string {
  const flat = oneLine(text);
  const ends = [...flat.matchAll(/[.!?]+["'”’)]?(?=\s+["'“‘(]?[A-Z0-9]|$)/g)];
  const abbrev = /\b(e\.g|i\.e|etc|vs|approx|incl)\.$/i;
  let cut = flat.length;
  let count = 0;
  for (const m of ends) {
    const end = m.index! + m[0].length;
    if (abbrev.test(flat.slice(0, end))) continue;
    if (++count === LIMITS.summarySentences) {
      cut = end;
      break;
    }
  }
  return clampWords(flat.slice(0, cut), LIMITS.summaryWords);
}

/** Short label-like fields: no trailing period or stray punctuation. */
function label(text: string): string {
  return text.replace(/[\s.,;:]+$/, "");
}

/** One-line notes keep their own punctuation; a cut one doesn't get a period added. */
function sentence(text: string): string {
  return text.replace(/[\s,;:]+$/, "");
}

function capitalize(text: string): string {
  return text ? text[0].toUpperCase() + text.slice(1) : text;
}

function unquote(text: string): string {
  return text.trim().replace(/[\s.]+$/, "").replace(/^["'“‘]+|["'”’]+$/g, "");
}

function oneLine(text: string): string {
  return text.replace(/\s+/g, " ").trim();
}

function bare(word: string): string {
  return word.toLowerCase().replace(/[^a-z]/g, "");
}

// "Soy is plant-based, but check for milk in shared products." -> the model is saying it's fine.
const FINE = /\b(is|are|it's|they're)\s+(fully\s+|completely\s+|usually\s+)?(plant[- ]based|plant[- ]derived|from plants|vegan|vegetarian|fine|compatible|safe|okay|ok)\b/i;
const HEDGE = /\b(not|never|no|isn't|aren't|unless|only if|except|animal|may be from|can be from|could be from|sometimes)\b|n't\b/i;

/** Conservative: only a plain "X is plant-based / vegan / fine" with no negation or hedge. */
export function saysItsFine(note: string): boolean {
  return FINE.test(note) && !HEDGE.test(note);
}

/**
 * Whole-label cache key material that survives OCR noise: the split ingredient names plus the allergen
 * statements ("Contains: ...", "May contain ..."), folded to lowercase letters and digits. Brand text,
 * marketing copy and stray OCR fragments outside those parts don't change it. Hash it with the prompt
 * version, level and avoid list. Falls back to the folded full text when the list couldn't be split.
 */
export function labelFingerprint(labelText: string, names: string[]): string {
  if (!names.length) return `t:${fold(labelText)}`;
  const flat = labelText.replace(/\s+/g, " ");
  const allergens = [...flat.matchAll(/\b(contains\s*:|may\s+contain\b|allergens?\s*:)([^.]*)/gi)]
    .map((m) => `${/may/i.test(m[1]) ? "may" : "contains"} ${fold(m[2])}`)
    .filter((s) => /[a-z]/.test(s.split(" ").slice(1).join(" ")));
  // Printed calories too, so two products with the same ingredients but different nutrition don't share an answer.
  const calories = [...flat.matchAll(/\bcalories\b\D{0,12}?(\d[\d,]*)/gi)].map((m) => m[1].replace(/,/g, ""));
  return `n:${names.map(fold).filter(Boolean).join("|")}\u0000a:${allergens.join("|")}\u0000c:${calories.join("|")}`;
}

function fold(text: string): string {
  return text
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9%]+/g, " ")
    .trim();
}

/** Counts how many fields break the prompt's limits, by field. For the eval script and logs. */
export function limitViolations(raw: unknown): Record<string, number> {
  const out: Record<string, number> = {};
  const bump = (k: string) => (out[k] = (out[k] ?? 0) + 1);
  const words = (v: unknown) => str(v).trim().split(/\s+/).filter(Boolean).length;
  if (!isObject(raw)) return out;
  if (words(raw.headline) > LIMITS.headline) bump("headline");
  if (clampSummary(str(raw.summary)) !== oneLine(str(raw.summary))) bump("summary");
  for (const c of Array.isArray(raw.cards) ? raw.cards : []) {
    if (!isObject(c)) continue;
    for (const k of ["simpleName", "descriptor", "whatItDoes", "inYourBody", "needItWhy"] as const) {
      if (words(c[k]) > LIMITS[k]) bump(k);
    }
    if (words(c.flagNote) > LIMITS.note) bump("flagNote");
    if (/\.\s*$/.test(str(c.simpleName)) || /\.\s*$/.test(str(c.descriptor))) bump("trailingPeriod");
  }
  return out;
}

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function str(v: unknown): string {
  return typeof v === "string" ? v : typeof v === "number" ? String(v) : "";
}

function toInt(v: unknown): number | null {
  const n = typeof v === "number" ? v : typeof v === "string" && /^\s*\d+\s*$/.test(v) ? Number(v) : NaN;
  return Number.isInteger(n) ? n : null;
}

function oneOf<T extends string>(v: unknown, allowed: readonly T[], fallback: T): T {
  const s = typeof v === "string" ? v.trim().toLowerCase() : "";
  return (allowed as readonly string[]).includes(s) ? (s as T) : fallback;
}

function uniqueStrings(v: unknown): string[] {
  if (!Array.isArray(v)) return [];
  const out: string[] = [];
  const seen = new Set<string>();
  for (const item of v) {
    const s = oneLine(str(item));
    if (s && !seen.has(s.toLowerCase())) {
      seen.add(s.toLowerCase());
      out.push(s);
    }
  }
  return out;
}
