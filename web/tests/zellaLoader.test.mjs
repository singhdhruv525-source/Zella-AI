// The shared loading and empty states (owner, 13 Dec 2026): one Zella Voice loader (the brand's two bars moving up and
// down) that appears only when a wait is long enough to notice, one empty state that says what is missing and what to
// do, and plain words for the setup stages so no internal code reaches a screen (UX-1, UX-10, UX-11, ARC-7).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { LOADER_DELAY_MS, loaderVisible } from "../src/ui/loaderLogic.js";
import { setupStageWords } from "../src/copy/plainWords.js";
import { STATUS_ORDER } from "../src/wizardProgress.js";

const read = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("a wait under 0.3 seconds shows nothing; a longer one shows the loader", () => {
  assert.equal(LOADER_DELAY_MS, 300);
  assert.equal(loaderVisible(0), false);
  assert.equal(loaderVisible(299), false);
  assert.equal(loaderVisible(300), true);
  assert.equal(loaderVisible(5000), true);
  assert.equal(loaderVisible(-5), false);
  assert.equal(loaderVisible(Number.NaN), false);
});

test("the loader is announced to screen readers and holds still for people who turn motion off", () => {
  const jsx = read("ui/ZellaLoader.jsx");
  const css = read("styles/zella-loader.css");
  assert.match(jsx, /role="status"/);
  assert.match(jsx, /aria-live="polite"/);
  assert.match(css, /prefers-reduced-motion: reduce/);
  assert.match(css, /var\(--zella-bar-1\)/);
  assert.match(css, /var\(--zella-bar-2\)/);
  assert.match(css, /\.zv-empty-title \{[^}]*font-weight: 600;/, "headings are weight 600 (DESIGN_SYSTEM.md)");
  assert.match(css, /\.zv-empty \.ba-empty-actions \{/, "add buttons passed in a .ba-empty-actions row keep their layout");
  const tokens = read("styles/tokens.css");
  assert.match(tokens, /--zella-bar-1: #FF4F2E;/);
  assert.match(tokens, /--zella-bar-2: #FD9C88;/);
  assert.match(read("main.jsx"), /import '\.\/styles\/zella-loader\.css'/);
});

test("every shared loading helper uses the Zella Voice loader instead of plain loading text", () => {
  for (const file of ["BusinessApp.jsx", "settings/SettingsKit.jsx", "onboarding/kit.jsx"]) {
    const src = read(file);
    assert.match(src, /<ZellaLoader\b/, `${file} renders the shared loader`);
    assert.doesNotMatch(src, /aria-busy="true">Loading…/, `${file} no longer prints bare loading text`);
  }
});

test("every shared empty helper uses the one empty state", () => {
  for (const file of ["BusinessShared.jsx", "settings/SettingsKit.jsx", "business/shared.jsx", "onboarding/kit.jsx"]) {
    assert.match(read(file), /<EmptyState\b/, `${file} renders the shared empty state`);
  }
  const jsx = read("ui/EmptyState.jsx");
  assert.match(jsx, /role=\{alert \? "alert" : "status"\}/, "status by default, alert for a failed load");
});

test("every setup stage reads as words, and an unknown one never shows its code", () => {
  for (const code of STATUS_ORDER) {
    const words = setupStageWords(code);
    assert.ok(words && !/_/.test(words), `${code} has words without underscores`);
    assert.doesNotMatch(words, /[—–]/);
  }
  assert.equal(setupStageWords("business_info"), "Business details saved");
  assert.equal(setupStageWords("active"), "Live");
  assert.equal(setupStageWords("some_new_stage"), "Setup in progress");
  assert.equal(setupStageWords(null), "Not started");
  assert.equal(setupStageWords("toString"), "Setup in progress");
});

test("a loading message passed to the admin Empty shows the loader, not an empty inbox", () => {
  const src = read("business/shared.jsx");
  assert.match(src, /\/\^loading\\b\/i\.test\(children\)\) return <ZellaLoader/);
});

test("the setup list shows stage words, not codes", () => {
  assert.match(read("settings/panels/Onboarding.jsx"), /\["Step", \(b\) => setupStageWords\(b\.onboarding_status\)\]/);
});

test("a loader whose delay drops to 0 shows at once instead of staying blank", () => {
  assert.match(read("ui/ZellaLoader.jsx"), /const shown = delay <= 0 \|\| done === wait;/);
});

test("each change of delay starts a fresh wait, even back to an earlier value", () => {
  assert.match(read("ui/ZellaLoader.jsx"), /const wait = useMemo\(\(\) => \(\{ delay \}\), \[delay\]\);/);
});

test("a failed-load empty state (error icon) is announced at once", () => {
  assert.match(read("BusinessShared.jsx"), /alert = icon === "error"/);
});

test("the loader takes space only once it shows, and whole settings pages wait with the page size", () => {
  const css = read("styles/zella-loader.css");
  assert.match(css, /\.zv-loader\.page\.shown \{ min-height/);
  assert.match(css, /\.zv-loader\.inline\.shown \{ min-height/);
  assert.doesNotMatch(css, /\.zv-loader\.(page|inline) \{ min-height/);
  assert.match(css, /gap: var\(--zella-space-6\)/);
  assert.match(read("SettingsPage.jsx"), /<Loading page \/>/);
});

test("the empty state's spacing comes from the spacing tokens", () => {
  const css = read("styles/zella-loader.css");
  const empty = css.slice(css.indexOf(".zv-empty {"));
  assert.doesNotMatch(empty, /(gap|margin-top): (8|12|16|24)px/);
});

test("a CRM empty state with a Loading title shows the loader, and the empty state uses radius tokens", () => {
  assert.match(read("BusinessShared.jsx"), /\/\^loading\\b\/i\.test\(title\)\) return <ZellaLoader/);
  const css = read("styles/zella-loader.css");
  assert.doesNotMatch(css.slice(css.indexOf(".zv-empty {")), /border-radius: [0-9]+px/);
});

test("paused and failed setups read as words, and a failed load is announced at once", () => {
  assert.equal(setupStageWords("paused"), "Paused");
  assert.equal(setupStageWords("failed"), "Setup failed");
  assert.match(read("ui/EmptyState.jsx"), /role=\{alert \? "alert" : "status"\}/);
});

test("a whole business page waits with the page-size loader", () => {
  assert.match(read("BusinessDetails.jsx"), /<ZellaLoader size="page" label="Loading business" \/>/);
});

test("the two bars rise in turn, half a beat apart", () => {
  const css = read("styles/zella-loader.css");
  assert.match(css, /i:first-child \{ animation: zv-bar-up 1\.1s ease-in-out infinite; \}/);
  assert.match(css, /i:last-child \{ animation: zv-bar-up 1\.1s ease-in-out -0\.55s infinite; \}/);
});

test("every setup stage the database allows has words", () => {
  for (const code of ["started", "business_info", "industry_setup", "owner_setup", "plan_setup", "ai_setup", "communications_setup",
    "calendar_setup", "automation_setup", "team_setup", "customer_import", "testing", "ready", "active", "paused", "failed"]) {
    assert.notEqual(setupStageWords(code), "Setup in progress", code);
  }
});

test("the CRM Empty can announce a failure at once, and empty-state buttons are full touch size on phones", () => {
  assert.match(read("BusinessShared.jsx"), /<EmptyState compact=\{compact\} icon=\{icon\} title=\{title\} action=\{action\} alert=\{alert\}>/);
  assert.match(read("BusinessShared.jsx"), /alert = icon === "error", compact = true \}\)/, "compact by default inside panels");
  assert.match(read("styles/zella-loader.css"), /\.zv-empty-actions \.ba-btn, \.zv-empty \.ba-empty-actions \.ba-btn \{ min-height: 44px; \}/);
  // the whole phone layout (under 768px), not only under 600px
  assert.match(read("styles/zella-loader.css"), /@media \(max-width: 767px\) \{ \.zv-empty-actions \.ba-btn/);
});

test("the empty state itself turns a Loading title into the loader", () => {
  assert.match(read("ui/EmptyState.jsx"), /\/\^loading\\b\/i\.test\(title\)\) return <ZellaLoader/);
});

test("the admin Empty can announce a failure at once; a loader that went to 0 waits again for a later delay", () => {
  assert.match(read("business/shared.jsx"), /alert=\{alert\}>\{children\}<\/EmptyState>/);
  assert.match(read("ui/ZellaLoader.jsx"), /if \(wait\.delay <= 0\) return undefined;[\s\S]*setDone\(wait\)/);
});

test("a failed load inside an empty state is announced at once (role alert), not politely", () => {
  const records = readFileSync(new URL("../src/BusinessRecords.jsx", import.meta.url), "utf8");
  assert.match(records, /\{loadError \? <div className="ba-panel-body"><Empty icon="error" title=\{loadError\}>/);
  const activity = readFileSync(new URL("../src/business/ActivityTab.jsx", import.meta.url), "utf8");
  // the kit's Activity tab (owner-approved mock-up, 13 Dec 2026): the failed read is StateView's error, which is role alert
  assert.match(activity, /\{supportUnavailable \? <BodyState state="error" title="Support access history didn't load"/);
  assert.match(readFileSync(new URL("../src/components/zv/StateView.jsx", import.meta.url), "utf8"), /const alert = state === "error" \|\| state === "stale";\s*return \(\s*<div\s*role=\{alert \? "alert" : "status"\}/);
});
