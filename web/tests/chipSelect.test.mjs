import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("ChipSelect keeps the real select for keyboard and screen readers, drawn as a chip", () => {
  const src = read("ui/ChipSelect.jsx");
  assert.match(src, /export function ChipSelect\(\{ label, value, options, onChange, disabled, lead, tone = "", missing = "No longer available" \}\)/);
  assert.match(src, /<select aria-label=\{label\}/);
  assert.match(src, /className="zv-chip-face" aria-hidden="true"/);
  assert.match(src, /<Icon name="expand_more" size="sm" \/>/);
});

test("the chip uses tokens only, shows focus, and is a full touch target on phones", () => {
  const css = read("ui/chipSelect.css");
  assert.doesNotMatch(css, /#[0-9a-fA-F]{3,6}\b/);
  assert.doesNotMatch(css, /border-radius: \d/, "the pill uses the radius token, not a raw value");
  assert.match(css, /border-radius: var\(--zella-radius-full\)/);
  assert.match(css, /\.zv-chip-select select \{[^}]*opacity: 0/);
  assert.match(css, /\.zv-chip-select:has\(select:focus-visible\) \.zv-chip-face \{[^}]*outline/);
  assert.match(css, /@media \(max-width: 860px\) \{[^}]*\.zv-chip-face \{ min-height: var\(--zella-tap-min\); \}/);
  for (const t of ["danger", "warning", "success", "info"]) assert.match(css, new RegExp(`\\.zv-chip-select\\.tone-${t} \\.zv-chip-lead \\{ color: var\\(--zella-${t}\\); \\}`));
});

test("the Inbox uses chips for assigned to, priority and status", () => {
  const src = read("BusinessInbox.jsx");
  assert.match(src, /<ChipSelect label="Assigned to"/);
  assert.match(src, /<ChipSelect label="Priority"/);
  assert.match(src, /<ChipSelect label="Status"/);
  assert.doesNotMatch(src, /<label className="ba-select"><span>Priority<\/span>/);
});
