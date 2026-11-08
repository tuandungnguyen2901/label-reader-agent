# Label Reader proxy (Cloudflare Worker)

The app reads the label on the phone (Apple Vision OCR), then sends only the text here.
This Worker calls Claude and returns the short, plain-language analysis JSON the app shows.
Contract: [`docs/BACKEND.md`](../docs/BACKEND.md).

```
iPhone: photo/camera → on-device OCR → label text ──POST /v1/explain──▶ Worker ──▶ Claude
                                                       ◀── analysis JSON ──┘
```

- Holds the API key (a Worker secret) and the prompt; the app sends data only.
- Structured outputs, so the answer is valid JSON by construction.
- `fallbacks: "default"`: if Claude declines a request on safety grounds, the API re-runs it on its
  recommended fallback model.
- Per-IP rate limit (20/min), input caps, no body logging, 25 s upstream timeout (the app waits 30 s).

## Deploy (one time, ~5 minutes)

You need a free Cloudflare account and an Anthropic API key (console.anthropic.com).

```sh
cd backend
npm install
npx wrangler login                          # opens the browser
npx wrangler secret put ANTHROPIC_API_KEY   # paste the key when asked
npx wrangler deploy
```

`deploy` prints the URL, e.g. `https://label-reader-proxy.<you>.workers.dev`. Check it:

```sh
curl https://label-reader-proxy.<you>.workers.dev/health        # -> ok
curl -s https://label-reader-proxy.<you>.workers.dev/v1/explain \
  -H 'Content-Type: application/json' \
  -d '{"schemaVersion":1,"labelText":"Ingredients: oats, sugar, peanuts, salt","avoiding":["peanuts"],"strict":false}'
```

## Point the app at it

In the app: **Settings → Explanations**, paste the URL (no `/v1/explain`) into the address field,
and turn **Sample answers (offline)** off. Or bake it in at build time with the Info.plist key `LRProxyURL`.

## Develop and test

```sh
npm test            # unit tests (no network, fake Claude)
npm run typecheck
echo 'ANTHROPIC_API_KEY=sk-ant-...' > .dev.vars   # gitignored
npm run dev         # http://localhost:8787 ; the simulator can use http://localhost:8787
```

## Settings

| Setting | Where | Default |
|---|---|---|
| `ANTHROPIC_API_KEY` | `wrangler secret put` | required |
| `CLAUDE_MODEL` | `wrangler.toml` `[vars]` | `claude-opus-5-5` |
| Rate limit | `wrangler.toml` `[[ratelimits]]` | 20 requests / 60 s per IP |

Cost and speed: each scan is one Claude call with `effort: "low"`. If answers take too long on big
labels (the app gives up at 30 s), switch `CLAUDE_MODEL` to a faster model such as
`claude-haiku-5-5` and redeploy.

## Cost cache

D1 database `label-reader-cache` (see `wrangler.toml`). Two layers: whole answers (keyed by a hash of
label text, level and avoid list) and per-ingredient cards shared by everyone.

- **Two-source gate.** A newly written card is only a candidate (`card_candidates`, never served). It is
  promoted when a later scan from a different requester writes a card that agrees on simple name, "need it"
  and flag. Requester = salted SHA-256 of the client IP (`npx wrangler secret put CACHE_SALT`); the IP itself
  is never stored.
- **No personal wording.** A card that mentions the scan's avoid list or says "you said / your diet / for you"
  is shown in that answer but never offered to the cache.
- **OCR fixes.** When the model corrects a misspelled name ("sugr" -> "Sugar"), the agreed card is stored under
  both names.

Apply schema changes after pulling (then deploy):

```sh
npm run cache:migrate     # = npx wrangler d1 migrations apply label-reader-cache --remote
```

Remove a bad card for one ingredient (every reading level, served and candidate rows):

```sh
npm run cache:purge -- "red 40"          # add --local for the dev database
```

Whole answers that already contain the bad card expire within 30 days; to drop them all now:
`npx wrangler d1 execute label-reader-cache --remote --command "DELETE FROM label_cache"`.

## FDA ingredient limits dataset

Reference data for "FDA allows up to X" (the allowance amount). Not wired into answers yet; read it with
`getFdaLimits(db, names)` (or `MemoryFdaLimits` from the JSON) in `src/fda.ts`, which matches by `nameKey` and by alias
(FDA inventory synonyms, "Red 40" / "Red 40 Lake", "gum arabic", ...).

Tables (`migrations/0003_fda_limits.sql`): `fda_limits` (one row per limit statement; an ingredient can have several,
e.g. per food) and `fda_aliases`. Every row carries `source_url`, `cfr_citation` (when one exists) and `retrieved_at`.

| `limit_type` | Meaning | `amount` |
|---|---|---|
| `max_in_food` | Maximum use level in 21 CFR; `applies_to` names the food or basis ("of the oil or fat content") | number + `unit` |
| `adi` | Acceptable daily intake FDA published (sweeteners) | mg/kg bw/day, or null when FDA says none specified |
| `daily_value` | 21 CFR 101.9 Daily Value (adults and children 4+). A label reference, not a legal limit | number + `unit` |
| `gmp` | No limit other than good manufacturing practice | null |
| `prohibited` | 21 CFR 189 subpart C, or a published revocation (FD&C Red No. 3 in food from 2027-01-15) | null |
| `other` | Listed, but the source gives no single number (see `notes` / the regulation) | null |

Numbers are only ever copied from the source text; nothing is estimated. A substance can have rows from more than one
regulation (e.g. BHA in 172.110 per-food ppm table and 182.3169 "0.02 percent of fat or oil").

Sources (official only):

- eCFR API, title 21: parts 172, 180, 182, 184 (additives, GRAS), 73 and 74 subpart A (color additives for food),
  189 subpart C (prohibited), 101.9 (Daily Values), 101.22(k)(1) (allows "Red 40" style label names).
- FDA, [Aspartame and Other Sweeteners in Food](https://www.fda.gov/food/food-additives-petitions/aspartame-and-other-sweeteners-food) (ADIs).
- FDA [Substances Added to Food inventory](https://www.hfpappexternal.fda.gov/scripts/fdcc/?set=FoodSubstances) export (synonyms; it has no E-numbers).
- Federal Register API, only for amendments the eCFR text links as published but not yet in effect.

Refresh and load:

```sh
npm run fda:crawl                  # fetch (cached in data/raw/, gitignored) -> data/fda-limits.json + data/fda-seed.sql
npm run fda:crawl -- --refresh     # re-download everything (polite: 2 at a time, User-Agent LabelReader-dataset/1.0)
npm run fda:migrate:local          # = wrangler d1 migrations apply label-reader-cache --local
npm run fda:seed -- --local        # upsert the snapshot; rows from older snapshots are removed
npx wrangler d1 execute label-reader-cache --local --command "SELECT * FROM fda_limits WHERE name_key = 'sodium benzoate'"
```

For production: `npm run cache:migrate`, then `npm run fda:seed -- --remote`. Commit the new `data/fda-limits.json` with
any refresh, and skim `git diff` of it: the parser is regex-based, so wording changes in the CFR can add or drop rows.
