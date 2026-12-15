// Create a business, step 3 (owner, 14 Dec 2026: "i like the second one", the approved mock-ups create-phone-new and
// create-phone-forward): label-left rows in the mock-up's order and words; the settings the mock-up leaves out stay,
// closed under More settings, so nothing that works today is lost.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const step = () => read("../src/wizard/IntegrationsStep.jsx");

test("the rows follow the mock-up, in order", () => {
  const s = step();
  // step 3 in parts (D-302): the calendar and the other settings moved to Connections (tests/step3Parts.test.mjs)
  const order = ['label="Phone setup"', 'label="Their number"', "<NumberOrderPanel", 'label="Fallback number"', "export function ConnectionsStep"];
  let at = -1;
  for (const w of order) { const i = s.indexOf(w); assert.ok(i > at, `${w} after the row before it`); at = i; }
  assert.match(s, /"Every business gets its own Zella Voice number, never shared"/);
  assert.match(s, /\["new_number", "New Zella Voice number", "Customers call a new number"\]/);
  assert.match(s, /\["call_forwarding", "Call forwarding", "They keep their number and forward calls to a Zella Voice number"\]/);
  assert.match(s, /"Where calls go when the AI receptionist can't take them\. A line a person answers, not the number that forwards to Zella Voice\."/);
});

test("pick and status are their own rows, with the mock-up's names for each way", () => {
  const p = read("../src/wizard/NumberOrderPanel.jsx");
  assert.match(p, /forwarding \? "Zella Voice number to forward to" : "Pick a number"/);
  assert.match(p, /"Free numbers at Telnyx that take calls and texts\. Nothing is bought until a second Zella Voice owner approves\."/);
  assert.match(p, /forwarding \? "Forwarding" : "Number status"/);
  assert.match(p, /forwarding \? "Go live waits until a test call proves it works" : "Each step is recorded with who did it"/);
});

test("the other settings are kept, on Connections (step 3 in parts, D-302)", () => {
  const s = step();
  const conn = s.slice(s.indexOf("export function ConnectionsStep"));
  // one transfer number, step 4's (owner, 14 Dec 2026): step 3 no longer asks for one
  assert.doesNotMatch(s, /label="Call transfer number"/);
  for (const w of ['label="Mailbox the business uses"', 'label="Business email address"', 'label="Lead sources"', 'label="Spam protection"', "{spam}"]) {
    assert.ok(conn.includes(w), `${w} on Connections`);
  }
  assert.match(read("../src/CreateBusinessWizard.jsx"), /spam=\{<SpamSection [^>]*bare \/>\}/);
});

test("the step's purpose line is the mock-up's", () => {
  assert.match(read("../src/CreateBusinessWizard.jsx"), /integrations: "The number callers reach the AI receptionist on, and where calls go when it can't take them\."/);
});

test("keeping their number still buys a Zella Voice number for the business (owner, 14 Dec 2026)", () => {
  // forwarding goes to the business's own bought number: the same pick, ask and second owner approval as a new number
  const s = step();
  assert.match(s, /<NumberOrderPanel businessId=\{businessId\} areaCode=\{value\.phone\.areaCode\} forwarding=\{forwarding\} rows/);
  assert.doesNotMatch(read("../src/wizard/NumberOrderPanel.jsx").slice(0, 400000), /if \(forwarding\) return null/);
});

test("the switched off note has no internal setting name, and the chosen card is outlined", () => {
  assert.doesNotMatch(read("../src/admin/numberOrders.js"), /return "[^"]*number_orders_enabled/);
  // coral: what is selected (owner, 14 Dec 2026: "Keep zella voice pallet")
  assert.match(read("../src/CreateBusinessWizard.css"), /\.wiz-builder \.wiz-choice\.selected \{ border: 2px solid var\(--zella-live\)/);
});

// CodeAnt (IntegrationsStep ~4-5, ~123): no unused imports, and the switch's words follow it: off says off
test("the spam switch's words follow the switch, and nothing unused is imported", () => {
  const s = step();
  assert.doesNotMatch(s, /<strong>Spam protection on<\/strong>/);
  assert.match(s, /function BareSpam\(\{ aside, enabled, children \}\)/);
  assert.match(s, /<strong>\{enabled \? "Spam protection on" : "Spam protection off"\}<\/strong>/);
  assert.match(s, /<Wrap\s+title="Spam protection"\s+description="On by default[^"]*"\s+aside=\{<Toggle [^\n]*\/>\}\s+enabled=\{value\.enabled\}\s+>/);
  for (const name of ["Icon", "ConnectionRow"]) {
    const used = s.split("\n").filter((l) => !l.startsWith("import ")).some((l) => new RegExp(`\\b${name}\\b`).test(l));
    assert.ok(used || !new RegExp(`import[^;]*\\b${name}\\b`).test(s), `${name} is imported but not used`);
  }
});
