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

test("CodeAnt on #809: CRM link buttons, name buttons, picker results and sidebar items are 44px on touch screens too", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  const rule = css.match(/@media \(pointer: coarse\) \{\n  html:root:has\(\.ba-root\) :is\(([^)]*)\)/)[1];
  for (const sel of ["a.ba-link", ".ba-namebtn", ".ba-picklist button", ".ba-nav-item", ".ba-nav-group"]) assert.ok(rule.includes(sel), sel);
});

test("CodeAnt on #809: inline link and name buttons get a box on touch screens so their 44px height applies", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /html:root:has\(\.ba-root\) :is\(a\.ba-link, \.ba-namebtn:not\(\.strong\)\) \{ display: inline-flex; align-items: center; \}/);
});

test("CodeAnt on #809: a newer appearance change invalidates the save already on its way, so it can't clear unsynced", () => {
  const src = readFileSync(new URL("../src/appearance.js", import.meta.url), "utf8");
  const fn = src.slice(src.indexOf("function saveToAccount("), src.indexOf("async function writeAccount("));
  assert.match(fn, /saveRun\+\+;/);
});

test("CodeAnt on #809: the Sidebar choice is a radio group with one tab stop and arrow keys, and a visible focus ring", () => {
  const panel = readFileSync(new URL("../src/settings/AppearancePanel.jsx", import.meta.url), "utf8");
  assert.match(panel, /tabIndex=\{sidebarMode\(look\) === o\.key \? 0 : -1\}/);
  assert.match(panel, /onKeyDown=\{radioKeys\}/);
  const css = readFileSync(new URL("../src/settings/settings.css", import.meta.url), "utf8");
  assert.match(css, /\.zs-look:focus-visible \{ outline: none; box-shadow: var\(--zella-focus\); \}/);
});

test("CodeAnt on #809: a failed kit stylesheet load can be tried again (the promise isn't kept rejected)", () => {
  const src = readFileSync(new URL("../src/kitLoad.js", import.meta.url), "utf8");
  assert.match(src, /loading \?\?= import\("\.\/styles\/kit\.css"\)\.catch\(\(error\) => \{ loading = null; throw error; \}\);/);
});

test("CodeAnt on #809: a shots run clears the old dark-look captures (the Glass look is gone)", () => {
  const src = readFileSync(new URL("../../tests/browser/admin-top-tabs.cjs", import.meta.url), "utf8");
  assert.match(src, /for \(const f of fs\.readdirSync\(SHOTS\)\) if \(f\.endsWith\("-dark\.png"\)\) fs\.unlinkSync\(path\.join\(SHOTS, f\)\);/);
});

test("CodeAnt on #812: account saves of the sidebar run one at a time, and a superseded one never writes", () => {
  const src = readFileSync(new URL("../src/appearance.js", import.meta.url), "utf8");
  // a slower older write can't land after a newer one: each write waits for the one before it
  assert.match(src, /const run = saveRun;\n  saveTimer = setTimeout\(\(\) => \{ saveTimer = null; writing = writing\.then\(\(\) => writeAccount\(\{ \.\.\.p \}, run\)\); \}, now \? 0 : 600\);/);
  assert.match(src, /async function writeAccount\(p, run\) \{\n  if \(run !== saveRun\) return;/);
  // and one that a newer change has replaced while it waited stops before it writes
  assert.match(src, /if \(run !== saveRun\) return;   \/\/ replaced while it read: the newer change writes instead\n    const \{ error \} = await supabase\.auth\.updateUser/);
});

test("CodeAnt on #812: a sidebar save that failed says it may not have been saved, never that it wasn't", () => {
  const notice = readFileSync(new URL("../src/AppearanceSaveNotice.jsx", import.meta.url), "utf8");
  // the answer can be lost after the account was written
  assert.match(notice, /Your sidebar changed on this device\. We couldn't confirm it was saved to your account \(\{save\.error\}\)\./);
  assert.doesNotMatch(notice, /it wasn't saved/);
});

test("CodeAnt on #812: the compact sidebar drops the selected item's side mark over the look's own rule", () => {
  // the look's rule (zella-theme.css, loaded later) is html:root:has(...) :is(...active): the dock's must outrank it
  const dock = readFileSync(new URL("../src/styles/sidebar-dock.css", import.meta.url), "utf8");
  assert.match(dock, /html\[data-zella-sidebar="compact"\]:root:has\(\.ba-root\) \.ba-nav-item\.active \{ box-shadow: none; \}/);
});

test("CodeAnt on #812: Appearance says the sidebar follows the account and the notification sound stays on this device", () => {
  const panel = readFileSync(new URL("../src/settings/AppearancePanel.jsx", import.meta.url), "utf8");
  // the sound is kept in this browser only (deviceAlerts), so the account wording covers the sidebar alone
  assert.match(panel, /The sidebar setting changes how \{APP_SCOPE === "crm" \? "the CRM" : "the admin dashboard"\} is laid out for you only, on every device you sign in on\./);
  assert.match(panel, /<Card title="Notification sound" sub="On this device only\.">/);
});
