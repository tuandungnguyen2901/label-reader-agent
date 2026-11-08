// Admin: remove one ingredient's shared cards (all levels, served + candidates) from the remote D1 cache.
//   npm run cache:purge -- "red 40"            (add --local to target the local dev database)
import { spawnSync } from "node:child_process";
import { LEVELS } from "../src/handler.ts";
import { purgeSql } from "../src/store.ts";

const args = process.argv.slice(2);
const local = args.includes("--local");
const name = args.filter((a) => a !== "--local").join(" ").trim();
if (!name) {
  console.error('Usage: npm run cache:purge -- "<ingredient name>" [--local]');
  process.exit(2);
}
const sql = purgeSql(name, LEVELS);
const res = spawnSync(
  "npx",
  ["wrangler", "d1", "execute", "label-reader-cache", local ? "--local" : "--remote", "--command", sql],
  { stdio: "inherit" },
);
process.exit(res.status ?? 1);
