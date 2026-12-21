// Bundles the public help library (docs/help/*.md, ARCHITECTURE §10.22, D-341) into the support-assistant edge function,
// the only knowledge the Zella Voice assistant answers from. Run after changing a help file:
//   node web/scripts/build-help-library.mjs          writes supabase/functions/support-assistant/library.ts
//   node web/scripts/build-help-library.mjs --check  exits 1 when the bundle is out of date
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
export const HELP_DIR = join(here, "../../docs/help");
export const OUT = join(here, "../supabase/functions/support-assistant/library.ts");

export function helpFiles() {
  return readdirSync(HELP_DIR).filter((f) => f.endsWith(".md") && f !== "README.md").sort();
}

export function buildLibrary() {
  const parts = helpFiles().map((f) => readFileSync(join(HELP_DIR, f), "utf8").trim());
  const text = parts.join("\n\n");
  return "// Generated from docs/help by web/scripts/build-help-library.mjs. Do not edit: change docs/help and run it again.\n"
    + `export const HELP_LIBRARY = ${JSON.stringify(text)};\n`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const next = buildLibrary();
  if (process.argv.includes("--check")) {
    let now = "";
    try { now = readFileSync(OUT, "utf8"); } catch { now = ""; }
    if (now !== next) { console.error("support-assistant/library.ts is out of date: run node web/scripts/build-help-library.mjs"); process.exit(1); }
    console.log("help library up to date");
  } else {
    writeFileSync(OUT, next);
    console.log(`wrote ${OUT} (${helpFiles().length} files)`);
  }
}
