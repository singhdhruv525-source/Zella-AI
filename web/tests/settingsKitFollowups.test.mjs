// CodeAnt on #883 (21 Dec): Business onboarding shows below the Businesses list on a phone as on a computer, and the
// customer data request kinds say they count every request, not only the open ones.
//   cd web && node --test tests/settingsKitFollowups.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("both Businesses lists, the phone's and the computer's, show Business onboarding below them", () => {
  const dash = src("OwnerDashboard.jsx");
  const uses = dash.split("<BusinessesPage").slice(1).map((s) => s.slice(0, s.indexOf("/>")));
  assert.equal(uses.length, 2);
  for (const u of uses) assert.match(u, /after=\{onboardingAfter\}/);
  assert.match(dash, /const onboardingAfter = <div className="tw:mt-6"><Onboarding /);
});

test("the request kinds are labelled as counting every request, apart from Open and Overdue", () => {
  const data = src("settings/kit/DataSection.jsx");
  assert.match(data, /label=\{`\$\{words\(k\)\}, every request kept`\}/);
});

// CodeAnt on #883 (21 Dec): the draft editor opens above the documents, away from the card's Edit or Start a draft
// button, so it takes focus on its heading (and scrolls to it) when it opens
test("the legal draft editor takes focus on its heading when it opens", () => {
  const legal = src("settings/kit/LegalSection.jsx");
  const editor = legal.slice(legal.indexOf("function LegalEditor("));
  assert.match(editor, /const heading = useRef\(null\);/);
  assert.match(editor, /useEffect\(\(\) => \{ heading\.current\?\.focus\(\); heading\.current\?\.scrollIntoView\?\.\(\{ block: "start" \}\); \}, \[edit\]\);/);
  assert.match(editor, /<h2 ref=\{heading\} tabIndex=\{-1\}/);
});

// CodeAnt on #883 (21 Dec, round 2): opening another draft while the editor is open gives a fresh editor, so Save
// never sends the first draft's id and values under the second one's heading
test("each opened draft gets its own editor (keyed), so Save sends the draft on screen", () => {
  const legal = src("settings/kit/LegalSection.jsx");
  assert.match(legal, /const opened = useRef\(0\);/);
  assert.match(legal, /setEdit\(\{ seq: \+\+opened\.current, zone: viewerZone\(\), kind,/);
  assert.match(legal, /setEdit\(\{ seq: \+\+opened\.current, zone, id: x\.id,/);
  assert.match(legal, /<LegalEditor key=\{edit\.seq\} edit=\{edit\}/);
});

// CodeAnt on #883 (21 Dec, round 3): the alert emails switch is small, so its touch area is grown to the 44px tap
// size around it, as the wizard's switches are (UX-17)
test("the alert emails switch has a 44px touch area", () => {
  const parts = src("settings/kit/SettingsParts.jsx");
  assert.match(parts, /export const SWITCH_TAP = "tw:relative tw:after:absolute tw:after:top-1\/2 tw:after:left-1\/2 tw:after:min-h-\[var\(--zella-tap-min\)\] tw:after:min-w-\[var\(--zella-tap-min\)\] tw:after:-translate-x-1\/2 tw:after:-translate-y-1\/2 tw:after:content-\[''\]";/);
  assert.match(src("settings/kit/AccountSection.jsx"), /<Switch className=\{SWITCH_TAP\} aria-label="Email me platform alerts"/);
});
