// Create a business, step 3 in parts (owner, 14 Dec 2026: "Divide step three in parts ... Like 4"; approved mock-ups
// create-phone-new and create-connections): Phone number and Connections are steps of the Phone number group, each
// saved on its own (sql/zella_setup_parts.sql). Texting registration joins them next.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { WIZARD_STEPS } from "../src/wizardProgress.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("the Phone number group has the Phone number, Texting registration and Connections steps, in that order", () => {
  const i = WIZARD_STEPS.findIndex((s) => s.key === "integrations");
  assert.equal(WIZARD_STEPS[i].label, "Phone number");
  assert.deepEqual(WIZARD_STEPS[i + 1], { key: "texting", label: "Texting registration", optional: true, onlyWhen: "texting" });
  assert.deepEqual(WIZARD_STEPS[i + 2], { key: "connections", label: "Connections", optional: true });
  assert.match(src("wizard/groups.js"), /\{ name: "Phone number", steps: \["integrations", "texting", "connections"\] \}/);
});

test("each part saves on its own: the Phone number part without the spam settings, Connections with them", () => {
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /write\("setup_save_integrations", \{ businessId, integrations: setup\.integrations, part: "phone" \}\)/);
  assert.match(w, /write\("setup_save_integrations", \{ businessId, integrations: setup\.integrations, part: "connections", spam: setup\.spam \}\)/);
});

test("the Phone number page has no calendar or More settings; Connections has the calendar, mailbox, lead sources and spam", () => {
  const phone = src("wizard/IntegrationsStep.jsx");
  const phonePart = phone.slice(phone.indexOf("export function IntegrationsStep"), phone.indexOf("export function ConnectionsStep"));
  assert.doesNotMatch(phonePart, /More settings|label="Calendar"/);
  const conn = phone.slice(phone.indexOf("export function ConnectionsStep"));
  for (const label of ["Calendar", "Mailbox the business uses", "Lead sources", "Spam protection"]) assert.match(conn, new RegExp(`label="${label}"`));
  assert.match(src("CreateBusinessWizard.jsx"), /connections: "The calendar, mailbox and lead sources the business uses, and how calls and texts that look like spam are handled\. Each one shows Not connected until it is connected and verified after setup\.",/);
});

test("the switches on Connections are coral when on, and a choice keeps its arrow inside its box", () => {
  const css = src("CreateBusinessWizard.css");
  assert.match(css, /\.wiz-builder \.wiz-toggle\.on \{ background: var\(--zella-live\); border-color: var\(--zella-live\); \}/);
  assert.match(css, /\.wiz-spam-row \[data-slot="native-select-wrapper"\] \{ flex-shrink: 0; width: min\(260px, 100%\); \}/);
  assert.match(css, /\.wiz-spam-row \[data-slot="native-select-wrapper"\] select \{ max-width: none; width: 100%; \}/);
});

// owner, 14 Dec 2026: "The text registration should be only open if needed" ... "yes add that question"
test("Will this business text its customers? is asked on the Phone number page, answered from the industry", () => {
  const phone = src("wizard/IntegrationsStep.jsx");
  const phonePart = phone.slice(phone.indexOf("export function IntegrationsStep"), phone.indexOf("export function ConnectionsStep"));
  assert.match(phonePart, /<Field label="Will this business text its customers\?" hint="Answered from its industry\. Yes opens Texting registration; no text is sent until it is approved" bare>/);
  assert.match(phonePart, /\[\[true, "Yes", "Reminders, replies and missed call texts"\], \[false, "No", "Calls only; no texts to customers"\]\]/);
  const data = src("wizard/setupData.js");
  assert.match(data, /textsCustomers: typeof integrations\.texts_customers === "boolean" \? integrations\.texts_customers : offersTexting,/);
  assert.match(data, /const offersTexting = \(data\.modules \?\? \[\]\)\.some\(\(m\) => m\.slug === "sms"\);/);
});

test("Texting registration shows only when the answer is yes", () => {
  assert.deepEqual(WIZARD_STEPS.find((s) => s.key === "texting"), { key: "texting", label: "Texting registration", optional: true, onlyWhen: "texting" });
  assert.match(src("CreateBusinessWizard.jsx"), /visibleSteps\(ALL_STEPS, \{ locations: locationsOn, texting: textingOn \}\)/);
  assert.match(src("CreateBusinessWizard.jsx"), /const textingOn = setup\.integrations\.textsCustomers === true;/);
});

// CodeAnt (CreateBusinessWizard.css ~1102): on phones the switch's track is its ::before (the button is a clear 44 px hit
// area), so an on switch is coral there too: the track, not the button
test("on phones a switch that is on has a coral track and a clear hit area", () => {
  const css = src("CreateBusinessWizard.css");
  const at = css.indexOf(".wiz-builder .wiz-toggle.on { background: var(--zella-live)");
  const after = css.slice(at);
  const phone = after.match(/@media \(max-width: 699px\) \{[\s\S]*?\n\}/)?.[0] ?? "";
  assert.match(phone, /\.wiz-builder \.wiz-toggle\.on \{ background: transparent; border-color: transparent; \}/);
  assert.match(phone, /\.wiz-builder \.wiz-toggle\.on::before \{ background: var\(--zella-live\); \}/);
});
