// Cloudflare Worker: POST /v1/explain -> Claude -> analysis JSON. Contract: docs/BACKEND.md.
import Anthropic from "@anthropic-ai/sdk";
import { handle } from "./handler.ts";
import type { Explain, ExplainResult, RateLimiter } from "./handler.ts";
import { SYSTEM_PROMPT, userMessage } from "./prompt.ts";
import { analysisSchema } from "./schema.ts";

interface Env {
  ANTHROPIC_API_KEY: string;
  CLAUDE_MODEL?: string;
  LIMITER?: RateLimiter;
}

function claudeExplainer(env: Env): Explain {
  // The app gives up after 30 s, so answer well before that and never retry here.
  const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY, timeout: 25_000, maxRetries: 0 });
  const model = env.CLAUDE_MODEL || "claude-opus-5-5";

  return async ({ labelText, avoiding, strict }): Promise<ExplainResult> => {
    try {
      const message = await client.beta.messages.create({
        model,
        max_tokens: 8000,
        system: SYSTEM_PROMPT,
        messages: [{ role: "user", content: userMessage(labelText, avoiding, strict) }],
        output_config: {
          effort: "low", // short, well-specified task: keeps latency and cost down
          format: { type: "json_schema", schema: analysisSchema },
        },
        // On a safety decline, the API re-runs the request on its recommended fallback model.
        betas: ["server-side-fallback-2026-07-01"],
        fallbacks: "default",
      });
      if (message.stop_reason === "refusal" || message.stop_reason === "max_tokens") return { kind: "declined" };
      const json = message.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join("");
      return json ? { kind: "ok", json } : { kind: "error" };
    } catch (err) {
      if (err instanceof Anthropic.RateLimitError) return { kind: "busy" };
      if (err instanceof Anthropic.APIConnectionTimeoutError) return { kind: "timeout" };
      // Log the status only; never the label text.
      console.error("claude error", err instanceof Anthropic.APIError ? err.status : "network");
      return { kind: "error" };
    }
  };
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (!env.ANTHROPIC_API_KEY && new URL(request.url).pathname !== "/health") {
      return new Response("Server not configured", { status: 500 });
    }
    const started = Date.now();
    const res = await handle(request, claudeExplainer(env), env.LIMITER);
    console.log(JSON.stringify({ status: res.status, ms: Date.now() - started }));
    return res;
  },
};
