// Every Zella Voice design token the app uses exists (docs/DESIGN_SYSTEM.md: tokens live only in src/styles/tokens.css).
// A name that isn't defined resolves to nothing, so a colour or fill silently disappears (CodeAnt on #869: --zella-coral).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const SRC = new URL("../src/", import.meta.url).pathname;
function files(dir, out = []) {
  for (const f of readdirSync(dir)) {
    const p = join(dir, f);
    if (statSync(p).isDirectory()) files(p, out);
    else if (/\.(js|jsx|css)$/.test(f)) out.push(p);
  }
  return out;
}

test("every --zella-* token used in the app is defined in a stylesheet", () => {
  const all = files(SRC);
  const defined = new Set();
  for (const f of all.filter((p) => p.endsWith(".css"))) for (const m of readFileSync(f, "utf8").matchAll(/(--zella-[a-z0-9-]+)\s*:/g)) defined.add(m[1]);
  const missing = [];
  for (const f of all) for (const m of readFileSync(f, "utf8").matchAll(/var\(\s*(--zella-[a-z0-9-]+)/g)) {
    if (!defined.has(m[1])) missing.push(`${f.slice(SRC.length)}: ${m[1]}`);
  }
  assert.deepEqual([...new Set(missing)], []);
});
