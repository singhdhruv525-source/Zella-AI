// The business page with top tabs and no second sidebar (owner decision 3 Dec 2026): the sections run across under the
// header in their groups, each with its hint as a short badge, and business and owner verification opens from a
// button at the top right of the header in the admin's shared side panel (ui/Popup.jsx).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { tabRow } from "../src/business/sections.js";
import { DETAIL_TABS } from "../src/business/tabs.js";
import { verificationOf } from "../src/business/verification.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("tabRow: the sections in their groups, in reading order, each with its place for the arrow keys", () => {
  const row = tabRow(DETAIL_TABS, {});
  assert.deepEqual(row.map((g) => g.label), ["Run it", "Set up", "Money and support"]);
  assert.deepEqual(row.flatMap((g) => g.tabs.map((t) => t.slug)),
    ["overview", "calls", "automations", "activity", "locations", "receptionist", "phone", "people", "configuration", "billing", "support"]);
  assert.deepEqual(row.flatMap((g) => g.tabs.map((t) => t.index)), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
  // a section this admin may not open is left out and the places close up; an empty group goes
  const some = tabRow(DETAIL_TABS.filter((t) => !["activity", "locations", "billing", "support"].includes(t.slug)), {});
  assert.deepEqual(some.map((g) => g.label), ["Run it", "Set up"]);
  assert.deepEqual(some[1].tabs.map((t) => [t.slug, t.index]), [["receptionist", 3], ["phone", 4], ["people", 5], ["configuration", 6]]);
});

test("tabRow: each section's hint rides on its tab as a badge and in its name", () => {
  const row = tabRow(DETAIL_TABS, { people: "No owner", phone: "No number" });
  const tab = (slug) => row.flatMap((g) => g.tabs).find((t) => t.slug === slug);
  assert.equal(tab("people").hint, "No owner");
  assert.equal(tab("people").name, "People, No owner");
  assert.equal(tab("phone").hint, "No number");
  assert.equal(tab("calls").hint, null);
  assert.equal(tab("calls").name, "Calls");
});

test("verificationOf: one status word and tone from the two documents, never a guess", () => {
  const doc = (kind, status) => ({ kind, status });
  assert.deepEqual(verificationOf({ documentsAvailable: false }), { available: false, word: "Not set up", tone: "neutral", rows: [] });
  assert.equal(verificationOf({ documents: [] }).word, "Not uploaded");
  assert.equal(verificationOf({ documents: [] }).tone, "neutral");
  const v = verificationOf({ documents: [doc("business_registration", "verified"), doc("owner_identity", "verified")] });
  assert.deepEqual([v.word, v.tone], ["Verified", "success"]);
  assert.deepEqual(v.rows.map((r) => [r.title, r.ok, r.detail]), [["Business registration", true, "Verified"], ["Owner's photo ID", true, "Verified"]]);
  const w = verificationOf({ documents: [doc("business_registration", "verified"), doc("owner_identity", "pending")] });
  assert.deepEqual([w.word, w.tone], ["Waiting for review", "warning"]);
  const r = verificationOf({ documents: [{ kind: "owner_identity", status: "rejected", review_note: "Blurry" }, doc("business_registration", "pending")] });
  assert.deepEqual([r.word, r.tone], ["Rejected", "danger"]);
  assert.equal(r.rows[1].detail, "Rejected: Blurry");
  const half = verificationOf({ documents: [doc("business_registration", "verified")] });
  assert.deepEqual([half.word, half.tone], ["1 of 2 verified", "warning"]);
  assert.equal(half.rows[1].detail, "Not uploaded");
});

test("the page has no second sidebar: a header across the top, then the tab row, then the full width content", () => {
  const d = src("BusinessDetails.jsx");
  assert.doesNotMatch(d, /<aside/);
  assert.doesNotMatch(d, /sp-brail/);
  assert.match(d, /<header className="sp-bhead" style=\{heroColors\}>/);
  assert.ok(d.indexOf('<header className="sp-bhead"') < d.indexOf('role="tablist"'));
  assert.ok(d.indexOf('role="tablist"') < d.indexOf('<div className="sp-bmain">'));
  assert.doesNotMatch(src("admin/spaces/spaces.css"), /\.sp-brail/);
});

test("the tab row: one tablist across, group labels, hint badges, arrow keys left and right", () => {
  const d = src("BusinessDetails.jsx");
  assert.match(d, /role="tablist" aria-label="Business sections" aria-orientation="horizontal"/);
  assert.match(d, /tabRow\(tabs, hints\)/);
  assert.match(d, /<span className="sp-btabs-group-name" aria-hidden="true">\{g\.label\}<\/span>/);
  assert.match(d, /<em className=\{`sp-btab-hint/);
  assert.match(d, /tabKeyTarget\(event\.key, t\.index, flat\.length, "horizontal"\)/);
  const css = src("admin/spaces/spaces.css");
  // scrolls sideways inside itself, never the page; a visible focus ring
  assert.match(css, /\.sp-btabs \{[^}]*overflow-x: auto;/);
  assert.match(css, /\.sp-btab:focus-visible \{[^}]*box-shadow: var\(--zella-focus\)/);
});

test("the Verification button: top right of the header, its status as a word, opening the shared side panel", () => {
  const d = src("BusinessDetails.jsx");
  assert.match(d, /const verification = verificationOf\(data\);/);
  assert.match(d, /className="owner-secondary-button sp-bhead-verify" aria-haspopup="dialog"/);
  assert.match(d, /<Pill tone=\{verification\.tone\}>\{verification\.word\}<\/Pill>/);
  assert.match(d, /onClick=\{\(\) => setVerifyOpen\(true\)\}/);
  assert.match(d, /\{verifyOpen && <VerificationPanel /);
  const p = src("business/VerificationPanel.jsx");
  assert.match(p, /import \{ Popup, CloseButton \} from "\.\.\/ui\/Popup";/);
  assert.match(p, /<Popup size="narrow"/);
  // it moved: Overview no longer has its own Verification card
  assert.doesNotMatch(src("business/OverviewTab.jsx"), /title="Verification"/);
  const css = src("admin/spaces/spaces.css");
  assert.match(css, /grid-template-areas: "id verify"/);
});
