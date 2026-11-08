// One JSON-generating call to a model. Gemini by default; Claude if configured.
// Both use structured outputs with the same JSON schema, so the answer parses by construction.
import Anthropic from "@anthropic-ai/sdk";

export interface GenerateInput {
  system: string;
  user: string;
  schema: Record<string, unknown>;
}

export type GenerateResult =
  | { kind: "ok"; text: string }
  | { kind: "busy" }
  | { kind: "timeout" }
  | { kind: "declined" }
  | { kind: "error" };

export type Generate = (input: GenerateInput) => Promise<GenerateResult>;

/** The app gives up after 30 s; answer (or fail) before that, and never retry here. */
export const UPSTREAM_TIMEOUT_MS = 25_000;

export interface GeminiOptions {
  apiKey: string;
  model: string;
  /** "MINIMAL" | "LOW" | ... Only for models that support thinkingLevel; omit otherwise. */
  thinkingLevel?: string;
  fetch?: typeof fetch;
}

/** Gemini `models.generateContent` with `responseJsonSchema`. The key goes in a header, never the URL. */
export function geminiGenerate(o: GeminiOptions): Generate {
  const doFetch = o.fetch ?? fetch;
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(o.model)}:generateContent`;
  return async ({ system, user, schema }) => {
    let res: Response;
    try {
      res = await doFetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": o.apiKey },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: system }] },
          contents: [{ role: "user", parts: [{ text: user }] }],
          generationConfig: {
            responseMimeType: "application/json",
            responseJsonSchema: schema,
            maxOutputTokens: 8192,
            ...(o.thinkingLevel ? { thinkingConfig: { thinkingLevel: o.thinkingLevel } } : {}),
          },
        }),
        signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
      });
    } catch (err) {
      if (err instanceof Error && (err.name === "TimeoutError" || err.name === "AbortError")) return { kind: "timeout" };
      console.error("gemini network error");
      return { kind: "error" };
    }
    if (res.status === 429) return { kind: "busy" };
    if (!res.ok) {
      console.error("gemini error", res.status); // status only; never the label text
      return { kind: "error" };
    }
    const data = (await res.json()) as GeminiResponse;
    if (data.promptFeedback?.blockReason) return { kind: "declined" };
    const candidate = data.candidates?.[0];
    if (!candidate || (candidate.finishReason && candidate.finishReason !== "STOP")) return { kind: "declined" };
    const text = (candidate.content?.parts ?? [])
      .filter((p) => !p.thought)
      .map((p) => p.text ?? "")
      .join("");
    const u = data.usageMetadata;
    if (u) console.log(JSON.stringify({ tokensIn: u.promptTokenCount, tokensOut: u.candidatesTokenCount }));
    return text ? { kind: "ok", text } : { kind: "error" };
  };
}

interface GeminiResponse {
  candidates?: { content?: { parts?: { text?: string; thought?: boolean }[] }; finishReason?: string }[];
  promptFeedback?: { blockReason?: string };
  usageMetadata?: { promptTokenCount?: number; candidatesTokenCount?: number };
}

/** Claude Messages API with structured outputs. Kept as an alternative provider. */
export function claudeGenerate(apiKey: string, model: string): Generate {
  const client = new Anthropic({ apiKey, timeout: UPSTREAM_TIMEOUT_MS, maxRetries: 0 });
  return async ({ system, user, schema }) => {
    try {
      const message = await client.beta.messages.create({
        model,
        max_tokens: 8000,
        system,
        messages: [{ role: "user", content: user }],
        output_config: { effort: "low", format: { type: "json_schema", schema } },
        betas: ["server-side-fallback-2026-07-01"],
        fallbacks: "default",
      });
      if (message.stop_reason === "refusal" || message.stop_reason === "max_tokens") return { kind: "declined" };
      const text = message.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join("");
      return text ? { kind: "ok", text } : { kind: "error" };
    } catch (err) {
      if (err instanceof Anthropic.RateLimitError) return { kind: "busy" };
      if (err instanceof Anthropic.APIConnectionTimeoutError) return { kind: "timeout" };
      console.error("claude error", err instanceof Anthropic.APIError ? err.status : "network");
      return { kind: "error" };
    }
  };
}
