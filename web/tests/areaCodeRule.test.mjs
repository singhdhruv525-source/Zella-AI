// CodeAnt nitpick on #837 (IntegrationsStep ~65): the area code box took any 3 digits, but the save refuses one that starts
// with 0 or 1 (sql/zella_setup_parts.sql AREA_CODE_INVALID), so the Phone number step's save failed. The screen refuses
// it first, in the server's own words.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { areaCodeProblem } from "../src/wizard/usPhone.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("an area code is empty or 3 digits starting 2 to 9, in the server's words", () => {
  for (const ok of ["", "415", "212", "999"]) assert.equal(areaCodeProblem(ok), "");
  for (const bad of ["015", "123", "41", "4a5"]) assert.equal(areaCodeProblem(bad), "Enter a 3 digit US area code, or leave it empty.");
  const saves = readFileSync(new URL("../supabase/functions/owner-provision-business/setup_saves.ts", import.meta.url), "utf8");
  assert.match(saves, /AREA_CODE_INVALID: \["Enter a 3 digit US area code, or leave it empty\. Nothing was saved\."/);
});

test("the Phone number step and the number panel refuse it before saving or searching", () => {
  assert.match(src("CreateBusinessWizard.jsx"), /if \(areaCodeProblem\(setup\.integrations\.phone\.areaCode\)\) return `Area code: \$\{areaCodeProblem\(setup\.integrations\.phone\.areaCode\)\}`;/);
  const panel = src("wizard/NumberOrderPanel.jsx");
  assert.equal((panel.match(/disabled=\{area\.length !== 3 \|\| Boolean\(areaCodeProblem\(area\)\) \|\| searching === "Searching…"\}/g) ?? []).length, 2);
  assert.equal((panel.match(/\{area\.length === 3 && areaCodeProblem\(area\) && <p className="op-error" role="alert">\{areaCodeProblem\(area\)\}<\/p>\}/g) ?? []).length, 2);
});
