// Bundles the public help library (docs/help/*.md, ARCHITECTURE §10.22.7, D-343, D-346)
// into the support-assistant edge function (library.ts), used only when the database has no published article. The first
// published version in the database came from the same files (sql/seed/zella_help_articles_seed.sql, applied 21 Dec 2026 and
// frozen since); the admin dashboard edits the articles from there. "{receptionist}" is the receptionist's starting name.
// Each file starts with one comment line: <!-- slug: ...; topic: ...; audience: everyone|signup|business; source: ... -->
// The source note is for the team; it is never part of the words the assistant reads.
//   node web/scripts/build-help-library.mjs          writes it
//   node web/scripts/build-help-library.mjs --check  exits 1 when it is out of date
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { RECEPTIONIST } from "../src/receptionistName.js";

const here = dirname(fileURLToPath(import.meta.url));
export const HELP_DIR = join(here, "../../docs/help");
export const OUT = join(here, "../supabase/functions/support-assistant/library.ts");
export const SEED = join(here, "../../sql/seed/zella_help_articles_seed.sql");

export function helpFiles() {
  return readdirSync(HELP_DIR).filter((f) => f.endsWith(".md") && f !== "README.md").sort();
}

// { slug, topic, audience, source, title, body } from one file
export function parseArticle(text, file = "") {
  const m = text.match(/^<!--\s*(.*?)\s*-->\s*\n/);
  if (!m) throw new Error(`${file}: the first line must be the <!-- slug: ...; topic: ...; audience: ...; source: ... --> comment`);
  const meta = Object.fromEntries(m[1].split(";").map((p) => p.split(":")).map(([k, ...v]) => [k.trim(), v.join(":").trim()]));
  const rest = text.slice(m[0].length).trim();
  const t = rest.match(/^# (.+)\n/);
  if (!t) throw new Error(`${file}: the article starts with a "# Title" line`);
  const a = { slug: meta.slug, topic: meta.topic, audience: meta.audience, source: meta.source ?? "", title: t[1].trim(), body: rest.slice(t[0].length).trim() };
  if (!/^[a-z0-9][a-z0-9-]{1,60}$/.test(a.slug ?? "") || !/^[a-z][a-z_]{1,30}$/.test(a.topic ?? "") || !["everyone", "signup", "business"].includes(a.audience)) {
    throw new Error(`${file}: slug, topic or audience is not valid`);
  }
  return a;
}
export const articles = () => helpFiles().map((f) => parseArticle(readFileSync(join(HELP_DIR, f), "utf8").replaceAll("{receptionist}", RECEPTIONIST), f));

export function buildLibrary() {
  const list = articles().map(({ slug, topic, audience, title, body }) => ({ slug, topic, audience, title, body }));
  return "// Generated from docs/help by web/scripts/build-help-library.mjs. Do not edit: change docs/help and run it again.\n"
    + "// Used only when the database has no published article (the admin dashboard's library is the source of truth).\n"
    + `export const HELP_ARTICLES: { slug: string; topic: string; audience: string; title: string; body: string }[] = ${JSON.stringify(list, null, 1)};\n`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const outs = [[OUT, buildLibrary()]];
  if (process.argv.includes("--check")) {
    for (const [file, next] of outs) {
      let now = "";
      try { now = readFileSync(file, "utf8"); } catch { now = ""; }
      if (now !== next) { console.error(`${file} is out of date: run node web/scripts/build-help-library.mjs`); process.exitCode = 1; }
    }
    if (!process.exitCode) console.log("help library up to date");
  } else {
    for (const [file, next] of outs) writeFileSync(file, next);
    console.log(`wrote the library (${helpFiles().length} articles)`);
  }
}
