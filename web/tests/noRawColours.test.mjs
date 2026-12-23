// Tokens only (UX-13): components never carry a raw colour. Colours come from --zella-* tokens through the shadcn
// bridge, so all three looks restyle them. Named Tailwind colours (white, black, gray-500 ...) are raw colours too.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const DIR = fileURLToPath(new URL("../src/components", import.meta.url));
const files = (d) => readdirSync(d).flatMap((n) => {
  const p = join(d, n);
  return statSync(p).isDirectory() ? files(p) : /\.(jsx?|css)$/.test(n) ? [p] : [];
});
const PALETTE = "(?:white|black|slate|gray|zinc|neutral|stone|red|orange|amber|yellow|lime|green|emerald|teal|cyan|sky|blue|indigo|violet|purple|fuchsia|pink|rose)";
const RULES = [
  ["hex colour", /#[0-9a-fA-F]{3,8}\b/],
  ["rgb()", /\brgba?\(/],
  ["hsl()", /\bhsla?\(/],
  ["arbitrary hex", /-\[#/],
  // a CSS colour name in an arbitrary value or an inline style: bg-[red], color: "red" (CodeAnt on PR #800)
  ["named CSS colour", /-\[(?:red|blue|green|black|white|gray|grey|orange|yellow|purple|pink|brown)\]|\b(?:color|background|backgroundColor|borderColor|fill|stroke):\s*["'](?:red|blue|green|black|white|gray|grey|orange|yellow|purple|pink|brown)["']/],
  ["named Tailwind colour", new RegExp(`\\b(?:bg|text|border|ring|fill|stroke|outline|shadow|from|to|via|divide|placeholder|caret|accent|decoration)-${PALETTE}(?:-\\d{2,3})?\\b`)],
];

test("no raw colours in components", () => {
  const bad = [];
  for (const f of files(DIR)) {
    readFileSync(f, "utf8").split("\n").forEach((line, i) => {
      // [stroke='#ccc'] (quoted, so the selector is valid CSS) matches the chart library's own default colour in order to replace it with a token: a selector,
      // not a colour this code paints
      const code = line.replace(/\[(?:stroke|fill)='#[0-9a-fA-F]{3,8}'\]/g, "");
      for (const [name, re] of RULES) if (re.test(code)) bad.push(`${f.slice(DIR.length)}:${i + 1} ${name}`);
    });
  }
  assert.deepEqual(bad, []);
});
