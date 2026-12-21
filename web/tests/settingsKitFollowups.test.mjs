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
