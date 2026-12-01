// Content review of the admin Businesses screens: the words on screen are true, plain and consistent
// (BIZ-5, NN-11, UX-10, UX-11, BRD-4, SEC-14). Each test pins the fixed wording and refuses the old one.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { callsTile } from "../src/business/vitals.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("untrue claims: canceled data, recording, answering, suspended cards and automations", () => {
  const d = src("BusinessDetails.jsx");
  assert.doesNotMatch(d, /data is kept/, "a canceled business's data is deleted after 30 days (PRV-4)");
  assert.match(d, /its data is deleted 30 days after cancellation\./);
  assert.doesNotMatch(d, /restores exactly/);
  assert.doesNotMatch(d, /The owner is emailed a link/, "the email can fail");
  assert.match(d, /this page shows whether the email was sent/);

  const card = src("admin/spaces/IndustrySpaceCard.jsx");
  assert.doesNotMatch(card, /"Setting up"/, "a suspended business is not setting up");
  assert.match(card, /b\.live \? "Live" : "Not live"/);

  const ov = src("business/OverviewTab.jsx");
  assert.doesNotMatch(ov, /Answering calls/, "live is not the same as answering");
  assert.doesNotMatch(ov, /Calls recorded/);
  assert.match(ov, /\["Calls", String\(data\.callCount\)\]/);
  assert.doesNotMatch(src("business/CallsTab.jsx"), /recorded in all/);
  assert.equal(callsTile({ callCount: 4 }).label, "Calls");
  assert.equal(callsTile({}).label, "Calls");

  const wiz = src("wizard/AutomationsStep.jsx");
  assert.doesNotMatch(wiz, /Call back anyone whose call was missed/);
  assert.match(wiz, /unless the call was already handled or the business's contact rules say no/);
  assert.doesNotMatch(wiz, /Reach out to people you haven't heard from/);
  assert.match(wiz, /Only those who agreed to marketing messages get one\./);

  const auto = src("business/AutomationsTab.jsx");
  assert.match(auto, /Messages go out only while texting and email are switched on for Zella Voice\./);
  assert.doesNotMatch(auto, /starts sending again/);
});
