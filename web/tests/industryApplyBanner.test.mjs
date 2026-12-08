// The industry page's "How changes apply" note is the shared info banner (ARC-7, UX-15): it uses the shared
// .banner-info class, and the shared rule in styles/components.css names no page's own class (designer, PR #674).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(f, import.meta.url), "utf8");
const page = src("../src/IndustryConfiguration.jsx");
const shared = src("../src/styles/components.css");
const local = src("../src/IndustryConfiguration.css");
const polish = src("../src/styles/admin-polish.css");

test("the How changes apply note uses the shared banner-info class", () => {
  assert.match(page, /<div className="banner-info ic-apply" role="note">/);
});

test("the shared banner rule lists only shared banner classes, and the page doesn't draw its own box", () => {
  const start = shared.indexOf(".owner-info-banner,");
  assert.ok(start >= 0, "the shared banner rule (.owner-info-banner, ...) is missing from components.css");
  const rule = shared.slice(start, shared.indexOf("{", start));
  assert.doesNotMatch(rule, /\.ic-apply/);
  assert.doesNotMatch(local, /^\.ic-apply\s*\{/m);
});

// CodeAnt P2 (#674): the shared `.banner-info p { margin: 2px 0 0 }` has the same weight as `.ic-apply p` and
// components.css loads after the page's styles, so the shared margin won. The page's reset must outweigh it.
test("the note's paragraph keeps no top margin: the reset outweighs the shared .banner-info p rule", () => {
  assert.match(local, /^\.banner-info\.ic-apply p\s*\{\s*margin:\s*0;\s*\}/m);
  assert.doesNotMatch(local, /^\.ic-apply p\s*\{/m);
});

// Review P3s (#674): no dead or duplicate rules once the note is a .banner-info.
test("no page rule repeats what the shared banner already gives the note", () => {
  // .banner-info strong already sets the info colour and weight 600
  assert.doesNotMatch(local, /^\.ic-apply strong\s*\{/m);
  // .banner-info details (margin-top 4px) outweighs .ic-apply-more, so its own margin-top never applied
  assert.doesNotMatch(local, /^\.ic-apply-more\s*\{\s*margin-top/m);
  assert.match(local, /^\.ic-apply-more\[open\] p\s*\{/m);
});

test("the admin polish lists the note only as .banner-info, not again as .ic-apply", () => {
  for (const line of polish.split("\n").filter((l) => l.includes(".banner-info"))) {
    assert.doesNotMatch(line, /\.ic-apply\b(?!-)/, line);
  }
});
