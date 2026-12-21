// Bundles the public help library (docs/help/*.md, ARCHITECTURE §10.22.7, D-343, D-346):
//   - into the support-assistant edge function (library.ts), used only when the database has no published article;
//   - into the seed of the database's help_articles (sql/seed/zella_help_articles_seed.sql), the first published
//     version the admin dashboard then edits.
// Each file starts with one comment line: <!-- slug: ...; topic: ...; audience: everyone|signup|business; source: ... -->
// The source note is for the team; it is never part of the words the assistant reads.
//   node web/scripts/build-help-library.mjs          writes both
//   node web/scripts/build-help-library.mjs --check  exits 1 when either is out of date
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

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
export const articles = () => helpFiles().map((f) => parseArticle(readFileSync(join(HELP_DIR, f), "utf8"), f));

export function buildLibrary() {
  const list = articles().map(({ slug, topic, audience, title, body }) => ({ slug, topic, audience, title, body }));
  return "// Generated from docs/help by web/scripts/build-help-library.mjs. Do not edit: change docs/help and run it again.\n"
    + "// Used only when the database has no published article (the admin dashboard's library is the source of truth).\n"
    + `export const HELP_ARTICLES: { slug: string; topic: string; audience: string; title: string; body: string }[] = ${JSON.stringify(list, null, 1)};\n`;
}

// a dollar quoted SQL string whose tag never appears inside it
function dollar(s) {
  let tag = "h";
  while (s.includes(`$${tag}$`)) tag += "h";
  return `$${tag}$${s}$${tag}$`;
}
export function buildSeed() {
  const rows = articles().map((a) => `select public.zella_help_seed_article(${dollar(a.slug)}, ${dollar(a.topic)}, ${dollar(a.audience)}, ${dollar(a.title)}, ${dollar(a.body)}, ${dollar(a.source)});`);
  return [
    "-- Zella Voice: the first published version of the help library (D-343, D-346), generated from docs/help by",
    "-- web/scripts/build-help-library.mjs. Run after sql/zella_support_chat.sql, with the owner's approval of the words.",
    "-- An article that already exists is left as it is (the admin dashboard's edits are never overwritten). Safe to run twice.",
    "begin;",
    ...rows,
    "commit;",
    "",
  ].join("\n");
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const outs = [[OUT, buildLibrary()], [SEED, buildSeed()]];
  if (process.argv.includes("--check")) {
    for (const [file, next] of outs) {
      let now = "";
      try { now = readFileSync(file, "utf8"); } catch { now = ""; }
      if (now !== next) { console.error(`${file} is out of date: run node web/scripts/build-help-library.mjs`); process.exitCode = 1; }
    }
    if (!process.exitCode) console.log("help library up to date");
  } else {
    mkdirSync(dirname(SEED), { recursive: true });
    for (const [file, next] of outs) writeFileSync(file, next);
    console.log(`wrote the library and the seed (${helpFiles().length} articles)`);
  }
}
