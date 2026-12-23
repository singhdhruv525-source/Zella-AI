// The Zella Voice look (moodboard approved 13 Dec 2026, D-283): the Zella Voice palette (paper, midnight, coral) on the
// owner's shadcn UI Kit shapes (Geist, 10px corners, flat cards). Every text colour, control line and focus ring meets
// the rulebook's contrast minimums (UX-16 to UX-19).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";

const css = readFileSync(new URL("../src/styles/zella-theme.css", import.meta.url), "utf8");
// the token block: one palette for every page, defined once on :root in tokens.css (owner, 13 Dec 2026: sign-in and
// customer pages use the Zella Voice palette too), so the admin, the CRM and the public pages all read these values
const tokensCss = readFileSync(new URL("../src/styles/tokens.css", import.meta.url), "utf8");
const block = tokensCss.slice(tokensCss.indexOf(":root {"), tokensCss.indexOf("\n}", tokensCss.indexOf(":root {")));
const token = (n) => (block.match(new RegExp(`${n}:\\s*([^;]+);`)) ?? [])[1]?.trim();

const KIT = {
  "--zella-bg": "#FAFAF7", "--zella-sidebar": "#FFFFFF", "--zella-card": "#FFFFFF", "--zella-subtle": "#F1F2F4",
  "--zella-primary": "#0B0F1A", "--zella-on-primary": "#FFFFFF", "--zella-text": "#0B0F1A", "--zella-border": "#D9DCE1",
  "--zella-live": "#FF4F2E", "--zella-nav-active": "#FFE9E3", "--zella-danger": "#B8263F",
  "--zella-radius-control": "10px", "--zella-radius-sm": "10px", "--zella-radius-md": "10px",
  "--zella-radius-lg": "14px", "--zella-radius-card": "14px",
};

test("the Zella Voice look takes the palette and the kit's shapes", () => {
  for (const [k, v] of Object.entries(KIT)) assert.equal(token(k)?.toUpperCase(), v.toUpperCase(), k);
  // the side mark is the live coral itself, one token (ARC-7), so the two never drift apart (CodeAnt on #815)
  assert.equal(token("--zella-nav-marker"), "var(--zella-live)");
  assert.match(token("--zella-font") ?? "", /^"Geist"/);
  assert.match(token("--zella-display") ?? "", /^"Geist"/);
  assert.match(readFileSync(new URL("../index.html", import.meta.url), "utf8"), /family=Geist:wght@/);
});

const hex = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255).map((c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4));
const lum = (h) => { const [r, g, b] = hex(h); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
const ratio = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };

test("the kit's colours pass the rulebook's contrast minimums", () => {
  const t = (n) => token(n);
  for (const bg of ["--zella-card", "--zella-bg", "--zella-subtle"]) {
    assert.ok(ratio(t("--zella-text"), t(bg)) >= 4.5, `text on ${bg}`);
    for (const tx of ["--zella-text-2", "--zella-text-secondary", "--zella-text-faint"]) assert.ok(ratio(t(tx), t(bg)) >= 4.5, `${tx} on ${bg}`);
    assert.ok(ratio(t("--zella-border-strong"), t(bg)) >= 3, `control lines on ${bg} (WCAG 1.4.11)`);
    assert.ok(ratio(t("--zella-primary"), t(bg)) >= 3, `focus ring on ${bg} (WCAG 2.4.13)`);
    assert.ok(ratio(t("--zella-danger"), t(bg)) >= 4.5, `danger text on ${bg}`);
  }
  assert.ok(ratio(t("--zella-on-primary"), t("--zella-primary")) >= 4.5, "button text");
});

// CodeAnt on pull request 801: the phone menu had its own coral marker for this look.
test("the phone menu's marker follows the look's marker token", () => {
  const phone = readFileSync(new URL("../src/styles/phone-nav.css", import.meta.url), "utf8");
  assert.doesNotMatch(phone, /--pn-mark:\s*#/i, "no fixed colour");
  assert.match(phone, /html\.pn-phone:root \{ --pn-mark: var\(--zella-nav-marker\); \}/);
});

// CodeAnt on pull request 801: old buttons draw keyboard focus with --zella-primary-ring (motion.css), and the old
// search fields use the hairline. Both must reach 3:1 against white (WCAG 2.4.13, 1.4.11).
test("focus ring and search field edges are visible in the kit look", () => {
  const m = (token("--zella-primary-ring") ?? "").match(/rgba\((\d+),\s*(\d+),\s*(\d+),\s*([\d.]+)\)/);
  assert.ok(m, "primary ring is an rgba colour");
  const [r, g, b, a] = m.slice(1).map(Number);
  const blend = "#" + [r, g, b].map((c) => Math.round(c * a + 255 * (1 - a)).toString(16).padStart(2, "0")).join("");
  assert.ok(ratio(blend, "#FFFFFF") >= 3, `focus ring ${blend} on white`);
  assert.match(css, /:is\(\.owner-search, \.ba-search, \.zs-search\):not\(:focus-within\)\s*\{\s*border-color:\s*var\(--zella-border-strong\);/);
});

// CodeAnt nitpicks on pull request 801: menu hover is the quiet hover, not the selected fill; older buttons take the
// control corner too.
test("menu hover and older buttons follow the kit look", () => {
  const side = readFileSync(new URL("../src/components/ui/sidebar.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(side, /default:\s*"tw:hover:bg-sidebar-accent/);
  assert.match(css, /:is\(\.ba-btn, \.ba-btn\.sm, \.owner-button, \.owner-icon-button,/);
});

// Coral marks what is selected or live; at 3.2:1 on white it is never used for text (UX-19).
test("coral is a mark, never text", () => {
  assert.ok(ratio(token("--zella-live"), token("--zella-card")) >= 3, "coral as a mark (3:1)");
  assert.notEqual(token("--zella-text-secondary")?.toUpperCase(), "#FF4F2E");
  assert.notEqual(token("--zella-primary")?.toUpperCase(), "#FF4F2E");
});

test("D-285: a tab's count badge is midnight with white text, readable", () => {
  // the count badge is small text (12px), so it needs 4.5:1; coral (--zella-live) behind white gave about 3.3:1
  const tabs = readFileSync(new URL("../src/ui/topTabs.css", import.meta.url), "utf8");
  const rule = (tabs.match(/\.zt-badge\.is-count\s*\{([^}]*)\}/) ?? [])[1] ?? "";
  const bg = (rule.match(/background:\s*var\((--[\w-]+)\)/) ?? [])[1];
  const fg = (rule.match(/(?:^|;)\s*color:\s*var\((--[\w-]+)\)/) ?? [])[1];
  assert.equal(bg, "--zella-primary", "the midnight action token");
  assert.equal(fg, "--zella-on-primary", "the text on primary token");
  assert.ok(ratio(token(fg), token(bg)) >= 4.5, "the Zella Voice look");
  // the standard tokens (tokens.css, outside the signed-in apps) set the same two tokens
  const s = readFileSync(new URL("../src/styles/tokens.css", import.meta.url), "utf8");
  const v = (n) => (s.match(new RegExp(`${n}:\\s*(#[0-9A-Fa-f]{6})`)) ?? [])[1];
  assert.ok(ratio(v(fg), v(bg)) >= 4.5, "tokens.css");
});

test("CodeAnt on #801: every search field's edge is the control line, Settings' too", () => {
  // .zs-search (Settings, alert rules) kept the #D9DCE1 hairline, under the 3:1 a control's edge needs (WCAG 1.4.11)
  const rule = css.match(/:is\(([^)]*)\)(?::not\(:focus-within\))?\s*\{\s*border-color:\s*var\(--zella-border-strong\);\s*\}/);
  assert.ok(rule, "the search edge rule");
  for (const c of [".owner-search", ".ba-search", ".zs-search"]) assert.ok(rule[1].split(",").map((s) => s.trim()).includes(c), c);
});

test("CodeAnt on #801: the phone's round Quick actions button stays a circle in the kit look", () => {
  // the control corner rule names .ba-btn with a heavier selector than phone-nav.css's .pn-action .pn-round
  const rule = css.match(/:is\(([^)]*\.ba-btn[^)]*)\)([^{]*)\{\s*border-radius:\s*var\(--zella-radius-control\);/);
  assert.ok(rule, "the control corner rule");
  assert.match(rule[2], /:not\(\.pn-round\)/);
  assert.match(readFileSync(new URL("../src/styles/phone-nav.css", import.meta.url), "utf8"), /\.pn-action \.pn-round \{[^}]*border-radius: 999px/);
});

test("the Admin home row names five number cards (owner, 13 Dec 2026: Open support tickets stays)", () => {
  const doc = readFileSync(new URL("../../docs/DESIGN_SYSTEM.md", import.meta.url), "utf8");
  const row = doc.split("\n").find((l) => l.startsWith("| Admin home |")) ?? "";
  assert.match(row, /a row of 5 number cards/);
  assert.match(row, /Open support tickets/);
});

test("CodeAnt on #801: shadcn fields take the 10px control corner, not rounded-md's 8px", () => {
  // DESIGN_SYSTEM.md: 10px for buttons, fields and menus; rounded-md is var(--radius) - 2px, so 8px in this look
  const rule = css.match(/:is\(([^)]*\[data-slot=input\][^)]*)\)\s*\{\s*border-radius:\s*var\(--zella-radius-control\);/);
  assert.ok(rule, "a rule for the shadcn fields");
  for (const s of ["[data-slot=input]", "[data-slot=select-trigger]", "[data-slot=textarea]"]) assert.ok(rule[1].includes(s), s);
});

test("CodeAnt on #801: the moodboard's chart is an image to screen readers, so its label is read", () => {
  const html = readFileSync(new URL("../../docs/superpowers/specs/moodboard-kit-zella.html", import.meta.url), "utf8");
  assert.match(html, /<div class="chart" role="img" aria-label="Calls by day, Sunday highest">/);
});

test("CodeAnt on #801: standalone .ba-icon-btn buttons take the 10px control corner too", () => {
  const rule = css.match(/:is\(([^)]*\.ba-btn[^)]*)\)[^{]*\{\s*border-radius:\s*var\(--zella-radius-control\);/);
  assert.ok(rule && rule[1].split(",").map((s) => s.trim()).includes(".ba-icon-btn"));
});

test("CodeAnt on #801: the focus ring fields actually draw (--zella-focus) is at least 3:1 on every surface", () => {
  // --zella-focus is a white gap and then the ring; its last colour is what must stand out (WCAG 2.4.13)
  const ring = (token("--zella-focus")?.match(/#[0-9A-Fa-f]{6}/g) ?? []).at(-1);
  assert.ok(ring, "--zella-focus names its ring colour");
  for (const bg of ["--zella-card", "--zella-bg", "--zella-subtle"]) assert.ok(ratio(ring, token(bg)) >= 3, `focus ring on ${bg}`);
});

test("CodeAnt on #801: the moodboard's smallest text is the design system's 12px", () => {
  const html = readFileSync(new URL("../../docs/superpowers/specs/moodboard-kit-zella.html", import.meta.url), "utf8");
  assert.match(html, /\.chip i\{[^}]*font-size:12px/);
  assert.match(html, /font-size="12" fill="#5B6474">Closed/);
});

test("CodeAnt on #801: row danger links take the control corner in the kit look, not the old 999px pill", () => {
  const polish = readFileSync(new URL("../src/styles/admin-polish.css", import.meta.url), "utf8");
  // .bd-row-actions left the selector when nothing used it any more (the People tab's kit row menu, 13 Dec 2026)
  const rule = polish.match(/html:root \.owner-app :is\(\.wiz-link-danger\.bd-inline\) \{ border-radius: ([^;]+); \}/);
  assert.ok(rule, "the kit look's rule for row danger links");
  assert.equal(rule[1], "var(--zella-radius-control)");
});

test("CodeAnt on #801: a focused search field still takes the primary focus edge", () => {
  // the control line rule outweighs components.css's :focus-within, so it must step aside while the field has focus
  assert.match(css, /:is\(\.owner-search, \.ba-search, \.zs-search\):not\(:focus-within\) \{ border-color: var\(--zella-border-strong\); \}/);
});

test("CodeAnt on #801: text and controls pass on every surface the look draws, alternate and selected included", () => {
  for (const bg of ["--zella-alt", "--zella-nav-active", "--zella-primary-soft"]) {
    for (const tx of ["--zella-text", "--zella-text-2", "--zella-text-secondary", "--zella-text-faint"]) assert.ok(ratio(token(tx), token(bg)) >= 4.5, `${tx} on ${bg}`);
    assert.ok(ratio(token("--zella-border-strong"), token(bg)) >= 3, `control lines on ${bg}`);
  }
});

test("CodeAnt on #801: the moodboard's admin home shows the five number cards, Open support tickets included", () => {
  const html = readFileSync(new URL("../../docs/superpowers/specs/moodboard-kit-zella.html", import.meta.url), "utf8");
  const grid = html.slice(html.indexOf('<div class="grid4">'), html.indexOf('<div class="row2">'));
  assert.equal((grid.match(/<div class="card">/g) ?? []).length, 5);
  assert.match(grid, /Open support tickets/);
});

test("CodeAnt on #801: --zella-focus is a ring shadow, so no outline uses it as a colour", async () => {
  // outline: 2px solid var(--zella-focus) is invalid in every look (the token is a box-shadow list), so the browser drew
  // no focus outline at all on those controls
  const { readdirSync, statSync } = await import("node:fs");
  const walk = (d) => readdirSync(d).flatMap((n) => { const p = `${d}/${n}`; return statSync(p).isDirectory() ? walk(p) : p.endsWith(".css") ? [p] : []; });
  const root = new URL("../src", import.meta.url).pathname;
  const bad = walk(root).filter((f) => /outline:[^;]*var\(--zella-focus\)/.test(readFileSync(f, "utf8"))).map((f) => f.slice(root.length + 1));
  assert.deepEqual(bad, []);
});

// Owner, 13 Dec 2026: sign-in and every customer link page use the Zella Voice palette. One source of truth (ARC-7,
// UX-13): the tokens live only on :root in tokens.css; zella-theme.css keeps the look's element rules and sets no token.
test("one palette for every page: tokens.css :root holds it, nothing re-points it", () => {
  assert.doesNotMatch(css, /--zella-[\w-]+\s*:/, "zella-theme.css declares no token");
  assert.equal(token("--zella-font")?.startsWith('"Geist"'), true);
  assert.match(token("--zella-display") ?? "", /^"Geist"/);
  assert.equal(token("--zella-text-page"), "24px");
});

// What the public pages draw with beyond the shared text and lines: status words on their tints and on cards, links
// and buttons in the action colour, coral only as a mark (UX-16, UX-19).
test("public pages' tokens: status, links, buttons and field edges meet the contrast minimums", () => {
  for (const s of ["success", "info", "warning", "danger"]) {
    assert.ok(ratio(token(`--zella-${s}`), token(`--zella-${s}-bg`)) >= 4.5, `${s} text on its tint`);
    assert.ok(ratio(token(`--zella-${s}`), token("--zella-card")) >= 4.5, `${s} text on a card`);
  }
  assert.ok(ratio(token("--zella-on-success"), token("--zella-success")) >= 4.5, "text on a solid success surface");
  assert.ok(ratio(token("--zella-on-danger"), token("--zella-danger")) >= 4.5, "text on the danger button");
  for (const bg of ["--zella-bg", "--zella-card", "--zella-alt", "--zella-primary-soft"]) {
    assert.ok(ratio(token("--zella-primary"), token(bg)) >= 4.5, `links and the action colour on ${bg}`);
    assert.ok(ratio(token("--zella-text-secondary"), token(bg)) >= 4.5, `secondary text on ${bg}`);
  }
  assert.ok(ratio(token("--zella-border-strong"), token("--zella-alt")) >= 3, "field edges on the alternate surface");
});

test("CodeAnt on #815: no focus outline uses the pale coral border (about 1.7:1 on white, under the 3:1 a focus ring needs)", () => {
  const root = new URL("../src/", import.meta.url).pathname;
  const walk = (d) => readdirSync(d).flatMap((f) => { const p = d + f; return statSync(p).isDirectory() ? walk(p + "/") : p.endsWith(".css") ? [p] : []; });
  for (const f of walk(root)) {
    const css = readFileSync(f, "utf8");
    assert.doesNotMatch(css, /:focus(-visible)?[^{]*\{[^}]*outline:[^;}]*var\(--zella-primary-border\)/, f);
  }
});

test("CodeAnt on #815: the top bar's paper is the page token, so the palette lives once in tokens.css", () => {
  const theme = readFileSync(new URL("../src/styles/zella-theme.css", import.meta.url), "utf8");
  assert.match(theme, /:is\(\.owner-topbar, \.ba-header\) \{\n  background: color-mix\(in srgb, var\(--zella-bg\) 92%, transparent\);/);
  assert.doesNotMatch(theme, /rgba\(250, 250, 247/);
});
