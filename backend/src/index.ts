// Cloudflare Worker: POST /v1/explain -> (cache) -> Gemini or Claude -> analysis JSON. Contract: docs/BACKEND.md.
import { handle } from "./handler.ts";
import type { RateLimiter } from "./handler.ts";
import { claudeGenerate, geminiGenerate } from "./llm.ts";
import type { Generate } from "./llm.ts";
import { makeExplain } from "./pipeline.ts";
import { D1Store } from "./store.ts";
import type { D1Like } from "./store.ts";

interface Env {
  /** "gemini" (default when GEMINI_API_KEY is set) or "claude". */
  LLM_PROVIDER?: string;
  GEMINI_API_KEY?: string;
  GEMINI_MODEL?: string;
  GEMINI_THINKING_LEVEL?: string;
  ANTHROPIC_API_KEY?: string;
  CLAUDE_MODEL?: string;
  /** D1 cost cache. Optional: without it every scan calls the model. */
  DB?: D1Like;
  LIMITER?: RateLimiter;
  /** Salt for the requester hash used by the cache's two-source check (wrangler secret put CACHE_SALT). */
  CACHE_SALT?: string;
}

function pickModel(env: Env): Generate | null {
  const provider = env.LLM_PROVIDER || (env.GEMINI_API_KEY ? "gemini" : "claude");
  if (provider === "gemini" && env.GEMINI_API_KEY) {
    return geminiGenerate({
      apiKey: env.GEMINI_API_KEY,
      model: env.GEMINI_MODEL || "gemini-3.5-flash-lite",
      thinkingLevel: env.GEMINI_THINKING_LEVEL || undefined,
    });
  }
  if (provider === "claude" && env.ANTHROPIC_API_KEY) {
    return claudeGenerate(env.ANTHROPIC_API_KEY, env.CLAUDE_MODEL || "claude-opus-5-5");
  }
  return null;
}

export default {
  async fetch(request: Request, env: Env, ctx: { waitUntil(p: Promise<unknown>): void }): Promise<Response> {
    const generate = pickModel(env);
    if (!generate && new URL(request.url).pathname !== "/health") {
      return new Response("Server not configured", { status: 500 });
    }
    const explain = makeExplain({
      generate: generate!,
      store: env.DB ? new D1Store(env.DB) : undefined,
      defer: (p) => ctx.waitUntil(p.catch((e) => console.error("cache write failed", String(e).slice(0, 80)))),
    });
    const started = Date.now();
    const res = await handle(request, explain, env.LIMITER, { cacheSalt: env.CACHE_SALT });
    console.log(JSON.stringify({ status: res.status, ms: Date.now() - started }));
    return res;
  },
};
