#!/usr/bin/env node
// Zella Voice: the order in which the pending migrations reach production, assembled from docs/admin/deploy-order.d/
// (one file per pending SQL file, so pull requests never edit the same lines). Prints one line per file, without
// ".sql", in apply order, in the line format tests/release_rehearsal/run.sh reads: "<name>", "<name>  skip: <reason>"
// or "<name>  keeps: ...". Order: by file name, then every "after:" honoured (a stable topological sort: a file moves
// only as far as an "after:" needs). Fails (exit 1, a plain message) on a cycle, an "after:" naming a file that is
// neither in the folder nor applied (sql/MANIFEST), a name listed twice, a bad file name or an unknown line.
// Usage: node scripts/deploy_order.mjs [--dir <folder>] [--manifest <sql/MANIFEST>]
import { readdirSync, readFileSync, existsSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const FILE_RE = /^(\d{12})-([A-Za-z0-9_]+)\.txt$/;

export function parseEntry(fileName, text) {
  const m = FILE_RE.exec(fileName);
  if (!m) throw new Error(`${fileName}: the name must be <YYYYMMDDHHMM>-<sql file name>.txt`);
  // the time decides the order, so it must be a real one (CodeAnt on #753): month 13 or 24:00 would sort silently
  const [y, mo, d, h, mi] = [m[1].slice(0, 4), m[1].slice(4, 6), m[1].slice(6, 8), m[1].slice(8, 10), m[1].slice(10, 12)].map(Number);
  const t = new Date(Date.UTC(y, mo - 1, d, h, mi));
  if (t.getUTCFullYear() !== y || t.getUTCMonth() !== mo - 1 || t.getUTCDate() !== d || t.getUTCHours() !== h || t.getUTCMinutes() !== mi) {
    throw new Error(`${fileName}: ${m[1]} is not a real date and time (YYYYMMDDHHMM)`);
  }
  const name = m[2];
  const entry = { file: fileName, name, after: [], declare: "" };
  let sql = null;
  text.split("\n").forEach((raw, i) => {
    const line = raw.trim();
    if (!line || line.startsWith("#")) return;
    const d = /^(sql|after|skip|keeps):\s*(.*)$/.exec(line);
    if (!d) throw new Error(`${fileName}:${i + 1}: unknown line (sql:, after:, skip: or keeps:): ${line}`);
    const [, key, value] = d;
    if (key === "sql") {
      if (sql !== null) throw new Error(`${fileName}:${i + 1}: more than one sql: line`);
      sql = value;
    } else if (key === "after") {
      if (!/^[A-Za-z0-9_]+$/.test(value)) throw new Error(`${fileName}:${i + 1}: after: takes one sql file name without .sql`);
      entry.after.push(value);
    } else {
      if (entry.declare) throw new Error(`${fileName}:${i + 1}: only one skip: or keeps: line`);
      entry.declare = `${key}: ${value}`;
    }
  });
  if (sql !== `sql/${name}.sql`) throw new Error(`${fileName}: needs the line "sql: sql/${name}.sql"`);
  return entry;
}

export function order(entries, applied = new Set()) {
  const sorted = [...entries].sort((a, b) => (a.file < b.file ? -1 : a.file > b.file ? 1 : 0));
  const byName = new Map();
  for (const e of sorted) {
    if (byName.has(e.name)) throw new Error(`${e.name} is listed twice: ${byName.get(e.name).file} and ${e.file}`);
    byName.set(e.name, e);
  }
  for (const e of sorted) for (const a of e.after) {
    if (a === e.name) throw new Error(`${e.file}: after: names itself`);
    if (!byName.has(a) && !applied.has(a)) throw new Error(`${e.file}: after: ${a} is neither pending (this folder) nor applied (sql/MANIFEST)`);
  }
  // Kahn's algorithm, always taking the first ready file in name order: with no "after:" the name order stands
  const done = new Set(); const out = [];
  while (out.length < sorted.length) {
    const next = sorted.find((e) => !done.has(e.name) && e.after.every((a) => done.has(a) || !byName.has(a)));
    if (!next) {
      const left = sorted.filter((e) => !done.has(e.name)).map((e) => e.name);
      throw new Error(`a cycle of after: lines among: ${left.join(", ")}`);
    }
    done.add(next.name); out.push(next);
  }
  return out;
}

export function assemble(dir, manifest) {
  const entries = readdirSync(dir).filter((f) => f.endsWith(".txt")).map((f) => parseEntry(f, readFileSync(join(dir, f), "utf8")));
  const applied = new Set(existsSync(manifest)
    ? readFileSync(manifest, "utf8").split("\n").map((l) => l.replace(/#.*/, "").trim().split(/\s+/)[0]).filter(Boolean) : []);
  return order(entries, applied).map((e) => (e.declare ? `${e.name}  ${e.declare}` : e.name));
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const arg = (k, d) => { const i = process.argv.indexOf(k); return i > 0 ? process.argv[i + 1] : d; };
  try {
    process.stdout.write(assemble(arg("--dir", join(ROOT, "docs/admin/deploy-order.d")), arg("--manifest", join(ROOT, "sql/MANIFEST"))).join("\n") + "\n");
  } catch (e) { process.stderr.write(`deploy order: ${e.message}\n`); process.exit(1); }
}
