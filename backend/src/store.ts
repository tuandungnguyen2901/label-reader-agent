import { isCacheableName, nameKey } from "./split.ts";

// Cost cache. Two layers in D1:
//   label_cache:      whole answer for (prompt version, level, avoid list, label text) -> no model call at all.
//   ingredient_cache: one card per (prompt version, level, ingredient name), shared across products, so the
//                     model only writes cards for ingredients it hasn't explained before.
//   card_candidates:  newly written cards waiting for a second, agreeing source. Never served.
// Label keys are SHA-256 hashes, so label text and avoid lists are never stored readable. Card keys are
// "<prompt version>:<level>:<ingredient name>", which holds nothing personal.
//
// Two-source agreement: a crafted label could get the model to write a misleading card for a common name,
// which would then be served to everyone. So a new card is only a candidate. It is promoted into
// ingredient_cache when a later generation for the same key, from a different requester (salted IP hash),
// agrees on simpleName, needIt and flag. A disagreeing proposal replaces the candidate (newest wins), so a
// later honest pair can still agree.

export interface Card {
  name: string;
  simpleName: string;
  /** One plain sentence, max 10 words: what it is and why it's there. "" on cards written before p6. */
  plain: string;
  descriptor: string;
  whatItDoes: string;
  inYourBody: string;
  /** "need": the food is made of it; "okay": a helper, fine to have; "skip": only for looks, taste or shelf life. */
  need: "need" | "okay" | "skip";
  /** need !== "skip". Kept for older app builds. */
  needIt: boolean;
  needItWhy: string;
  flag: "ok" | "note" | "watch";
  flagNote: string | null;
}

/** One card offered for the shared cache. `alias` is a second key (the OCR-corrected name) to write on promotion. */
export interface CardProposal {
  key: string;
  alias?: string;
  card: Card;
}

export interface CardTtls {
  cardMs: number;
  candidateMs: number;
}

export interface Store {
  getLabel(key: string, now: number): Promise<string | null>;
  putLabel(key: string, json: string, now: number, ttlMs: number): Promise<void>;
  /** Returns the served (promoted) cards it has, by key. Candidates are never returned. */
  getCards(keys: string[], now: number): Promise<Map<string, Card>>;
  /** Runs each proposal through the agreement gate. `requester` is an opaque hash, never a raw IP. */
  proposeCards(proposals: CardProposal[], requester: string, now: number, ttl: CardTtls): Promise<ProposeResult>;
}

export interface ProposeResult {
  promoted: number;
  pending: number;
}

/** D1 allows 100 bound parameters per query; leave room for the extra ones. */
export const MAX_KEYS_PER_QUERY = 90;

interface Candidate {
  card: Card;
  requester: string;
}

const sameText = (a: unknown, b: unknown) =>
  typeof a === "string" && typeof b === "string" && a.trim().toLowerCase() === b.trim().toLowerCase();

/** Two generations agree when the parts a reader acts on match: the everyday name, need level and flag. */
export function cardsAgree(a: Card, b: Card): boolean {
  return sameText(a.simpleName, b.simpleName) && a.need === b.need && a.flag === b.flag;
}

/** Promote only on a second, different requester with an agreeing card. */
export function shouldPromote(prev: Candidate | undefined, card: Card, requester: string): boolean {
  return !!prev && prev.requester !== requester && cardsAgree(prev.card, card);
}

/** Last proposal per key wins, so one request never counts twice for the same key. */
function dedupe(proposals: CardProposal[]): CardProposal[] {
  return [...new Map(proposals.map((p) => [p.key, p])).values()];
}

/** Minimal D1 surface, so tests and type checks don't need the Workers runtime. */
export interface D1Like {
  prepare(sql: string): {
    bind(...values: unknown[]): {
      first<T>(): Promise<T | null>;
      all<T>(): Promise<{ results: T[] }>;
      run(): Promise<unknown>;
    };
  };
  batch(statements: unknown[]): Promise<unknown>;
}

export class D1Store implements Store {
  private db: D1Like;
  constructor(db: D1Like) {
    this.db = db;
  }

  async getLabel(key: string, now: number) {
    const row = await this.db
      .prepare("SELECT json FROM label_cache WHERE key = ? AND expires_at > ?")
      .bind(key, now)
      .first<{ json: string }>();
    return row?.json ?? null;
  }

  async putLabel(key: string, json: string, now: number, ttlMs: number) {
    await this.db
      .prepare("INSERT OR REPLACE INTO label_cache (key, json, created_at, expires_at) VALUES (?, ?, ?, ?)")
      .bind(key, json, now, now + ttlMs)
      .run();
  }

  async getCards(keys: string[], now: number) {
    const out = new Map<string, Card>();
    for (let i = 0; i < keys.length; i += MAX_KEYS_PER_QUERY) {
      const chunk = keys.slice(i, i + MAX_KEYS_PER_QUERY);
      const { results } = await this.db
        .prepare(`SELECT key, card FROM ingredient_cache WHERE key IN (${marks(chunk)}) AND expires_at > ?`)
        .bind(...chunk, now)
        .all<{ key: string; card: string }>();
      const hit: string[] = [];
      for (const r of results) {
        try {
          out.set(r.key, JSON.parse(r.card) as Card);
          hit.push(r.key);
        } catch {
          // A bad row is just a miss.
        }
      }
      if (hit.length) {
        await this.db
          .prepare(`UPDATE ingredient_cache SET hits = hits + 1 WHERE key IN (${marks(hit)})`)
          .bind(...hit)
          .run();
      }
    }
    return out;
  }

  async proposeCards(proposals: CardProposal[], requester: string, now: number, ttl: CardTtls) {
    const result: ProposeResult = { promoted: 0, pending: 0 };
    const list = dedupe(proposals);
    if (!list.length) return result;

    const prev = new Map<string, Candidate>();
    const keys = list.map((p) => p.key);
    for (let i = 0; i < keys.length; i += MAX_KEYS_PER_QUERY) {
      const chunk = keys.slice(i, i + MAX_KEYS_PER_QUERY);
      const { results } = await this.db
        .prepare(`SELECT key, card, requester FROM card_candidates WHERE key IN (${marks(chunk)}) AND expires_at > ?`)
        .bind(...chunk, now)
        .all<{ key: string; card: string; requester: string }>();
      for (const r of results) {
        try {
          prev.set(r.key, { card: JSON.parse(r.card) as Card, requester: r.requester });
        } catch {
          // A bad row is replaced below.
        }
      }
    }

    const stmts: unknown[] = [];
    for (const p of list) {
      const json = JSON.stringify(p.card);
      if (shouldPromote(prev.get(p.key), p.card, requester)) {
        stmts.push(
          this.db
            .prepare("INSERT OR REPLACE INTO ingredient_cache (key, card, hits, created_at, expires_at) VALUES (?, ?, 0, ?, ?)")
            .bind(p.key, json, now, now + ttl.cardMs),
          this.db.prepare("DELETE FROM card_candidates WHERE key = ?").bind(p.key),
        );
        if (p.alias && p.alias !== p.key) {
          // The corrected name may already have its own agreed card; only fill it if missing or expired.
          stmts.push(
            this.db
              .prepare(
                "INSERT INTO ingredient_cache (key, card, hits, created_at, expires_at) VALUES (?, ?, 0, ?, ?) " +
                  "ON CONFLICT(key) DO UPDATE SET card = excluded.card, hits = 0, created_at = excluded.created_at, " +
                  "expires_at = excluded.expires_at WHERE ingredient_cache.expires_at <= excluded.created_at",
              )
              .bind(p.alias, json, now, now + ttl.cardMs),
          );
        }
        result.promoted++;
      } else {
        stmts.push(
          this.db
            .prepare(
              "INSERT OR REPLACE INTO card_candidates (key, alias_key, card, requester, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)",
            )
            .bind(p.key, p.alias ?? null, json, requester, now, now + ttl.candidateMs),
        );
        result.pending++;
      }
    }
    await this.db.batch(stmts);
    return result;
  }
}

const marks = (keys: string[]) => keys.map(() => "?").join(",");

/** In-memory store for tests and for running without a database. Same rules as D1Store. */
export class MemoryStore implements Store {
  labels = new Map<string, { json: string; expires: number }>();
  cards = new Map<string, { card: Card; expires: number }>();
  candidates = new Map<string, { card: Card; requester: string; alias?: string; expires: number }>();

  async getLabel(key: string, now: number) {
    const hit = this.labels.get(key);
    return hit && hit.expires > now ? hit.json : null;
  }
  async putLabel(key: string, json: string, now: number, ttlMs: number) {
    this.labels.set(key, { json, expires: now + ttlMs });
  }
  async getCards(keys: string[], now: number) {
    const out = new Map<string, Card>();
    for (const k of keys) {
      const hit = this.cards.get(k);
      if (hit && hit.expires > now) out.set(k, hit.card);
    }
    return out;
  }
  async proposeCards(proposals: CardProposal[], requester: string, now: number, ttl: CardTtls) {
    const result: ProposeResult = { promoted: 0, pending: 0 };
    for (const p of dedupe(proposals)) {
      const c = this.candidates.get(p.key);
      const prev = c && c.expires > now ? c : undefined;
      if (shouldPromote(prev, p.card, requester)) {
        this.cards.set(p.key, { card: p.card, expires: now + ttl.cardMs });
        this.candidates.delete(p.key);
        if (p.alias && p.alias !== p.key) {
          const existing = this.cards.get(p.alias);
          if (!existing || existing.expires <= now) this.cards.set(p.alias, { card: p.card, expires: now + ttl.cardMs });
        }
        result.promoted++;
      } else {
        this.candidates.set(p.key, { card: p.card, requester, alias: p.alias, expires: now + ttl.candidateMs });
        result.pending++;
      }
    }
    return result;
  }
}

/**
 * SQL that removes every card for one ingredient name, at every reading level and prompt version, from both
 * the served cache and the candidates (including candidates that would write it as an alias). Used by
 * `npm run cache:purge -- "<name>"`.
 */
export function purgeSql(name: string, levels: readonly string[]): string {
  const key = nameKey(name);
  if (!isCacheableName(key)) throw new Error("Not an ingredient name");
  // nameKey leaves only [a-z0-9%() ], so the name can't close the SQL string; % is a LIKE wildcard, so escape it.
  const pattern = key.replace(/%/g, "\\%");
  const match = (col: string) => levels.map((l) => `${col} LIKE '%:${l}:${pattern}' ESCAPE '\\'`).join(" OR ");
  return (
    `DELETE FROM ingredient_cache WHERE ${match("key")}; ` +
    `DELETE FROM card_candidates WHERE ${match("key")} OR ${match("alias_key")};`
  );
}
