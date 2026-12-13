// The Zella Voice look is the owner's shadcn UI Kit look (owner, 13 Dec 2026: "fully the kit's look", D-282): the kit's
// neutral theme measured from its live CRM dashboard, with three values darkened only as far as the rulebook's contrast
// minimums need (UX-16 to UX-19). zella-theme.css holds it; Classic and Glass stay as other looks.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const css = readFileSync(new URL("../src/styles/zella-theme.css", import.meta.url), "utf8");
const block = css.slice(css.indexOf('html[data-zella-theme="zella"]'), css.indexOf("}", css.indexOf('html[data-zella-theme="zella"]')));
const token = (n) => (block.match(new RegExp(`${n}:\\s*([^;]+);`)) ?? [])[1]?.trim();

const KIT = {
  "--zella-bg": "#FFFFFF", "--zella-sidebar": "#FAFAFA", "--zella-card": "#FFFFFF", "--zella-subtle": "#F5F5F5",
  "--zella-primary": "#171717", "--zella-on-primary": "#FAFAFA", "--zella-text": "#0A0A0A", "--zella-border": "#E5E5E5",
  "--zella-nav-active": "#F5F5F5", "--zella-danger": "#B91C1C", "--zella-radius-control": "10px", "--zella-radius-sm": "10px", "--zella-radius-md": "10px",
  "--zella-radius-lg": "14px", "--zella-radius-card": "14px", "--zella-nav-marker": "transparent",
};

test("the Zella Voice look takes the kit's values", () => {
  for (const [k, v] of Object.entries(KIT)) assert.equal(token(k)?.toUpperCase(), v.toUpperCase(), k);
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
test("the phone menu's marker follows the kit look, not coral", () => {
  const phone = readFileSync(new URL("../src/styles/phone-nav.css", import.meta.url), "utf8");
  assert.doesNotMatch(phone, /data-zella-theme="zella"\][^{]*\{[^}]*--pn-mark:\s*#FF4F2E/i);
  assert.match(phone, /html\.pn-phone\[data-zella-theme="zella"\] \{ --pn-mark: var\(--zella-primary\); \}/);
});

// CodeAnt on pull request 801: old buttons draw keyboard focus with --zella-primary-ring (motion.css), and the old
// search fields use the hairline. Both must reach 3:1 against white (WCAG 2.4.13, 1.4.11).
test("focus ring and search field edges are visible in the kit look", () => {
  const m = (token("--zella-primary-ring") ?? "").match(/rgba\((\d+),\s*(\d+),\s*(\d+),\s*([\d.]+)\)/);
  assert.ok(m, "primary ring is an rgba colour");
  const [r, g, b, a] = m.slice(1).map(Number);
  const blend = "#" + [r, g, b].map((c) => Math.round(c * a + 255 * (1 - a)).toString(16).padStart(2, "0")).join("");
  assert.ok(ratio(blend, "#FFFFFF") >= 3, `focus ring ${blend} on white`);
  assert.match(css, /:is\(\.owner-search, \.ba-search\)\s*\{\s*border-color:\s*var\(--zella-border-strong\);/);
});

// CodeAnt nitpicks on pull request 801: menu hover is the quiet hover, not the selected fill; older buttons take the
// control corner too.
test("menu hover and older buttons follow the kit look", () => {
  const side = readFileSync(new URL("../src/components/ui/sidebar.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(side, /default:\s*"tw:hover:bg-sidebar-accent/);
  assert.match(css, /:is\(\.ba-btn, \.ba-btn\.sm, \.owner-button, \.owner-icon-button,/);
});
