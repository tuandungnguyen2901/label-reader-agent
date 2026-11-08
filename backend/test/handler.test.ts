import { test } from "node:test";
import assert from "node:assert/strict";
import { handle, parseBody, MAX_LABEL_CHARS, MAX_AVOID, MAX_FRONT_CHARS } from "../src/handler.ts";
import type { Explain, ExplainRequest, ExplainResult } from "../src/handler.ts";

const ok: ExplainResult = { kind: "ok", json: '{"headline":"Salty snack","summary":"A. B.","verdict":"okay","allergens":[],"ingredients":[]}' };

function fake(result: ExplainResult = ok) {
  const calls: ExplainRequest[] = [];
  const explain: Explain = async (r) => { calls.push(r); return result; };
  return { explain, calls };
}

const post = (body: unknown, path = "/v1/explain") =>
  new Request(`https://proxy.test${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "CF-Connecting-IP": "1.2.3.4" },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });

const valid = { schemaVersion: 1, labelText: " Ingredients: water, salt ", avoiding: [], strict: false };

test("valid request returns Claude's JSON with 200", async () => {
  const { explain, calls } = fake();
  const res = await handle(post(valid), explain);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("Content-Type"), "application/json");
  assert.deepEqual(JSON.parse(await res.text()).headline, "Salty snack");
  assert.equal(calls[0].labelText, "Ingredients: water, salt"); // trimmed
});

test("strict flag is passed through for the app's one retry", async () => {
  const { explain, calls } = fake();
  await handle(post({ ...valid, strict: true }), explain);
  assert.equal(calls[0].strict, true);
});

test("bad input is a 4xx and never reaches Claude", async () => {
  const cases: [unknown, number][] = [
    ["{not json", 400],
    [{ ...valid, schemaVersion: 2 }, 400],
    [{ ...valid, labelText: "   " }, 400],
    [{ ...valid, labelText: "x".repeat(MAX_LABEL_CHARS + 1) }, 400],
    [{ ...valid, avoiding: "peanuts" }, 400],
    [[1, 2], 400],
  ];
  for (const [body, status] of cases) {
    const { explain, calls } = fake();
    const res = await handle(post(body), explain);
    assert.equal(res.status, status, JSON.stringify(body).slice(0, 60));
    assert.equal(calls.length, 0);
  }
});

test("level passes through; missing or unknown falls back to simple", async () => {
  for (const [sent, got] of [["simplest", "simplest"], ["detailed", "detailed"], [undefined, "simple"], ["expert", "simple"]]) {
    const { explain, calls } = fake();
    await handle(post({ ...valid, level: sent }), explain);
    assert.equal(calls[0].level, got, String(sent));
  }
});

test("avoiding is trimmed, deduped case-insensitively, capped, non-strings dropped", () => {
  const many = Array.from({ length: 30 }, (_, i) => `item${i}`);
  const r = parseBody({ ...valid, avoiding: [" Peanuts ", "peanuts", "", 7, "Low sugar", ...many] }) as ExplainRequest;
  assert.deepEqual(r.avoiding.slice(0, 2), ["Peanuts", "Low sugar"]);
  assert.equal(r.avoiding.length, MAX_AVOID);
});

test("routes: 404 unknown path, 405 wrong method, health check", async () => {
  const { explain } = fake();
  assert.equal((await handle(post(valid, "/v2/x"), explain)).status, 404);
  assert.equal((await handle(new Request("https://proxy.test/v1/explain"), explain)).status, 405);
  assert.equal((await handle(new Request("https://proxy.test/health"), explain)).status, 200);
});

test("upstream outcomes map to the statuses the app expects", async () => {
  const map: [ExplainResult, number][] = [
    [{ kind: "busy" }, 429],
    [{ kind: "timeout" }, 504],
    [{ kind: "declined" }, 502],
    [{ kind: "error" }, 502],
  ];
  for (const [result, status] of map) {
    assert.equal((await handle(post(valid), fake(result).explain)).status, status, result.kind);
  }
});

test("rate limiter blocks with 429 before calling Claude", async () => {
  const { explain, calls } = fake();
  const keys: string[] = [];
  const limiter = { limit: async ({ key }: { key: string }) => { keys.push(key); return { success: false }; } };
  const res = await handle(post(valid), explain, limiter);
  assert.equal(res.status, 429);
  assert.deepEqual(keys, ["1.2.3.4"]);
  assert.equal(calls.length, 0);
});

test("frontText is optional, trimmed, capped and passed through; wrong types are ignored", async () => {
  assert.equal((parseBody(valid) as ExplainRequest).frontText, undefined, "older apps don't send it");
  assert.equal((parseBody({ ...valid, frontText: "   " }) as ExplainRequest).frontText, undefined);
  assert.equal((parseBody({ ...valid, frontText: 42 }) as ExplainRequest).frontText, undefined);
  assert.equal(
    (parseBody({ ...valid, frontText: "  DORITOS  \n\n  Nacho   Cheese " }) as ExplainRequest).frontText,
    "DORITOS\nNacho Cheese",
  );
  const long = parseBody({ ...valid, frontText: "a ".repeat(MAX_FRONT_CHARS) }) as ExplainRequest;
  assert.ok(long.frontText!.length <= MAX_FRONT_CHARS);

  const { explain, calls } = fake();
  const res = await handle(post({ ...valid, frontText: "x".repeat(MAX_FRONT_CHARS * 2) }), explain);
  assert.equal(res.status, 200, "a long front text is cut, not rejected");
  assert.equal(calls[0].frontText!.length, MAX_FRONT_CHARS);
});

test("productName in the answer reaches the app unchanged", async () => {
  const json = '{"productName":"Doritos Nacho Cheese","headline":"Salty snack","summary":"A. B.","verdict":"okay","allergens":[],"ingredients":[]}';
  const res = await handle(post(valid), fake({ kind: "ok", json }).explain);
  assert.equal(JSON.parse(await res.text()).productName, "Doritos Nacho Cheese");
});

test("the handler never logs label or front text", async () => {
  const logged: string[] = [];
  const orig = { log: console.log, error: console.error };
  console.log = (...a: unknown[]) => void logged.push(a.map(String).join(" "));
  console.error = console.log;
  try {
    await handle(post({ ...valid, labelText: "Ingredients: SECRETLABEL", frontText: "SECRETFRONT" }), fake().explain);
  } finally {
    Object.assign(console, orig);
  }
  assert.ok(!logged.some((l) => /SECRET/.test(l)));
});
