// Every Tailwind class in components carries the tw: prefix (web/src/styles/kit.css). The shadcn CLI adds it to class
// strings but misses class names used as object keys in cn({ "h-2 w-2": on }), which then style nothing. This finds
// such keys. ZV_SCAN_DIR scans another folder (used to prove the check on unconverted kit files).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const DIR = process.env.ZV_SCAN_DIR ?? fileURLToPath(new URL("../src/components", import.meta.url));
const files = (d) => readdirSync(d).flatMap((n) => {
  const p = join(d, n);
  return statSync(p).isDirectory() ? files(p) : /\.jsx?$/.test(n) ? [p] : [];
});
const UTIL = /^(?:-?(?:[mp][xytrbles]?|w|h|size|min-[wh]|max-[wh]|gap|space-[xy]|inset|top|left|right|bottom)-|(?:bg|text|border|rounded|shadow|ring|outline|font|leading|tracking|opacity|z|flex|grid|items|justify|self|overflow|truncate|hidden|block|inline|absolute|relative|fixed|sticky|cursor|pointer-events|select|whitespace|animate|transition|duration|ease)(?:-|$))/;

test("class names used as object keys carry the tw prefix", () => {
  const bad = [];
  for (const f of files(DIR)) {
    readFileSync(f, "utf8").split("\n").forEach((line, i) => {
      // double or single quoted keys; every utility word needs the prefix, not just one of them (CodeAnt on PR #800)
      for (const m of line.matchAll(/(["'])([^"']+)\1:\s*(?=[^,}]*\S)/g)) {
        const plain = m[2].trim().split(/\s+/).filter((t) => UTIL.test(t) && !t.includes("tw:"));
        if (plain.length) bad.push(`${f.slice(DIR.length)}:${i + 1} "${m[2]}"`);
      }
    });
  }
  assert.deepEqual(bad, []);
});

// The same for class strings: a className="..." or cn("...") / cva("...") string whose utility words lack the prefix
// styles nothing.
test("class strings carry the tw prefix", () => {
  const bad = [];
  for (const f of files(DIR)) {
    readFileSync(f, "utf8").split("\n").forEach((line, i) => {
      for (const m of line.matchAll(/(?:className=|cn\(|cva\(|\b(?:default|outline|secondary|ghost|link|destructive|sm|lg|icon|xs):\s*)["`]([^"`$]+)["`]/g)) {
        const plain = m[1].trim().split(/\s+/).filter((t) => UTIL.test(t) && !t.includes("tw:") && !t.startsWith("zv") && !t.startsWith("ba-"));
        if (plain.length) bad.push(`${f.slice(DIR.length)}:${i + 1} ${plain.join(" ")}`);
      }
    });
  }
  assert.deepEqual(bad, []);
});
