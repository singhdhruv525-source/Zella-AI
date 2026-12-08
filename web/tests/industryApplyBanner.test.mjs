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

// CSS rules as { selectors, body }: comments removed, every innermost "selector { declarations }" block (inside @media
// too), the selector list split on top-level commas only (commas inside :is() stay with their selector).
const rules = (css) => [...css.replace(/\/\*[\s\S]*?\*\//g, "").matchAll(/([^{}]+)\{([^{}]*)\}/g)].map(([, sel, body]) => {
  const selectors = []; let depth = 0, cur = "";
  for (const ch of sel.trim()) {
    if (ch === "," && depth === 0) { selectors.push(cur.trim()); cur = ""; continue; }
    if (ch === "(") depth++; else if (ch === ")") depth--;
    cur += ch;
  }
  selectors.push(cur.trim());
  return { selectors, body };
});
const declares = (body, prop) => new RegExp(`(^|;)\\s*${prop}\\s*:`).test(body);
// sets a top margin: margin-top, the margin shorthand (its first value is the top one, whatever the count of values),
// or, in horizontal text, margin-block (its first value is the start, the top) and margin-block-start
const TOP_MARGIN_PROPS = ["margin-top", "margin", "margin-block", "margin-block-start"];
const setsTopMargin = (body) => TOP_MARGIN_PROPS.some((p) => declares(body, p));
const topMarginRules = (css) => rules(css).filter((r) => r.selectors.includes(".ic-apply-more") && setsTopMargin(r.body));

// Review P3s (#674): no dead or duplicate rules once the note is a .banner-info.
test("no page rule repeats what the shared banner already gives the note", () => {
  const page = rules(local);
  assert.ok(page.length > 5, "IndustryConfiguration.css parsed into rules");
  // .banner-info strong already sets the info colour and weight 600
  assert.deepEqual(page.filter((r) => r.selectors.includes(".ic-apply strong")), []);
  // .banner-info details (margin-top 4px) outweighs .ic-apply-more, so its own top margin (margin-top or the margin shorthand), anywhere in its block, never applied
  assert.deepEqual(topMarginRules(local), []);
  assert.ok(page.some((r) => r.selectors.includes(".ic-apply-more[open] p")), ".ic-apply-more[open] p stays");
});

test("the admin polish styles the note only as .banner-info, never again as .ic-apply", () => {
  const all = rules(polish);
  assert.ok(all.some((r) => r.selectors.some((x) => x.includes(".banner-info"))), "admin-polish.css parsed into rules");
  // every selector, with each :is() list opened up; only the icon rule (.ic-apply .ic-apply-icon) may name the class
  const items = all.flatMap((r) => r.selectors).flatMap((x) => {
    const m = x.match(/:is\(([^()]*)\)/);
    return m ? m[1].split(",").map((i) => x.replace(m[0], i.trim())) : [x];
  });
  const named = items.filter((x) => /\.ic-apply(?![-\w])/.test(x) && !/\.ic-apply\s+\.ic-apply-icon$/.test(x));
  assert.deepEqual(named, []);
});

// Mutation cases (review P3 on #674): each way of setting the top margin, added to .ic-apply-more in a copy of the
// page's styles, is caught; margins that set no top margin (bottom, block end) are not.
for (const decl of ["margin-top: 6px", "margin: 6px 0 0", "margin-block: 6px 0", "margin-block-start: 6px"]) {
  test(`a top margin on .ic-apply-more set with "${decl}" is caught`, () => {
    assert.equal(topMarginRules(`${local}\n.ic-apply-more { color: inherit; ${decl}; }\n`).length, 1);
  });
}
for (const decl of ["margin-bottom: 6px", "margin-block-end: 6px"]) {
  test(`"${decl}" on .ic-apply-more sets no top margin and is not flagged`, () => {
    assert.equal(topMarginRules(`${local}\n.ic-apply-more { ${decl}; }\n`).length, 0);
  });
}
