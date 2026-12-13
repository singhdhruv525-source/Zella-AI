// One look (D-283): the Zella Voice look is the only look. The Classic and Glass looks, their stylesheet, their rules
// and the setting that chose them are removed, and every --zella-* token a stylesheet reads is still defined (UX-16).
import test from "node:test";
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const SRC = fileURLToPath(new URL("../src/", import.meta.url));
const files = (dir, out = []) => {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) files(p, out);
    else if (/\.(css|jsx?|mjs)$/.test(name)) out.push(p);
  }
  return out;
};
const ALL = files(SRC).map((p) => ({ p: p.slice(SRC.length), s: readFileSync(p, "utf8") }));
const CSS = ALL.filter((f) => f.p.endsWith(".css"));

test("no stylesheet or script switches looks any more", () => {
  assert.equal(existsSync(join(SRC, "styles/glass.css")), false, "glass.css is removed");
  for (const { p, s } of ALL) {
    assert.doesNotMatch(s, /data-zella-theme|dataset\.zellaTheme/, p);
    assert.doesNotMatch(s, /var\(--glass-|--zella-wallpaper|--zella-glass-base|--zella-pop-/, p);
  }
  assert.doesNotMatch(readFileSync(join(SRC, "main.jsx"), "utf8"), /glass\.css/);
});

test("the Appearance setting offers no look to choose", () => {
  const panel = readFileSync(join(SRC, "settings/AppearancePanel.jsx"), "utf8");
  assert.doesNotMatch(panel, /\b(Classic|Glass)\b|theme:|Background picture|Match colors/);
  assert.match(panel, /aria-label="Sidebar"/, "the sidebar choice stays");
  assert.match(panel, /<NotificationSound \/>/, "the notification sound stays");
});

test("every --zella-* token a stylesheet reads is defined (UX-16)", () => {
  const defined = new Set();
  for (const { s } of ALL) for (const m of s.matchAll(/["'\s{;](--zella-[\w-]+)["']?\s*:/g)) defined.add(m[1]);
  const missing = new Set();
  for (const { p, s } of CSS) {
    for (const m of s.matchAll(/var\((--zella-[\w-]+)\s*\)/g)) if (!defined.has(m[1])) missing.add(`${m[1]} (${p})`);
  }
  assert.deepEqual([...missing], []);
});

test("CodeAnt on #809: the coral accent and the top bar's fill come from the Zella Voice tokens, never repeated literals", () => {
  const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  assert.match(read("BusinessApp.css"), /html:root \.td-week li\.on \.td-week-bar::after \{ background: var\(--zella-live\); \}/);
  assert.match(read("styles/crm-look.css"), /html:root:has\(\.ba-root\) \{ --crm-accent: var\(--zella-live\); \}/);
  assert.match(read("styles/phone-nav.css"), /html:root \.pn-top \{ background: color-mix\(in srgb, var\(--zella-bg\) 92%, transparent\);/);
});
