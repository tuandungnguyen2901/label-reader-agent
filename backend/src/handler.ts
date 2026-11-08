// Request handling with no SDK import, so it can be unit-tested with a fake explainer.
import { sha256 } from "./split.ts";

export const MAX_LABEL_CHARS = 8000;
export const MAX_AVOID = 20;
export const MAX_AVOID_CHARS = 60;
/** Optional front-of-pack text, only used to name the product. Longer text is cut, not rejected. */
export const MAX_FRONT_CHARS = 1500;

export const LEVELS = ["simplest", "simple", "detailed"] as const;
export type Level = (typeof LEVELS)[number];

export interface ExplainRequest {
  labelText: string;
  /** Other readable text from the package (front, company lines), only for the product name. Never logged. */
  frontText?: string;
  avoiding: string[];
  level: Level;
  strict: boolean;
  /** Salted SHA-256 of the client IP, for the cache's two-source check. Never the raw IP. */
  requester?: string;
}

/** Used when CACHE_SALT isn't set. Set CACHE_SALT so requester hashes can't be matched to IPs offline. */
export const DEFAULT_CACHE_SALT = "label-reader-cache-salt-v1";

export async function requesterHash(ip: string, salt?: string): Promise<string> {
  return sha256(`${salt || DEFAULT_CACHE_SALT}\u0000${ip}`);
}

/** Result of one Claude call. `ok` carries the JSON text; the other kinds map to HTTP statuses. */
export type ExplainResult =
  | { kind: "ok"; json: string }
  | { kind: "busy" } // rate limited upstream -> 429
  | { kind: "timeout" } // -> 504
  | { kind: "declined" } // safety refusal or truncated answer -> 502
  | { kind: "error" }; // anything else -> 502

export type Explain = (req: ExplainRequest) => Promise<ExplainResult>;

export interface RateLimiter {
  limit(opts: { key: string }): Promise<{ success: boolean }>;
}

const text = (body: string, status: number) =>
  new Response(body, { status, headers: { "Content-Type": "text/plain; charset=utf-8" } });

/** Validates the body per docs/BACKEND.md. Returns the request or an error message. */
export function parseBody(body: unknown): ExplainRequest | string {
  if (typeof body !== "object" || body === null || Array.isArray(body)) return "Body must be a JSON object";
  const b = body as Record<string, unknown>;
  if (b.schemaVersion !== 1) return "Unsupported schemaVersion";
  const labelText = typeof b.labelText === "string" ? b.labelText.trim() : "";
  if (!labelText) return "labelText is required";
  if (labelText.length > MAX_LABEL_CHARS) return "labelText is too long";
  if (b.avoiding !== undefined && !Array.isArray(b.avoiding)) return "avoiding must be an array";
  const seen = new Set<string>();
  const avoiding: string[] = [];
  for (const a of (b.avoiding as unknown[] | undefined) ?? []) {
    if (typeof a !== "string") continue;
    const item = a.trim().slice(0, MAX_AVOID_CHARS);
    if (!item || seen.has(item.toLowerCase())) continue;
    seen.add(item.toLowerCase());
    avoiding.push(item);
    if (avoiding.length === MAX_AVOID) break;
  }
  // Older apps don't send a level; unknown values fall back to the default rather than failing the scan.
  const level: Level = LEVELS.includes(b.level as Level) ? (b.level as Level) : "simple";
  const out: ExplainRequest = { labelText, avoiding, level, strict: b.strict === true };
  // Optional and lenient: older apps don't send it, and a wrong type is ignored rather than failing the scan.
  const front = typeof b.frontText === "string" ? b.frontText.replace(/[^\S\n]+/g, " ").replace(/\s*\n\s*/g, "\n").trim().slice(0, MAX_FRONT_CHARS).trim() : "";
  if (front) out.frontText = front;
  return out;
}

export async function handle(
  request: Request,
  explain: Explain,
  limiter?: RateLimiter,
  opts: { cacheSalt?: string } = {},
): Promise<Response> {
  const { pathname } = new URL(request.url);
  if (pathname === "/health" && request.method === "GET") return text("ok", 200);
  if (pathname !== "/v1/explain") return text("Not found", 404);
  if (request.method !== "POST") return text("Method not allowed", 405);

  const ip = request.headers.get("CF-Connecting-IP");
  if (limiter) {
    const key = ip ?? "unknown";
    const { success } = await limiter.limit({ key });
    if (!success) return text("Busy", 429);
  }

  const raw = await request.text();
  if (raw.length > MAX_LABEL_CHARS * 2 + MAX_FRONT_CHARS * 2 + 4096) return text("Body too large", 413);
  let body: unknown;
  try {
    body = JSON.parse(raw);
  } catch {
    return text("Bad JSON", 400);
  }
  const parsed = parseBody(body);
  if (typeof parsed === "string") return text(parsed, 400);

  if (ip) parsed.requester = await requesterHash(ip, opts.cacheSalt);
  const result = await explain(parsed);
  switch (result.kind) {
    case "ok":
      return new Response(result.json, { status: 200, headers: { "Content-Type": "application/json" } });
    case "busy":
      return text("Busy", 429);
    case "timeout":
      return text("Timeout", 504);
    case "declined":
      return text("Declined", 502);
    default:
      return text("Upstream error", 502);
  }
}
