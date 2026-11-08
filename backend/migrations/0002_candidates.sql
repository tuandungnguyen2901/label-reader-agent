-- Two-source agreement gate for shared ingredient cards (see src/store.ts).
-- A newly written card waits here and is never served. It moves into ingredient_cache only when a second
-- request from a different requester writes an agreeing card for the same key.
-- requester is a salted SHA-256 of the client IP (CACHE_SALT); the raw IP is never stored.
-- alias_key: the OCR-corrected name's card key, also written when the card is promoted (or NULL).
CREATE TABLE IF NOT EXISTS card_candidates (
  key        TEXT PRIMARY KEY,
  alias_key  TEXT,
  card       TEXT NOT NULL,
  requester  TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS card_candidates_expires ON card_candidates (expires_at);

