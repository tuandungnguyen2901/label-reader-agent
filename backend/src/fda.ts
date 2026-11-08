// FDA ingredient limits ("allowance amounts"), loaded into D1 by scripts/fda-seed.ts from data/fda-limits.json.
// Read-only at runtime. Not wired into answers yet.
//
// Tables (migrations/0003_fda_limits.sql):
//   fda_limits:  one row per limit statement (an ingredient can have several: per food, per source).
//   fda_aliases: other spellings (inventory synonyms, "Red 40", "sweet basil") -> the name_key of fda_limits rows.
import { nameKey } from "./split.ts";
import { MAX_KEYS_PER_QUERY } from "./store.ts";
import type { D1Like } from "./store.ts";

export type LimitType = "max_in_food" | "adi" | "daily_value" | "gmp" | "prohibited" | "other";

export const LIMIT_TYPES: readonly LimitType[] = ["max_in_food", "adi", "daily_value", "gmp", "prohibited", "other"];

export interface FdaLimit {
  id: string;
  name_key: string;
  display_name: string;
  synonyms: string[];
  limit_type: LimitType;
  /** Only ever a number printed in the source. null when the source gives none (gmp, prohibited, most "other"). */
  amount: number | null;
  /** "%", "ppm", "mg", "mg per pound", "mg/kg bw/day", "g", "mcg RAE", ... */
  unit: string | null;
  /** Which food or basis the amount applies to, e.g. "of the oil or fat content of the food" or "Mayonnaise". */
  applies_to: string | null;
  notes: string | null;
  cfr_citation: string | null;
  source_url: string;
  retrieved_at: string;
  snapshot: string;
}

export interface FdaAlias {
  alias_key: string;
  name_key: string;
  alias: string;
  source: string;
}

export interface FdaSnapshot {
  snapshot: string;
  generated_at: string;
  sources: { name: string; url: string; retrieved_at: string | null; ok: boolean; note?: string }[];
  limits: FdaLimit[];
  aliases: FdaAlias[];
}

export interface FdaLimitStore {
  /** Rows for each asked name (keyed by nameKey of the name), matched directly or through an alias. */
  lookup(names: string[]): Promise<Map<string, FdaLimit[]>>;
}

function keysOf(names: string[]): string[] {
  return [...new Set(names.map(nameKey).filter((k) => k.length >= 2))];
}

/** Groups rows by the asked key: direct matches first, then rows reached through aliases. */
function assemble(keys: string[], aliasTargets: Map<string, Set<string>>, byKey: Map<string, FdaLimit[]>) {
  const out = new Map<string, FdaLimit[]>();
  for (const k of keys) {
    const seen = new Set<string>();
    const rows: FdaLimit[] = [];
    for (const target of [k, ...(aliasTargets.get(k) ?? [])]) {
      for (const r of byKey.get(target) ?? []) {
        if (!seen.has(r.id)) {
          seen.add(r.id);
          rows.push(r);
        }
      }
    }
    if (rows.length) out.set(k, rows);
  }
  return out;
}

interface Row extends Omit<FdaLimit, "synonyms"> {
  synonyms: string;
}

function fromRow(r: Row): FdaLimit {
  let synonyms: string[] = [];
  try {
    const v = JSON.parse(r.synonyms);
    if (Array.isArray(v)) synonyms = v.filter((x): x is string => typeof x === "string");
  } catch {
    // Bad synonyms JSON: treat as none.
  }
  return { ...r, amount: r.amount === null ? null : Number(r.amount), synonyms };
}

const marks = (n: number) => Array.from({ length: n }, () => "?").join(",");

export class D1FdaLimits implements FdaLimitStore {
  private db: D1Like;
  constructor(db: D1Like) {
    this.db = db;
  }

  async lookup(names: string[]) {
    const keys = keysOf(names);
    const aliasTargets = new Map<string, Set<string>>();
    for (let i = 0; i < keys.length; i += MAX_KEYS_PER_QUERY) {
      const chunk = keys.slice(i, i + MAX_KEYS_PER_QUERY);
      const { results } = await this.db
        .prepare(`SELECT alias_key, name_key FROM fda_aliases WHERE alias_key IN (${marks(chunk.length)})`)
        .bind(...chunk)
        .all<{ alias_key: string; name_key: string }>();
      for (const a of results) {
        if (!aliasTargets.has(a.alias_key)) aliasTargets.set(a.alias_key, new Set());
        aliasTargets.get(a.alias_key)!.add(a.name_key);
      }
    }
    const targets = [...new Set([...keys, ...[...aliasTargets.values()].flatMap((s) => [...s])])];
    const byKey = new Map<string, FdaLimit[]>();
    for (let i = 0; i < targets.length; i += MAX_KEYS_PER_QUERY) {
      const chunk = targets.slice(i, i + MAX_KEYS_PER_QUERY);
      const { results } = await this.db
        .prepare(
          "SELECT id, name_key, display_name, synonyms, limit_type, amount, unit, applies_to, notes, cfr_citation, source_url, retrieved_at, snapshot " +
            `FROM fda_limits WHERE name_key IN (${marks(chunk.length)}) ORDER BY name_key, limit_type, id`,
        )
        .bind(...chunk)
        .all<Row>();
      for (const r of results) {
        const row = fromRow(r);
        if (!byKey.has(row.name_key)) byKey.set(row.name_key, []);
        byKey.get(row.name_key)!.push(row);
      }
    }
    return assemble(keys, aliasTargets, byKey);
  }
}

/** In-memory variant (tests, or running from the JSON snapshot without D1). Same matching rules as D1FdaLimits. */
export class MemoryFdaLimits implements FdaLimitStore {
  private byKey = new Map<string, FdaLimit[]>();
  private aliases = new Map<string, Set<string>>();

  constructor(limits: FdaLimit[], aliases: FdaAlias[] = []) {
    for (const r of limits) {
      if (!this.byKey.has(r.name_key)) this.byKey.set(r.name_key, []);
      this.byKey.get(r.name_key)!.push(r);
    }
    for (const a of aliases) {
      if (!this.aliases.has(a.alias_key)) this.aliases.set(a.alias_key, new Set());
      this.aliases.get(a.alias_key)!.add(a.name_key);
    }
  }

  static fromSnapshot(s: Pick<FdaSnapshot, "limits" | "aliases">) {
    return new MemoryFdaLimits(s.limits, s.aliases);
  }

  async lookup(names: string[]) {
    const keys = keysOf(names);
    const targets = new Map<string, Set<string>>();
    for (const k of keys) {
      const t = this.aliases.get(k);
      if (t) targets.set(k, t);
    }
    return assemble(keys, targets, this.byKey);
  }
}

/** Rows for each label name (keyed by nameKey(name)), matched by name or alias. */
export function getFdaLimits(db: D1Like, names: string[]): Promise<Map<string, FdaLimit[]>> {
  return new D1FdaLimits(db).lookup(names);
}
