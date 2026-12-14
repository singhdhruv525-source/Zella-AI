// Create a business, step 1 (owner-approved mock-up, 14 Dec 2026): the United States only at launch (BIZ-8), so the
// country, time zone and state offer only US choices. A value saved before (another zone, a state written out) stays
// offered, so opening an older business never blanks or changes what it holds.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { usTimeZones, usStates, usCountries } from "../src/wizard/usPlaces.js";

test("time zones are the US ones, in order east to west, with plain names", () => {
  const zones = usTimeZones("");
  assert.deepEqual(zones.map((z) => z.zone), [
    "America/New_York", "America/Chicago", "America/Denver", "America/Phoenix",
    "America/Los_Angeles", "America/Anchorage", "America/Adak", "Pacific/Honolulu",
  ]);
  // CodeAnt on #829: the western Aleutians keep their own zone (Hawaii time with daylight saving)
  assert.equal(zones.find((z) => z.zone === "America/Adak").label, "Hawaii-Aleutian (Adak, Alaska)");
  assert.equal(zones[0].label, "Eastern (New York)");
  assert.equal(zones[3].label, "Mountain, no daylight saving (Arizona)");
});

test("a time zone saved before that isn't in the list stays offered, first, by its own name", () => {
  const zones = usTimeZones("America/Indiana/Indianapolis");
  assert.equal(zones[0].zone, "America/Indiana/Indianapolis");
  assert.equal(zones[0].label, "America/Indiana/Indianapolis (saved before)");
  assert.equal(usTimeZones("America/Chicago").length, usTimeZones("").length, "a listed zone is not added twice");
});

test("states are the 50 states and DC by two letter code; an older written value stays offered", () => {
  const states = usStates("");
  assert.equal(states.length, 51);
  assert.deepEqual(states.find((s) => s.code === "NY"), { code: "NY", name: "New York" });
  assert.ok(states.some((s) => s.code === "DC"));
  assert.equal(usStates("New York")[0].code, "New York", "free text saved before is kept");
  assert.equal(usStates("ny").length, 51, "a code in any case matches its state");
});

test("country is the United States; another country saved before stays offered", () => {
  assert.deepEqual(usCountries("US"), [["US", "United States"]]);
  assert.deepEqual(usCountries(""), [["US", "United States"]]);
  assert.deepEqual(usCountries("CA"), [["US", "United States"], ["CA", "CA (saved before)"]]);
});

test("step 1 follows the mock-up: its rows, order and hints", () => {
  const src = readFileSync(new URL("../src/wizard/BusinessStep.jsx", import.meta.url), "utf8");
  const rows = [
    ['"Business name"', '"As callers know it"'],
    ['"Industry"', '"Only launched industries are offered. A pilot industry needs a chosen pilot business."'],
    ['"Legal name"', '"Optional"'],
    ['"Country and time zone"', '"The United States only at launch"'],
    ['"Business phone and email"', '"Where the business can be reached; not the Zella Voice number"'],
    ['"Website"', '"Optional"'],
    ['"Address"', '"Street, city, state and ZIP code"'],
  ];
  let at = 0;
  for (const [label, hint] of rows) {
    const i = src.indexOf(`label=${label}`, at);
    assert.ok(i > at - 1 && i >= 0, `row ${label} in order`);
    // a hint is either written on its row or, for Industry, chosen just above it (it changes once setup is finished)
    assert.ok(src.slice(i, i + 400).includes(hint) || (label === '"Industry"' && src.slice(0, i).includes(hint)), `row ${label} has its hint`);
    at = i + 1;
  }
  assert.ok(!src.includes("TimeZoneSelect"), "no worldwide time zone search");
});

test("the setup page is one card: steps, the step's heading, its form and the footer inside it", () => {
  const src = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(src, /Step \{step \+ 1\} of \{STEPS\.length\}/);
  assert.match(src, /Nothing is saved until you continue\./);
  assert.match(src, />\s*Cancel\s*</, "step 1 of a new business offers Cancel, not a hidden Back");
  const css = readFileSync(new URL("../src/CreateBusinessWizard.css", import.meta.url), "utf8");
  assert.match(css, /\.wiz-builder \.wiz-footer \{[^}]*position: static/, "the footer sits at the card's foot, not over the form");
});
