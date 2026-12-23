// Create a business, the team step (owner approved mock-up create-team, 15 Dec 2026; D-308): the screen gives the
// database's answer first (sql/zella_team_save_rules.sql), uses the industry's own words, and marks new and changed
// people honestly. The built screen follows the mock-up's kit parts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { KNOWN_LIMIT, NAME_MAX, ROLE_MAX, finishPerson, hasProblem, initials, knownIds, lowerWord, staffPhoneProblem, personProblems, phoneShown, rowState, staffWords } from "../src/wizard/teamStep.js";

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
  assert.equal(personProblems({ ...ok, phone: "+442071234567" }, { ...ok, phone: "+442071234567" }).phone, "", "a phone saved before the rule is kept while unchanged");
});

test("new and changed people are marked until they are saved", () => {
  const saved = [{ id: "a", name: "Maria Lopez", title: "", phone: "", email: "" }];
  assert.equal(rowState({ id: "", name: "Sam" }, saved), "new");
  assert.equal(rowState({ id: "a", name: "Maria Lopez", title: "", phone: "", email: "" }, saved), "");
  assert.equal(rowState({ id: "a", name: "Maria Lopez", title: "Colorist", phone: "", email: "" }, saved), "changed");
  assert.equal(rowState({ id: "b", name: "Jordan" }, null), "new");
  // the same exact comparison as the save (finishPerson keeps a field exactly as saved, else tidies it): a value that
  // differs only by spaces or case is saved changed, so the row says changed (CodeAnt on #840)
  assert.equal(rowState({ id: "a", name: "Maria Lopez ", title: "", phone: "", email: "" }, saved), "changed");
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
  assert.match(w, /setup_save_team", \{ businessId, team: setup\.team, known: knownIds\(saved\?\.team\) \}/, "the edge function leaves out unnamed rows and maps places");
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

// a person saved before the rule keeps their name, role and email while they aren't changed, as the database does
// (zella_staff_member_rules checks a field only when it is new or changed; CodeAnt on #840): the screen never blocks a
// save over a value the database would keep, and checks a changed one
test("a name, role or email saved before the rule is kept while unchanged; a changed one is checked", () => {
  const was = { id: "a", name: "n".repeat(150), title: "r".repeat(90), phone: "+442071234567", email: "Not An Email" };
  const same = personProblems({ ...was }, was);
  assert.equal(hasProblem(same), false, JSON.stringify(same));
  assert.match(personProblems({ ...was, name: "n".repeat(151) }, was).name, /up to 120 characters/);
  assert.match(personProblems({ ...was, title: "r".repeat(91) }, was).title, /up to 80 characters/);
  assert.notEqual(personProblems({ ...was, email: "still not an email" }, was).email, "");
  assert.notEqual(personProblems({ ...was, phone: "+442071234568" }, was).phone, "", "a changed phone is checked");
  assert.match(personProblems({ ...was, name: "" }, { ...was, name: "" }).name, /Enter the person's name/, "a name is always needed");
  // a new person (nothing saved) is checked in full
  assert.notEqual(personProblems({ ...was, id: "" }, null).name, "");
});

test("Keep changes leaves a field saved before exactly as saved, and tidies only what changed", () => {
  const was = { id: "a", name: " Maria Lopez ", title: "Colorist ", phone: "", email: "Maria@Example.com" };
  assert.deepEqual(finishPerson({ name: " Maria Lopez ", title: "Colorist ", phone: "", email: "Maria@Example.com" }, was),
    { name: " Maria Lopez ", title: "Colorist ", phone: "", email: "Maria@Example.com" });
  assert.deepEqual(finishPerson({ name: " Maria Lo ", title: "Senior ", phone: "", email: " New@Example.com " }, was),
    { name: "Maria Lo", title: "Senior", phone: "", email: "new@example.com" });
  assert.deepEqual(finishPerson({ name: " Sam ", title: "", phone: "", email: " Sam@X.com" }, null), { name: "Sam", title: "", phone: "", email: "sam@x.com" });
});

test("the save check and the person form compare with that person's saved details", () => {
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /const was = \(saved\?\.team \?\? \[\]\)\.find\(\(s\) => m\.id && s\.id === m\.id\) \?\? null;\s*const problems = personProblems\(m, was\);/);
  const t = src("wizard/TeamStep.jsx");
  assert.match(t, /const problems = personProblems\(draft, was\);/);
  assert.match(t, /onDone\(finishPerson\(draft, was\)\)/);
  assert.match(t, /usPhoneValue\(e\.target\.value, kept\)/);
});

// while the team save is on its way the list can't change (as the Locations step: LocationsStep saving), so the reload
// after the save never replaces an edit made meanwhile (CodeAnt on #840)
test("while the team saves, adding, editing and removing people wait for it", () => {
  assert.match(src("CreateBusinessWizard.jsx"), /<TeamStep value=\{setup\.team\}[^>]*\bsaving=\{saving\}/);
  const t = src("wizard/TeamStep.jsx");
  const team = t.slice(0, t.indexOf("export function DailyReportStep"));
  assert.match(team, /export function TeamStep\(\{[^}]*\bsaving = false\b[^}]*\}\)/);
  assert.match(team, /const add = \(\) => \{ if \(!full && !saving\)/);
  assert.match(team, /const edit = \(i\) => \{\s*if \(saving\) return;/);
  assert.match(team, /disabled=\{full \|\| saving\} onClick=\{add\}/, "the Add button");
  assert.match(team, /<NothingYet words=\{words\} onAdd=\{add\} saving=\{saving\} \/>/);
  assert.match(team, /<Button type="button" variant="outline" disabled=\{saving\} onClick=\{onAdd\}>/, "the empty state's Add button");
  assert.match(team, /<Button type="button" variant="ghost" size="icon" disabled=\{saving\} aria-label=\{`Actions for \$\{name\}`\}>/, "each person's menu");
  // the person form, if open: every field and Keep changes wait, with the wizard's own saving words
  for (const id of ["team-name", "team-title", "team-phone", "team-email"]) assert.match(team, new RegExp(`id="${id}"[^>]*disabled=\\{saving\\}`), id);
  assert.match(team, /<Button type="submit" disabled=\{saving\}>\{saving \? "Saving…" : adding \? "Add to the list" : "Keep changes"\}<\/Button>/);
  assert.match(team, /<AlertDialogAction variant="destructive" disabled=\{saving\}/, "Remove");
  assert.match(team, /if \(saving\) return;\s*onDone\(finishPerson\(draft, was\)\)/);
});

// CodeAnt on #840 (4934469599): the save switches off only members this screen loaded, so one added in the CRM since stays
test("the team save sends the ids of the saved members the screen loaded, and only real ids", () => {
  const A = "c7d00000-0000-4000-8000-0000000000a1", B = "c7d00000-0000-4000-8000-0000000000a2";
  assert.deepEqual(knownIds([{ id: A, name: "Ann" }, { id: "", name: "New" }, { id: "x" }, { id: A }, { id: B }]), [A, B]);
  assert.deepEqual(knownIds(null), []);
  assert.deepEqual(knownIds(undefined), []);
  // every active member the screen loaded, not only the first 50 (CodeAnt on #840): a business can have more than 50
  // active members (added in the CRM), and one past the 50th that the admin removes must be switched off too
  const sixty = Array.from({ length: 60 }, (_, i) => `c7d00000-0000-4000-8000-${String(i).padStart(12, "0")}`);
  assert.deepEqual(knownIds(sixty.map((id) => ({ id }))), sixty);
  assert.equal(KNOWN_LIMIT, 1000);
});

// the setup read loads at most KNOWN_LIMIT active members; past it the screen says so and saves nothing, rather than
// show part of the team as all of it (CodeAnt on #840)
test("a team larger than the screen can load is said in words, and the save waits for the CRM", () => {
  const data = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(data, /setup\.teamMore = data\.teamMore === true;/);
  const w = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(w, /if \(setup\.teamMore\) return `This business has more than \$\{KNOWN_LIMIT\} active team members\. This screen can't show them all, so manage the team in the CRM\.`;/);
  const team = readFileSync(new URL("../src/wizard/TeamStep.jsx", import.meta.url), "utf8");
  assert.match(team, /\{more && <span role="status"/);
});

// CodeAnt on #840 (BusinessTeam.jsx:76): the CRM's team page checks a phone by the same US rule as the wizard (the
// database's STAFF_PHONE_NOT_US), before saving and in words; an unchanged phone saved before the rule is kept
test("the CRM team page refuses a Canadian phone before saving, as the wizard does", () => {
  assert.match(staffPhoneProblem("+14165550199"), /Canada/, "a 416 number is refused in words");
  assert.match(staffPhoneProblem("+14165550199", "+15125550142"), /Canada/, "a change to a 416 number too");
  assert.equal(staffPhoneProblem("+15125550142"), "", "a US number passes");
  assert.equal(staffPhoneProblem(""), "", "no phone is fine");
  assert.equal(staffPhoneProblem("+442071234567", "+442071234567"), "", "an unchanged saved non US phone is kept");
  assert.notEqual(staffPhoneProblem("+442071234567"), "", "a new non US phone is refused");
  assert.notEqual(staffPhoneProblem("?512 55"), "", "a half typed number is refused");
  const crm = src("BusinessTeam.jsx");
  assert.match(crm, /import \{[^}]*\bstaffPhoneProblem\b[^}]*\} from "\.\/wizard\/teamStep\.js"/);
  assert.match(crm, /const phoneProblem = staffPhoneProblem\(form\.phone, member\?\.phone \?\? ""\);\s*if \(phoneProblem\) return setError\(`Phone: \$\{phoneProblem\}`\);/);
  assert.doesNotMatch(crm, /validatePhone/, "the any country check is gone from the team page");
});

// CodeAnt on #840 (TeamStep.jsx:98): a long name without spaces wraps in the sheet's title, never overflows it
test("team sheet title wraps a long name", async () => {
  const { readFileSync } = await import("node:fs");
  const step = readFileSync(new URL("../src/wizard/TeamStep.jsx", import.meta.url), "utf8");
  assert.match(step, /<SheetTitle className="tw:min-w-0 tw:break-words tw:\[overflow-wrap:anywhere\]">\{title\}<\/SheetTitle>/);
});
