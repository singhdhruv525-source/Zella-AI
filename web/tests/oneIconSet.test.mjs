// One icon set (UX-15): Material Symbols through src/Icon.jsx. shadcn generates lucide-react icons; they are swapped
// out and the package is never installed. Generated animations run only when the person allows motion (UX-19).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const SRC = fileURLToPath(new URL("../src", import.meta.url));
const UI = join(SRC, "components/ui");
function files(dir) {
  return readdirSync(dir).flatMap((n) => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? files(p) : /\.(jsx?|mjs)$/.test(n) ? [p] : [];
  });
}

test("no lucide anywhere", () => {
  const offenders = files(SRC).filter((f) => /from\s+["']lucide-react["']|require\(["']lucide-react["']\)/.test(readFileSync(f, "utf8")));
  assert.deepEqual(offenders, []);
  const pkg = JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8"));
  assert.equal({ ...pkg.dependencies, ...pkg.devDependencies }["lucide-react"], undefined);
});

test("the shadcn components exist", () => {
  const want = ["button", "input", "label", "textarea", "select", "checkbox", "switch", "dialog", "sheet",
    "dropdown-menu", "tabs", "tooltip", "table", "badge", "skeleton", "separator", "sonner", "sidebar"];
  for (const w of want) assert.ok(statSync(join(UI, `${w}.jsx`)).isFile(), `${w}.jsx`);
});

test("generated animations sit behind motion-safe", () => {
  // Matches tw:<variants>:<animation utility>, including bracket variants such as data-[state=open]: and
  // arbitrary values such as transition-[color,box-shadow].
  const anim = /(?<![\w:-])tw:(?:[\w-]+(?:\[[^\]\s]*\])?:)*(?:animate-(?:\[[^\]\s]*\]|[\w-]+)|fade-(?:in|out)[\w-]*|zoom-(?:in|out)[\w-]*|slide-(?:in|out)[\w-]*|transition(?:-[\w-]+|-\[[^\]\s]*\])?)(?![\w-])/g;
  const bad = [];
  for (const f of files(UI)) {
    for (const m of readFileSync(f, "utf8").matchAll(anim)) {
      if (!m[0].startsWith("tw:motion-safe:")) bad.push(`${f.slice(SRC.length)}: ${m[0]}`);
    }
  }
  assert.deepEqual(bad, []);
});
