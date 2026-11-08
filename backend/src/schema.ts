// JSON schema for the analysis the app decodes (see docs/BACKEND.md and Models/LabelAnalysis.swift).
// Used with structured outputs (Gemini responseJsonSchema / Claude output_config) so answers are valid JSON.

export const ingredient = {
  type: "object",
  additionalProperties: false,
  required: ["name", "simpleName", "descriptor", "whatItDoes", "inYourBody", "need", "needItWhy", "flag", "flagNote"],
  properties: {
    name: { type: "string" },
    simpleName: { type: "string" },
    descriptor: { type: "string" },
    whatItDoes: { type: "string" },
    inYourBody: { type: "string" },
    need: { type: "string", enum: ["need", "okay", "skip"] },
    needItWhy: { type: "string" },
    flag: { type: "string", enum: ["ok", "note", "watch"] },
    flagNote: { type: ["string", "null"] },
  },
};

// Optional: only numbers printed on the label. Every field optional; the app treats missing as unknown.
const nutrition = {
  type: "object",
  additionalProperties: false,
  properties: {
    servingsPerPack: { type: "number" },
    servingSize: { type: "string" },
    calories: { type: "number" },
    addedSugarG: { type: "number" },
    sodiumMg: { type: "number" },
    saturatedFatG: { type: "number" },
    caffeineMg: { type: "number" },
    statedAdditives: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["additive", "mgPerServing"],
        properties: { additive: { type: "string" }, mgPerServing: { type: "number" } },
      },
    },
  },
};

export const analysisSchema = {
  type: "object",
  additionalProperties: false,
  required: ["headline", "summary", "verdict", "allergens", "ingredients"],
  properties: {
    headline: { type: "string" },
    summary: { type: "string" },
    verdict: { type: "string", enum: ["good", "okay", "caution"] },
    allergens: { type: "array", items: { type: "string" } },
    ingredients: { type: "array", items: ingredient },
    nutrition,
  },
};

// What the model returns. Cards come only for ingredients that aren't cached yet, keyed by their number `n`
// in the <ingredients> list; the Worker merges them with cached cards into `analysisSchema` for the app.
// Avoid-list matches are separate so a card can be cached and shared without anyone's avoid list in it.
export const modelSchema = {
  type: "object",
  additionalProperties: false,
  required: ["isFoodLabel", "headline", "summary", "verdict", "allergens", "cards", "avoidMatches"],
  properties: {
    // First, so the model decides it before writing anything else. False -> no cards, nothing cached.
    isFoodLabel: { type: "boolean" },
    headline: { type: "string" },
    summary: { type: "string" },
    verdict: { type: "string", enum: ["good", "okay", "caution"] },
    allergens: { type: "array", items: { type: "string" } },
    cards: {
      type: "array",
      items: {
        ...ingredient,
        required: ["n", ...ingredient.required],
        properties: { n: { type: "integer" }, ...ingredient.properties },
      },
    },
    avoidMatches: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["n", "note"],
        properties: { n: { type: "integer" }, note: { type: "string" } },
      },
    },
    nutrition,
  },
};
