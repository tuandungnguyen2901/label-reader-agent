// Loads data/fda-limits.json into the D1 database (tables from migrations/0003_fda_limits.sql).
//   npm run fda:seed -- --local     local dev database (.wrangler/)
//   npm run fda:seed -- --remote    the deployed database (apply migrations there first)
// Idempotent: rows are upserted by id and rows from older snapshots are deleted. Only fda_limits and fda_aliases
// are touched.
import { spawnSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { FdaSnapshot } from "../src/fda.ts";
import { seedSql } from "./fda-parse.ts";

const args = process.argv.slice(2);
const local = args.includes("--local");
const remote = args.includes("--remote");
if (local === remote) {
  console.error("Usage: npm run fda:seed -- --local | --remote");
  process.exit(2);
}
const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const snap = JSON.parse(readFileSync(join(root, "data", "fda-limits.json"), "utf8")) as FdaSnapshot;
const file = join(root, "data", "fda-seed.sql");
writeFileSync(file, seedSql(snap.limits, snap.aliases, snap.snapshot));
console.log(`snapshot ${snap.snapshot}: ${snap.limits.length} rows, ${snap.aliases.length} aliases -> ${local ? "local" : "remote"} D1`);
const res = spawnSync(
  "npx",
  ["wrangler", "d1", "execute", "label-reader-cache", local ? "--local" : "--remote", "--file", file, "--yes"],
  { stdio: "inherit", cwd: root },
);
process.exit(res.status ?? 1);
