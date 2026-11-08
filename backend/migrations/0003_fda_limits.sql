-- FDA ingredient limits ("allowance amounts") for common food-label ingredients. Read-only reference data,
-- loaded by `npm run fda:seed` from data/fda-limits.json (built by `npm run fda:crawl`). See src/fda.ts.
-- Only adds tables; the cache tables from 0001/0002 are untouched.
--
-- limit_type:
--   max_in_food  a maximum use level printed in 21 CFR (amount + unit, applies_to = food or basis)
--   adi          acceptable daily intake FDA has published (mg/kg body weight/day; amount NULL if FDA says none specified)
--   daily_value  Daily Value from 21 CFR 101.9 (a label reference amount, not a legal limit)
--   gmp          no limit other than good manufacturing practice (amount NULL)
--   prohibited   not allowed in human food (21 CFR 189, or revoked)
--   other        listed, but the source gives no single number (amount NULL; see notes / the regulation)
-- amount is only ever a number printed in the source; never estimated.
CREATE TABLE IF NOT EXISTS fda_limits (
  id           TEXT PRIMARY KEY,
  name_key     TEXT NOT NULL,              -- nameKey(display_name), see src/split.ts
  display_name TEXT NOT NULL,
  synonyms     TEXT NOT NULL DEFAULT '[]', -- JSON array of other names (display only; matching uses fda_aliases)
  limit_type   TEXT NOT NULL CHECK (limit_type IN ('max_in_food', 'adi', 'daily_value', 'gmp', 'prohibited', 'other')),
  amount       REAL,
  unit         TEXT,
  applies_to   TEXT,
  notes        TEXT,
  cfr_citation TEXT,                       -- e.g. "21 CFR 184.1733"
  source_url   TEXT NOT NULL,
  retrieved_at TEXT NOT NULL,              -- ISO date the source was downloaded
  snapshot     TEXT NOT NULL               -- dataset version; the seed drops rows from older snapshots
);

CREATE INDEX IF NOT EXISTS fda_limits_name_key ON fda_limits (name_key);

-- Other spellings -> name_key of fda_limits rows (FDA inventory synonyms, "Red 40" per 21 CFR 101.22(k)(1), ...).
-- One alias can point at several names (e.g. a substance listed under two regulations).
CREATE TABLE IF NOT EXISTS fda_aliases (
  alias_key TEXT NOT NULL,
  name_key  TEXT NOT NULL,
  alias     TEXT NOT NULL,
  source    TEXT NOT NULL,
  snapshot  TEXT NOT NULL,
  PRIMARY KEY (alias_key, name_key)
);
