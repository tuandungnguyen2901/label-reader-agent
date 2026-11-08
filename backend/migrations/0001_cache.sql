-- Cost cache. Keys are SHA-256 hashes (see src/pipeline.ts); no readable label text or avoid lists.
CREATE TABLE IF NOT EXISTS label_cache (
  key        TEXT PRIMARY KEY,
  json       TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS ingredient_cache (
  key        TEXT PRIMARY KEY,
  card       TEXT NOT NULL,
  hits       INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS label_cache_expires ON label_cache (expires_at);
CREATE INDEX IF NOT EXISTS ingredient_cache_expires ON ingredient_cache (expires_at);
