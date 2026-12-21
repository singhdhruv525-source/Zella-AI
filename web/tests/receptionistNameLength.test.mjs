// CodeAnt on #837 (sql/zella_receptionist_save_rules.sql ~54): the edge cut the receptionist's name to 80 characters
// before the database's check, so a longer name was saved cut short instead of refused (RECEPTIONIST_NAME_INVALID).
// The edge now passes it whole (capped far above the rule), and the screen says so before saving.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");

test("a receptionist name over 80 characters is refused, never cut short", () => {
  const edge = read("../supabase/functions/owner-provision-business/index.ts");
  assert.doesNotMatch(edge, /agent_name: text\(input\.name, 80\)/);
  assert.match(edge, /agent_name: text\(input\.name, 500\) \|\| "AI Receptionist"/);
  // the check is setup's and the live edit screen's alike (wizard/stepSaves.js receptionistProblem)
  const w = read("../src/CreateBusinessWizard.jsx");
  const branch = w.slice(w.indexOf('if (key === "receptionist") {'));
  assert.match(branch, /const receptionistIssue = receptionistProblem\(setup\.receptionist\);\n\s+if \(receptionistIssue\) return receptionistIssue;/);
  assert.match(read("../src/wizard/stepSaves.js"), /String\(r\.name \?\? ""\)\.trim\(\)\.length > 80\) return "Give the AI receptionist a name of up to 80 characters\.";/);
  // the live edit screen checks its section's own fields with the same check (business/liveEdit.js sectionProblem, whose
  // identity case is tested in liveEdit.test.mjs)
  assert.match(read("../src/business/LiveSectionEdit.jsx"), /sectionProblem\(section, draft, loaded\.config\)/);
  assert.match(read("../src/business/liveEdit.js"), /return receptionistProblem\(\{ name: "", faqs: \[\], escalation: \{ transferTo: \{ phone: "" \} \}, \.\.\.own \}\);/);
});
