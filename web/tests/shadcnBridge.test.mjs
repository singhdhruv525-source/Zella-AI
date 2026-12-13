// shadcn is styled only by the Zella Voice tokens (UX-13, UX-16; docs/superpowers/specs/2026-12-13-shadcn-admin-crm-design.md
// §5): every shadcn colour variable is one var(--zella-...) token, every token it names exists in tokens.css (so the three
// looks, which re-point those tokens, carry shadcn with them), and Tailwind's reset (preflight) is never loaded, so the
// existing pages keep their own base styles.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const BRIDGE = "../src/styles/shadcn-bridge.css";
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
  const css = read("../src/index.css");
  assert.match(css, /@import\s+["']tailwindcss\/theme(\.css)?["']/);
  assert.match(css, /@import\s+["']tailwindcss\/utilities(\.css)?["']/);
  assert.doesNotMatch(css, /@import\s+["']tailwindcss["']/);
  assert.doesNotMatch(css, /preflight/);
});

// The Vite plugin collects class names from every module it builds, so without a prefix old class names such as
// "hidden", "border" or "table" in existing pages would gain Tailwind styling. The "tw:" prefix makes that impossible.
test("tailwind utilities carry the tw prefix", () => {
  assert.match(read("../src/index.css"), /@import\s+["']tailwindcss\/theme\.css["'][^;]*\bprefix\(tw\)/);
  assert.equal(JSON.parse(read("../components.json")).tailwind.prefix, "tw");
});

// The app sets the root font size to 14px, so Tailwind's rem-based sizes would shrink every shadcn component by
// 12.5%. Spacing is pinned to 4px and text sizes come from the Zella Voice type scale.
test("sizes do not depend on the root font size", () => {
  const css = read(BRIDGE);
  assert.match(css, /--spacing:\s*4px;/);
  for (const [tw, zv] of [["xs", "xs"], ["sm", "sm"], ["base", "base"], ["lg", "lg"], ["xl", "xl"]]) {
    assert.match(css, new RegExp(`--text-${tw}:\\s*var\\(--zella-text-${zv}\\);`), `--text-${tw}`);
  }
});

test("tw-animate-css is loaded for shadcn's enter and exit animations", () => {
  assert.match(read("../src/index.css"), /@import\s+["']tw-animate-css["'];/);
});
