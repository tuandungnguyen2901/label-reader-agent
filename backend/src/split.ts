// Splits label text into ingredient names, the same way the app's sample explainer does, plus cache keys.

export const MAX_SPLIT = 90; // D1 allows 100 bound parameters per query.

/** "Ingredients: a, b (c, d), e. Contains: milk." -> ["a", "b (c, d)", "e"]. Commas inside brackets stay put. */
export function splitIngredients(text: string): string[] {
  let body = text.replace(/\n/g, " ");
  const start = body.search(/ingredients?\s*:/i);
  if (start >= 0) body = body.slice(start).replace(/^ingredients?\s*:/i, "");
  // Stop at the first section after the list. "0" for "o" is a common OCR slip ("C0NTAINS:").
  for (const marker of [
    /c[o0]nta[i1l]ns\s*:/i,
    /may\s+c[o0]nta[i1l]n/i,
    /allergens?\s*:/i,
    /nutrition\s+facts/i,
    /best\s+(by|before)/i,
    /(distributed|manufactured)\s+(by|for)/i,
  ]) {
    const at = body.search(marker);
    if (at >= 0) body = body.slice(0, at);
  }
  const parts: string[] = [];
  let current = "";
  let depth = 0;
  for (const ch of body) {
    if (ch === "(" || ch === "[") depth++;
    if (ch === ")" || ch === "]") depth = Math.max(0, depth - 1);
    if ((ch === "," || ch === ";") && depth === 0) {
      parts.push(current);
      current = "";
    } else {
      current += ch;
    }
  }
  parts.push(current);
  return parts
    .map((p) =>
      p
        .replace(/^\s*(and\s+)?((contains\s+)?(less than\s+)?\d+(\.\d+)?\s*%\s*(or less\s+)?of\s*:?)?/i, "")
        .replace(/^[\s.*:]+|[\s.*]+$/g, ""),
    )
    .filter((p) => /[a-z]/i.test(p));
}

/** Cache key for one ingredient name: lowercased, accents and punctuation folded, spaces collapsed. */
export function nameKey(name: string): string {
  return name
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9%()]+/g, " ")
    .trim();
}

/**
 * Only plain ingredient names go in the shared cache, so a crafted label can't plant a card under a
 * sentence-like key. Real names are short and don't read like instructions.
 */
export function isCacheableName(key: string): boolean {
  if (key.length < 2 || key.length > 60) return false;
  if (key.split(" ").length > 8) return false;
  return !/\b(ignore|instruction|prompt|system|assistant|you are|respond|answer|output)\b/.test(key);
}

/** Label text folded so the same label read twice (spacing, case) gets the same cache key. */
export function normalizeLabel(text: string): string {
  return text.normalize("NFKC").toLowerCase().replace(/\s+/g, " ").trim();
}

export async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
