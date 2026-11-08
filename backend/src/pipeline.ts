// Label text -> analysis JSON, spending as little model time as possible:
//   1. Whole-label cache hit -> return it (no model call).
//   2. Split the ingredient list; look up each ingredient's card for this reading level.
//   3. Ask the model for the product fields, avoid-list matches, and cards for the uncached ingredients only.
//   4. Merge cached + new cards in label order, apply avoid matches, save the whole answer, and offer new
//      cards to the shared cache. Offered cards pass a personal-wording check, then wait as candidates until
//      a second requester's generation agrees (see store.ts), and are also keyed by the OCR-corrected name.
import type { Explain, ExplainRequest, ExplainResult } from "./handler.ts";
import type { Generate } from "./llm.ts";
import { PROMPT_VERSION, SYSTEM_PROMPT, userMessage } from "./prompt.ts";
import { modelSchema } from "./schema.ts";
import { labelFingerprint, sanitizeAnswer } from "./sanitize.ts";
import type { CleanAnswer } from "./sanitize.ts";
import { MAX_SPLIT, isCacheableName, nameKey, normalizeLabel, sha256, splitIngredients } from "./split.ts";
import type { Card, CardProposal, Store } from "./store.ts";

const DAY = 24 * 60 * 60 * 1000;
export const LABEL_TTL_MS = 30 * DAY; // recipes change; the app also asks to rescan after 30 days
export const CARD_TTL_MS = 90 * DAY;
export const CANDIDATE_TTL_MS = 30 * DAY; // an unconfirmed card waits this long for a second source

export interface PipelineDeps {
  generate: Generate;
  store?: Store;
  now?: () => number;
  /** Runs cache writes after the response is sent (ctx.waitUntil in the Worker). */
  defer?: (p: Promise<unknown>) => void;
}

/** With split names, keys on the ingredient list + allergen lines, so OCR noise elsewhere still hits. */
export async function labelKey(r: ExplainRequest, names: string[] = []): Promise<string> {
  const avoid = r.avoiding.map((a) => a.toLowerCase()).sort().join("|");
  const label = names.length ? labelFingerprint(r.labelText, names) : normalizeLabel(r.labelText);
  return sha256(`${PROMPT_VERSION}\u0000${r.level}\u0000${avoid}\u0000${label}`);
}

/**
 * Key for the product name alone. The whole-label answer is keyed on the ingredient list, which two different
 * products can share, so the name is never part of that cached answer. It is cached separately, keyed on the
 * full label text plus the front text, so only the same package read the same way gets the same name.
 */
export async function productNameKey(r: ExplainRequest): Promise<string> {
  return sha256(`${PROMPT_VERSION}\u0000name\u0000${normalizeLabel(r.labelText)}\u0000${normalizeLabel(r.frontText ?? "")}`);
}

/** Adds `productName` to an answer's JSON when there is one. The name goes first, like in the schema. */
export function withProductName(json: string, productName: string | undefined): string {
  if (!productName) return json;
  try {
    const { productName: _old, ...rest } = JSON.parse(json) as Record<string, unknown>;
    return JSON.stringify({ productName, ...rest });
  } catch {
    return json;
  }
}

async function cachedProductName(store: Store, key: string, now: number): Promise<string | undefined> {
  const raw = await store.getLabel(key, now).catch(() => null);
  if (!raw) return undefined;
  try {
    const name = (JSON.parse(raw) as { productName?: unknown }).productName;
    return typeof name === "string" && name ? name : undefined;
  } catch {
    return undefined;
  }
}

export function cardKey(level: string, name: string): string {
  return `${PROMPT_VERSION}:${level}:${nameKey(name)}`;
}

const SECOND_PERSON = /\b(you said|you(?:'re| are)? avoid\w*|your diet|for you)\b/i;

const fold = (s: string) =>
  s.normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[\u2018\u2019]/g, "'").toLowerCase();

/**
 * True when a card mentions this request's avoid list or speaks to the user about it. Such a card is fine for
 * this answer but must not go in the shared cache, where other people would read it.
 */
export function isPersonal(card: Card, avoiding: string[]): boolean {
  const text = fold(
    [card.simpleName, card.plain, card.descriptor, card.whatItDoes, card.inYourBody, card.needItWhy, card.flagNote]
      .filter((f): f is string => typeof f === "string")
      .join("\n"),
  );
  if (SECOND_PERSON.test(text)) return true;
  return avoiding.some((a) => {
    const term = fold(a).trim();
    if (!term) return false;
    const escaped = term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replace(/\s+/g, "\\s+");
    return new RegExp(`(^|[^a-z0-9])${escaped}(s|es)?($|[^a-z0-9])`).test(text);
  });
}

/** Edit distance, for telling an OCR fix ("sugr" -> "sugar") from a different ingredient. */
function editDistance(a: string, b: string): number {
  let row = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    const next = [i];
    for (let j = 1; j <= b.length; j++) {
      next[j] = Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    row = next;
  }
  return row[b.length];
}

/**
 * Second cache key for a card whose model-corrected `name` differs from the raw OCR name, so a misspelled
 * scan also fills the correctly spelled key. Only for small fixes (about one edit in three characters) and
 * names that pass isCacheableName.
 */
export function aliasKey(level: string, rawName: string, cardName: unknown): string | undefined {
  if (typeof cardName !== "string") return undefined;
  const raw = nameKey(rawName);
  const fixed = nameKey(cardName);
  if (!fixed || fixed === raw || !isCacheableName(fixed)) return undefined;
  if (editDistance(raw, fixed) > Math.max(1, Math.floor(Math.max(raw.length, fixed.length) / 3))) return undefined;
  return cardKey(level, cardName);
}

export function makeExplain(deps: PipelineDeps): Explain {
  const now = deps.now ?? Date.now;
  const defer = deps.defer ?? ((p: Promise<unknown>) => void p.catch(() => {}));
  const store = deps.store;

  return async (req): Promise<ExplainResult> => {
    const t = now();
    let names = splitIngredients(req.labelText);
    if (names.length > MAX_SPLIT) names = []; // too long to split safely: let the model list them
    const lKey = await labelKey(req, names);
    const nKey = await productNameKey(req);
    if (store && !req.strict) {
      const hit = await store.getLabel(lKey, t).catch(() => null);
      if (hit) {
        // The cached answer never holds a name; add the one cached for this exact text, if any.
        const productName = await cachedProductName(store, nKey, t);
        console.log(JSON.stringify({ cache: "label", name: Boolean(productName) }));
        return { kind: "ok", json: withProductName(hit, productName) };
      }
    }

    const keys = names.map((n) => cardKey(req.level, n));
    const cached = store && keys.length ? await store.getCards([...new Set(keys)], t).catch(() => new Map()) : new Map();
    const need = names.map((_, i) => i + 1).filter((n) => !cached.has(keys[n - 1]));
    console.log(JSON.stringify({ cache: "cards", total: names.length, cached: names.length - need.length }));

    const result = await deps.generate({
      system: SYSTEM_PROMPT,
      user: userMessage({
        labelText: req.labelText,
        frontText: req.frontText,
        avoiding: req.avoiding,
        level: req.level,
        names,
        need,
        strict: req.strict,
      }),
      schema: modelSchema,
    });
    if (result.kind !== "ok") return result;

    // Clamps word limits, fixes enums, drops bad numbers and "it's fine" avoid matches.
    let answer: CleanAnswer;
    let cacheable: boolean;
    try {
      const clean = sanitizeAnswer(JSON.parse(result.text), { count: names.length, need });
      if (!clean) throw new Error("shape");
      ({ answer, cacheable } = clean);
    } catch {
      return { kind: "declined" }; // the app retries once with strict: true
    }

    const byN = new Map(answer.cards.map((c) => [c.n, c]));
    const ingredients: Card[] = [];
    const proposals: CardProposal[] = [];
    let personal = 0;
    if (!answer.isFoodLabel) {
      // Not a food label: no ingredient cards at all (and nothing is cached below).
    } else if (names.length) {
      names.forEach((name, i) => {
        const n = i + 1;
        const hit = cached.get(keys[i]);
        const card = (hit && withPlain(hit)) ?? strip(byN.get(n)) ?? placeholder(name);
        ingredients.push({ ...card });
        if (!cacheable || hit || !byN.has(n) || !isCacheableName(nameKey(name))) return;
        const fresh = strip(byN.get(n))!;
        // A card without its plain line isn't shared: the next request asks the model again instead.
        if (!fresh.plain) return;
        if (isPersonal(fresh, req.avoiding)) {
          personal++; // still shown in this answer, just never shared
          return;
        }
        const alias = aliasKey(req.level, name, fresh.name);
        proposals.push({ key: keys[i], alias, card: fresh });
        if (alias) proposals.push({ key: alias, card: { ...fresh } });
      });
    } else {
      for (const c of [...answer.cards].sort((a, b) => a.n - b.n)) ingredients.push(strip(c)!);
    }

    // Avoid matches are personal: applied to this answer only, never to cached cards.
    const matches = answer.avoidMatches;
    for (const m of matches) {
      const target = ingredients[m.n - 1];
      if (target) {
        target.flag = "watch";
        target.flagNote = m.note || "You said you're avoiding this.";
      }
    }
    const verdict = matches.length ? "caution" : answer.verdict;

    const out: Record<string, unknown> = {
      headline: answer.headline,
      summary: answer.summary,
      verdict,
      allergens: answer.allergens,
      ingredients,
    };
    if (answer.nutrition) out.nutrition = answer.nutrition;
    // Cached without the name (shared by every product with this ingredient list); the reply gets it added.
    const json = JSON.stringify(out);
    const reply = withProductName(json, answer.productName);

    if (store) {
      // Without a requester there's no way to tell two sources apart, so nothing is offered.
      if (req.requester && proposals.length) {
        defer(
          store
            .proposeCards(proposals, req.requester, t, { cardMs: CARD_TTL_MS, candidateMs: CANDIDATE_TTL_MS })
            .then((r) => console.log(JSON.stringify({ cache: "propose", ...r, personal }))),
        );
      } else if (personal) {
        console.log(JSON.stringify({ cache: "propose", personal }));
      }
      if (cacheable) {
        defer(store.putLabel(lKey, json, t, LABEL_TTL_MS));
        if (answer.productName) {
          defer(store.putLabel(nKey, JSON.stringify({ productName: answer.productName }), t, LABEL_TTL_MS));
        }
      }
    }
    return { kind: "ok", json: reply };
  };
}

/** Cached rows are JSON written by earlier builds; a card without a plain line gets "" (the app composes one). */
function withPlain(card: Card): Card {
  return { ...card, plain: typeof card.plain === "string" ? card.plain : "" };
}

function strip(c: (Card & { n?: number }) | undefined): Card | undefined {
  if (!c) return undefined;
  const { n: _n, ...card } = c;
  return card;
}

/** The model skipped a card it was asked for: show the name rather than drop the ingredient. */
function placeholder(name: string): Card {
  return {
    name,
    simpleName: "",
    plain: "",
    descriptor: "",
    whatItDoes: "",
    inYourBody: "",
    need: "okay",
    needIt: true,
    needItWhy: "",
    flag: "ok",
    flagNote: null,
  };
}
