// Create a business, the team step (owner approved mock-up create-team, 15 Dec 2026; D-308): the screen gives the
// database's answer first (sql/zella_team_save_rules.sql), uses the industry's own words, and marks new and changed
// people honestly. The built screen follows the mock-up's kit parts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { NAME_MAX, ROLE_MAX, hasProblem, initials, lowerWord, personProblems, phoneShown, rowState, staffWords } from "../src/wizard/teamStep.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("the industry's word keeps a word written in capitals", () => {
  assert.equal(lowerWord("HVAC Technician"), "HVAC technician");
  assert.equal(lowerWord("Stylist"), "stylist");
  assert.deepEqual(staffWords("Attorney", "Attorneys"), { one: "Attorney", many: "Attorneys", oneLower: "attorney", manyLower: "attorneys" });
});

test("a person's problems match the database rule, field by field", () => {
  const ok = { name: "Maria Lopez", title: "Senior stylist", phone: "+15125550142", email: "maria@example.com" };
  assert.equal(hasProblem(personProblems(ok)), false);
  assert.equal(hasProblem(personProblems({ name: "Sam Patel", title: "", phone: "", email: "" })), false, "role, phone and email are optional");
  assert.match(personProblems({ ...ok, name: "  " }).name, /Enter the person's name/);
  assert.match(personProblems({ ...ok, name: "n".repeat(121) }).name, /up to 120 characters/);
  assert.equal(personProblems({ ...ok, name: "n".repeat(120) }).name, "");
  assert.match(personProblems({ ...ok, title: "r".repeat(81) }).title, /up to 80 characters/);
  assert.notEqual(personProblems({ ...ok, phone: "?4165550199" }).phone, "", "a Canadian number");
  assert.notEqual(personProblems({ ...ok, phone: "+19005550100" }).phone, "", "a premium number");
  assert.notEqual(personProblems({ ...ok, email: "not-an-email" }).email, "");
  assert.equal(personProblems({ ...ok, phone: "+442071234567" }, "+442071234567").phone, "", "a phone saved before the rule is kept while unchanged");
});

test("new and changed people are marked until they are saved", () => {
  const saved = [{ id: "a", name: "Maria Lopez", title: "", phone: "", email: "" }];
  assert.equal(rowState({ id: "", name: "Sam" }, saved), "new");
  assert.equal(rowState({ id: "a", name: "Maria Lopez", title: "", phone: "", email: "" }, saved), "");
  assert.equal(rowState({ id: "a", name: "Maria Lopez", title: "Colorist", phone: "", email: "" }, saved), "changed");
  assert.equal(rowState({ id: "b", name: "Jordan" }, null), "new");
});

test("phones show the US way without a dash, and initials come from the name", () => {
  assert.equal(phoneShown("+15125550142"), "(512) 555 0142");
  assert.equal(phoneShown(""), "");
  assert.equal(initials("Maria  Lopez"), "ML");
  assert.equal(initials(""), "?");
});

test("the step is built from the kit parts of the approved mock-up, with no old wizard styles", () => {
  const s = src("wizard/TeamStep.jsx");
  for (const part of ["@/components/ui/item", "@/components/ui/avatar", "@/components/ui/empty", "@/components/ui/sheet",
    "@/components/ui/alert-dialog", "@/components/ui/input-group", "@/components/ui/dropdown-menu", "@/components/ui/card"]) {
    assert.ok(s.includes(part), part);
  }
  const team = s.slice(0, s.indexOf("export function DailyReportStep"));
  assert.doesNotMatch(team, /wiz-|owner-field|owner-form-grid|owner-secondary-button/);
  assert.doesNotMatch(team, /[–—]/, "no dashes in screen text");
});

test("a refused person is marked from the save's answer, and the save sends the whole list", () => {
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /setup_save_team", \{ businessId, team: setup\.team \}/, "the edge function leaves out unnamed rows and maps places");
  // the code that reads the refused person's place, not just the word (a comment could hold it; CodeAnt on #840)
  assert.match(src("wizard/api.js"), /if \(Number\.isInteger\(body\?\.member\)\) member = body\.member;/);
  assert.match(src("wizard/api.js"), /throw Object\.assign\(new Error\(message\), \{[^}]*\bmember\b[^}]*\}\)/);
});

// the limits count characters as the database does (PostgreSQL length), not UTF-16 code units (CodeAnt on #840):
// a name or role at the limit made of emoji (two code units each) is accepted, one character over is refused
test("a name and role at the limit in emoji are accepted; one character more is refused", () => {
  const name = "😀".repeat(NAME_MAX), title = "😀".repeat(ROLE_MAX);
  assert.equal(personProblems({ name, title }).name, "");
  assert.equal(personProblems({ name, title }).title, "");
  assert.notEqual(personProblems({ name: name + "😀", title }).name, "");
  assert.notEqual(personProblems({ name, title: title + "😀" }).title, "");
});

// a name starting with an emoji (or any character outside the basic plane) keeps the whole character, never half of it
test("initials keep a whole emoji or other wide character", () => {
  assert.equal(initials("😀 Lopez"), "😀L");
  assert.equal(initials("𝒜da Lopez"), "𝒜L");
});
