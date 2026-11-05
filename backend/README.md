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
