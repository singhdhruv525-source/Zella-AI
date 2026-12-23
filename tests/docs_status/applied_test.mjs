#!/usr/bin/env node
// NN-11, ARC-11: a current document never says that a migration is not applied when sql/MANIFEST, the record of what
// production has, lists it. When a file is applied, its sentences change in the same pull request.
//
// Read: the rulebook and CLAUDE.md, docs/*.md, docs/admin/*.md and the pending rows of docs/schema-status.d. Left out as
// history: documents with a date in their name, docs/archive, docs/handoff and docs/memory.d. A sentence about the past
// says so: "was not applied then", "unapplied at the time".
// Run by `npm run lint` in web. Usage: node tests/docs_status/applied_test.mjs
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { appliedDates, claims, wrong } from "./scan.mjs";

const ROOT = fileURLToPath(new URL("../..", import.meta.url));
// Only the owner changes the rulebook. These two lines are proposed to the owner (audit R2-1, 23 Dec 2026). Each is
// removed here once its line is corrected: an exception that nothing needs any more is a problem too.
export const WAITING = [
  { file: "ZELLA_VOICE_RULES.md", migration: "zella_silence_timeout", why: "AI-24: the corrected line waits for the owner" },
  { file: "ZELLA_VOICE_RULES.md", migration: "zella_no_card_details", why: "AI-25: the corrected line waits for the owner" },
];

export function currentDocs(root = ROOT) {
  const md = (dir) => readdirSync(join(root, dir)).filter((f) => f.endsWith(".md") && !/20\d\d-\d\d-\d\d/.test(f)).map((f) => (dir === "." ? f : `${dir}/${f}`));
  return [...md("."), ...md("docs"), ...md("docs/admin"), ...md("docs/schema-status.d")].sort();
}

// texts: [file, text][]; the problems, in words
export function check(texts, manifest, migrations, waiting = WAITING) {
  const applied = appliedDates(manifest), problems = [], used = new Set();
  for (const [file, text] of texts) for (const c of wrong(text, applied, migrations)) {
    const open = c.applied.filter((n) => {
      const w = waiting.findIndex((x) => x.file === file && x.migration === n);
      if (w >= 0) used.add(w);
      return w < 0;
    });
    if (open.length) problems.push(`${file}:${c.line}: says "${c.words}" about ${open.map((n) => `${n} (applied ${applied.get(n)})`).join(", ")}`);
  }
  waiting.forEach((w, i) => { if (!used.has(i)) problems.push(`${w.file}: the exception for ${w.migration} is no longer needed; remove it from WAITING in tests/docs_status/applied_test.mjs`); });
  return problems;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const read = (f) => readFileSync(join(ROOT, f), "utf8");
  const texts = currentDocs().map((f) => [f, read(f)]);
  const migrations = readdirSync(join(ROOT, "sql")).filter((f) => f.endsWith(".sql")).map((f) => f.slice(0, -4));
  const problems = check(texts, read("sql/MANIFEST"), migrations);
  if (problems.length) {
    console.error(`Documents that say an applied migration is not applied: ${problems.length} problem(s)\n  ${problems.join("\n  ")}\nsql/MANIFEST is the record of what production has. Write "applied <date>" (applied is not the same as switched on).`);
    process.exit(1);
  }
  const all = texts.reduce((n, [, t]) => n + claims(t, migrations).filter((c) => c.names.length).length, 0);
  console.log(`Applied status: ${texts.length} documents agree with sql/MANIFEST (${all} claims about pending files, ${WAITING.length} waiting for the owner).`);
}
