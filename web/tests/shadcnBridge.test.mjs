// shadcn is styled only by the Zella Voice tokens (UX-13, UX-16; docs/superpowers/specs/2026-12-13-shadcn-admin-crm-design.md
// §5): every shadcn colour variable is one var(--zella-...) token, every token it names exists in tokens.css (so the
// Zella Voice look, which re-points those tokens, carries shadcn with it), and Tailwind's reset (preflight) is never
// loaded, so the existing pages keep their own base styles. Tailwind's entry is styles/kit.css (kitLoad.js loads it
// for the admin dashboard and the CRM only; kitCss.test.mjs).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const BRIDGE = "../src/styles/shadcn-bridge.css";
const KIT = "../src/styles/kit.css";
const NAMES = ["background", "foreground", "card", "card-foreground", "popover", "popover-foreground", "primary",
  "primary-foreground", "secondary", "secondary-foreground", "muted", "muted-foreground", "accent", "accent-foreground",
  "destructive", "destructive-foreground", "overlay", "border", "input", "ring", "radius", "sidebar", "sidebar-foreground", "sidebar-primary",
  "sidebar-primary-foreground", "sidebar-accent", "sidebar-accent-foreground", "sidebar-border", "sidebar-ring"];

test("every shadcn variable maps to a zella token", () => {
  assert.ok(existsSync(new URL(BRIDGE, import.meta.url)), "shadcn-bridge.css exists");
  const css = read(BRIDGE);
  for (const n of NAMES) {
    const decl = [...css.matchAll(new RegExp(`(?<![\\w-])--${n}\\s*:\\s*([^;]+);`, "g"))].map((m) => m[1].trim());
    assert.equal(decl.length, 1, `--${n} is declared exactly once`);
    assert.match(decl[0], /^var\(--zella-[a-z0-9-]+\)$/, `--${n} is one zella token with no fallback`);
  }
});

test("every zella token the bridge uses exists in tokens.css", () => {
  const used = new Set([...read(BRIDGE).matchAll(/var\((--zella-[a-z0-9-]+)\)/g)].map((m) => m[1]));
  const declared = new Set([...read("../src/styles/tokens.css").matchAll(/(--zella-[a-z0-9-]+)\s*:/g)].map((m) => m[1]));
  assert.ok(used.size > 0);
  for (const t of used) assert.ok(declared.has(t), `${t} is declared in tokens.css`);
});

test("no preflight", () => {
  const css = read(KIT);
  assert.match(css, /@import\s+["']tailwindcss\/theme(\.css)?["']/);
  assert.match(css, /@import\s+["']tailwindcss\/utilities(\.css)?["']/);
  assert.doesNotMatch(css, /@import\s+["']tailwindcss["']/);
  assert.doesNotMatch(css, /preflight/);
});

// The Vite plugin collects class names from every module it builds, so without a prefix old class names such as
// "hidden", "border" or "table" in existing pages would gain Tailwind styling. The "tw:" prefix makes that impossible.
test("tailwind utilities carry the tw prefix", () => {
  assert.match(read(KIT), /@import\s+["']tailwindcss\/theme\.css["'][^;]*\bprefix\(tw\)/);
  assert.equal(JSON.parse(read("../components.json")).tailwind.prefix, "tw");
  assert.equal(JSON.parse(read("../components.json")).tailwind.css, "src/styles/kit.css", "the shadcn CLI writes to the kit's stylesheet");
});

// The app sets the root font size to 14px, so Tailwind's rem-based sizes would shrink every shadcn component by
// 12.5%. Spacing is pinned to 4px and text sizes come from the Zella Voice type scale.
test("sizes do not depend on the root font size", () => {
  const css = read(BRIDGE);
  assert.match(css, /--spacing:\s*var\(--zella-spacing\);/);
  for (const [tw, zv] of [["xs", "xs"], ["sm", "sm"], ["base", "base"], ["lg", "lg"], ["xl", "xl"]]) {
    assert.match(css, new RegExp(`--text-${tw}:\\s*var\\(--zella-text-${zv}\\);`), `--text-${tw}`);
  }
});

test("tw-animate-css is loaded for shadcn's enter and exit animations", () => {
  assert.match(read(KIT), /@import\s+["']tw-animate-css["'];/);
});

// Review fixes (PR #800). Focus rings must be visible (UX-17, WCAG 2.4.13): the ring is the solid primary colour,
// never a faint tint at half strength.
test("focus rings use the solid primary colour", () => {
  assert.match(read(BRIDGE), /--ring:\s*var\(--zella-primary-text\);/);
  const ui = ["button", "input", "textarea", "select", "checkbox", "switch", "badge", "tabs"].map((n) => read(`../src/components/ui/${n}.jsx`)).join("\n");
  assert.doesNotMatch(ui, /ring-ring\/\d+/);
});

// Menus, dialogs, sheets and the phone menu sit on a solid surface token, so text never shows through text.
test("floating surfaces are solid", () => {
  assert.match(read(BRIDGE), /--popover:\s*var\(--zella-surface-solid\);/);
  assert.match(read("../src/styles/tokens.css"), /--zella-surface-solid:\s*var\(--zella-card\);/);
  for (const f of ["dialog", "sheet"]) assert.match(read(`../src/components/ui/${f}.jsx`), /tw:bg-popover/, f);
  assert.match(read("../src/components/ui/sidebar.jsx"), /className="tw:w-\(--sidebar-width\) tw:bg-popover/, "the phone menu sheet");
});

// The Zella Voice palette's corners (owner, 14 Dec 2026): controls 10px, cards 14px. The kit's components use
// rounded-md for inputs, selects and buttons and rounded-xl for cards; each corner size is one zella token, not a sum
// worked out from --radius (which gave inputs 8px).
test("the kit's corner sizes are the Zella Voice tokens: controls 10px, cards 14px", () => {
  const css = read(BRIDGE);
  const tokens = read("../src/styles/tokens.css");
  const want = { sm: "--zella-radius-note", md: "--zella-radius-control", lg: "--zella-radius-md", xl: "--zella-radius-lg" };
  for (const [size, token] of Object.entries(want)) {
    const decl = [...css.matchAll(new RegExp(`--radius-${size}\\s*:\\s*([^;]+);`, "g"))].map((m) => m[1].trim());
    assert.deepEqual(decl, [`var(${token})`], `--radius-${size} is var(${token})`);
  }
  const px = (t) => tokens.match(new RegExp(`${t}\\s*:\\s*(\\d+)px`))?.[1];
  assert.equal(px("--zella-radius-control"), "10", "controls are 10px");
  assert.equal(px("--zella-radius-lg"), "14", "cards are 14px");
});

// The Zella Voice palette (owner, 14 Dec 2026: "Keep zella voice pallet"): coral (--zella-live) marks what is selected
// or on; midnight (--primary) stays the action colour. The kit's selected states read --selected, never --primary.
test("selected and on are coral in the kit; midnight stays for actions", () => {
  const css = read(BRIDGE);
  const one = (n) => [...css.matchAll(new RegExp(`(?<![\\w-])--${n}\\s*:\\s*([^;]+);`, "g"))].map((m) => m[1].trim());
  assert.deepEqual(one("selected"), ["var(--zella-live)"]);
  assert.deepEqual(one("selected-soft"), ["var(--zella-primary-soft)"]);
  assert.deepEqual(one("color-selected"), ["var(--selected)"]);
  assert.deepEqual(one("color-selected-soft"), ["var(--selected-soft)"]);
  for (const f of ["checkbox", "radio-group", "switch", "field"]) {
    const src = read(`../src/components/ui/${f}.jsx`);
    assert.doesNotMatch(src, /(data-\[state=checked\]|has-data-\[state=checked\]):(bg|border|text)-primary(?![\w-])/, `${f}: a checked state is not midnight`);
    assert.match(src, /(data-\[state=checked\]|has-data-\[state=checked\]):(bg|border)-selected/, `${f}: a checked state is coral`);
  }
  assert.match(read("../src/components/ui/radio-group.jsx"), /tw:rounded-full tw:bg-selected" \/>/, "the radio dot is coral");
});
