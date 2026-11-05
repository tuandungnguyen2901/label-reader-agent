// JSON schema for the analysis the app decodes (see docs/BACKEND.md and Models/LabelAnalysis.swift).
// Used with structured outputs so Claude's answer is valid JSON by construction.

const ingredient = {
  type: "object",
  additionalProperties: false,
  required: ["name", "descriptor", "whatItDoes", "inYourBody", "needIt", "needItWhy", "flag", "flagNote"],
  properties: {
    name: { type: "string" },
    descriptor: { type: "string" },
    whatItDoes: { type: "string" },
    inYourBody: { type: "string" },
    needIt: { type: "boolean" },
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
