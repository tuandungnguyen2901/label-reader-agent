// Live prompt eval against Gemini. Run from backend/: `node scripts/eval.ts [case-filter]`.
// Reads GEMINI_API_KEY from .dev.vars inside this process only; the key is never printed or logged.
// About 10 API calls per full run. Prints per call: tokens, latency, word-limit breaks before sanitizing,
// isFoodLabel, avoid matches, and the simpleNames after sanitizing.
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { geminiGenerate } from "../src/llm.ts";
import { PROMPT_VERSION, SYSTEM_PROMPT, userMessage } from "../src/prompt.ts";
import { modelSchema } from "../src/schema.ts";
import { limitViolations, sanitizeAnswer } from "../src/sanitize.ts";
import { MAX_SPLIT, splitIngredients } from "../src/split.ts";
import type { Level } from "../src/handler.ts";

const MODEL = process.env.GEMINI_MODEL || "gemini-3.5-flash-lite";

function readKey(): string {
  const line = readFileSync(join(dirname(fileURLToPath(import.meta.url)), "..", ".dev.vars"), "utf8")
    .split("\n")
    .find((l) => l.startsWith("GEMINI_API_KEY="));
  const key = line?.slice("GEMINI_API_KEY=".length).trim().replace(/^["']|["']$/g, "");
  if (!key) throw new Error("GEMINI_API_KEY missing from .dev.vars");
  return key;
}

interface Case {
  id: string;
  labelText: string;
  avoiding: string[];
  levels: Level[];
}

const LONG = [
  "enriched wheat flour (wheat flour, niacin, reduced iron, thiamine mononitrate, riboflavin, folic acid)",
  "sugar", "palm oil", "high fructose corn syrup", "cocoa (processed with alkali)", "dextrose", "corn starch",
  "modified corn starch", "glycerin", "salt", "leavening (baking soda, sodium aluminum phosphate, monocalcium phosphate)",
  "soy lecithin", "natural and artificial flavors", "mono- and diglycerides", "sorbitan monostearate",
  "polysorbate 60", "cellulose gum", "xanthan gum", "sodium stearoyl lactylate", "potassium sorbate",
  "sorbic acid", "citric acid", "caramel color", "red 40", "yellow 5", "blue 1", "carnauba wax", "egg whites",
  "nonfat milk", "whey", "tbhq", "dough conditioners (sodium stearoyl lactylate, calcium sulfate)",
  "carrageenan", "maltodextrin",
].join(", ");

const CASES: Case[] = [
  {
    id: "candy",
    labelText:
      "SOUR RAINBOW CHEWS\nINGREDIENTS: SUGAR, CORN SYRUP, MODIFIED CORN STARCH, CITRIC ACID, MALIC ACID, NATURAL AND ARTIFICIAL FLAVORS, RED 40, YELLOW 5, BLUE 1, CARNAUBA WAX.\nNutrition Facts Serving size 15 pieces (40g) Total Sugars 24g Includes 24g Added Sugars Sodium 15mg",
    avoiding: [],
    levels: ["simplest", "simple", "detailed"],
  },
  {
    id: "vegan",
    labelText:
      "Honey Oat Protein Bar\nIngredients: Soy protein isolate, brown rice syrup, honey, almonds, whey protein concentrate, cocoa butter, sugar, soy lecithin, mono- and diglycerides, gelatin, natural flavor, sunflower oil, vitamin D3, carmine (color).\nContains: Soy, Milk, Almonds. May contain peanuts. Made in a facility that also processes eggs.",
    avoiding: ["vegan"],
    levels: ["simple", "simplest"],
  },
  {
    id: "cereal",
    labelText:
      "Ingredients: Whole grain oats, sugar, corn starch, salt, tripotassium phosphate, vitamin E (mixed tocopherols) added to preserve freshness. Vitamins and minerals: calcium carbonate, iron and zinc (mineral nutrients), vitamin C (sodium ascorbate), vitamin B3 (niacinamide), vitamin B6 (pyridoxine hydrochloride), vitamin B1 (thiamin mononitrate), vitamin A (vitamin A palmitate), folic acid, vitamin B12, vitamin D3.",
    avoiding: [],
    levels: ["simple", "detailed"],
  },
  {
    id: "shampoo",
    labelText:
      "Daily Clean Shampoo\nIngredients: Water, sodium laureth sulfate, cocamidopropyl betaine, sodium chloride, fragrance, citric acid, methylchloroisothiazolinone. For external use only. Avoid contact with eyes.",
    avoiding: [],
    levels: ["simple"],
  },
  { id: "long", labelText: `Snack Cakes\nIngredients: ${LONG}.\nContains: Wheat, Milk, Egg, Soy.`, avoiding: ["dairy"], levels: ["simple"] },
  {
    id: "garbled",
    labelText:
      "lNGREDlENTS: SUGAR, P4LM 0IL, ENRlCHED FL0UR (WHEAT FLOUR, NlACIN), COC0A, SOY LECIT HIN, VANlLLlN, SALT. C0NTAINS: WHEAT, S0Y. ~~ :: Best by 0S/2!",
    avoiding: [],
    levels: ["simple"],
  },
];

interface Usage {
  promptTokenCount?: number;
  candidatesTokenCount?: number;
  cachedContentTokenCount?: number;
  thoughtsTokenCount?: number;
}

async function main() {
  const filter = process.argv[2];
  let usage: Usage = {};
  // Wraps fetch only to read usageMetadata (token counts, cache hits); the request is untouched.
  const spy: typeof fetch = async (input, init) => {
    const res = await fetch(input, init);
    const body = await res.clone().json().catch(() => null);
    usage = (body as { usageMetadata?: Usage } | null)?.usageMetadata ?? {};
    return res;
  };
  const generate = geminiGenerate({ apiKey: readKey(), model: MODEL, fetch: spy });
  const log = console.log;
  console.log(`model ${MODEL}, prompt ${PROMPT_VERSION}, system prompt ${SYSTEM_PROMPT.length} chars`);

  const totals = { calls: 0, in: 0, out: 0, ms: 0, overLimit: 0, falseFoodFlags: 0 };
  for (const c of CASES.filter((c) => !filter || c.id.includes(filter))) {
    let names = splitIngredients(c.labelText);
    if (names.length > MAX_SPLIT) names = [];
    const need = names.map((_, i) => i + 1);
    for (const level of c.levels) {
      usage = {};
      const t0 = performance.now();
      console.log = () => {}; // geminiGenerate logs token counts; we print our own
      const result = await generate({
        system: SYSTEM_PROMPT,
        user: userMessage({ labelText: c.labelText, avoiding: c.avoiding, level, names, need, strict: false }),
        schema: modelSchema,
      });
      console.log = log;
      const ms = Math.round(performance.now() - t0);
      totals.calls++;
      totals.ms += ms;
      totals.in += usage.promptTokenCount ?? 0;
      totals.out += usage.candidatesTokenCount ?? 0;
      const head = `\n[${c.id} / ${level}] ${ms} ms, in ${usage.promptTokenCount} (cached ${usage.cachedContentTokenCount ?? 0}), out ${usage.candidatesTokenCount}${usage.thoughtsTokenCount ? `, thoughts ${usage.thoughtsTokenCount}` : ""}`;
      if (result.kind !== "ok") {
        console.log(`${head}\n  FAILED: ${result.kind}`);
        continue;
      }
      const raw = JSON.parse(result.text);
      const over = limitViolations(raw);
      const overCount = Object.values(over).reduce((a, b) => a + b, 0);
      totals.overLimit += overCount;
      const s = sanitizeAnswer(raw, { count: names.length, need });
      if (!s) {
        console.log(`${head}\n  UNUSABLE answer`);
        continue;
      }
      const a = s.answer;
      if (a.isFoodLabel !== (c.id !== "shampoo")) totals.falseFoodFlags++;
      const nameOf = (n: number) => names[n - 1] ?? a.cards.find((x) => x.n === n)?.name ?? `#${n}`;
      console.log(head);
      console.log(`  isFoodLabel ${raw.isFoodLabel}  verdict ${raw.verdict}  cacheable ${s.cacheable}  cards ${a.cards.length}/${names.length || "?"}`);
      console.log(`  headline: ${raw.headline}`);
      console.log(`  summary: ${raw.summary}`);
      console.log(`  over limit before sanitize: ${overCount ? JSON.stringify(over) : "none"}`);
      const rawMatches = Array.isArray(raw.avoidMatches) ? raw.avoidMatches : [];
      console.log(`  avoidMatches raw: ${rawMatches.map((m: { n: number; note: string }) => `${m.n} ${nameOf(m.n)}: "${m.note}"`).join(" | ") || "none"}`);
      if (rawMatches.length !== a.avoidMatches.length) console.log(`  avoidMatches kept: ${a.avoidMatches.map((m) => m.n).join(", ") || "none"}`);
      console.log(`  simpleNames: ${a.cards.map((x) => `${x.name} -> ${x.simpleName}`).join("; ")}`);
      if (level !== "simple" || c.id === "candy") {
        const ex = a.cards[0];
        if (ex) console.log(`  e.g. ${ex.name}: [${ex.descriptor}] ${ex.whatItDoes} / ${ex.inYourBody} / need ${ex.needIt}: ${ex.needItWhy} / ${ex.flag} ${ex.flagNote ?? ""}`);
      }
    }
  }
  console.log(
    `\nTOTAL ${totals.calls} calls, avg ${Math.round(totals.ms / Math.max(1, totals.calls))} ms, tokens in ${totals.in} / out ${totals.out}, over-limit fields ${totals.overLimit}, wrong isFoodLabel ${totals.falseFoodFlags}`,
  );
}

await main();
