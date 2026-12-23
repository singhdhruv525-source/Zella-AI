// The signup's hours card is Create Business's day by day picker (owner, 22 Dec 2026: "Use the day picker", D-351), so
// the setting up after approval saves real opening times (sql/zella_signup_provision.sql zella_signup_setup_inputs).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { TEACH, cleanContent, contentEmpty, emptyContent, teachSummary, weekProblem } from "../src/signup/signupModel.js";

const hours = TEACH.find((t) => t.key === "hours");
const open = (o, c, extra = []) => ({ closed: false, open: o, close: c, extra });
const week = (over) => ({ ...emptyContent(hours).days, ...over });

test("the hours card holds a week in the wizard's shape", () => {
  assert.equal(hours.kind, "days");
  assert.deepEqual(Object.keys(emptyContent(hours).days), ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]);
  assert.deepEqual(emptyContent(hours).days.mon, { closed: false, open: "", close: "", extra: [] });
});

test("only real times count, cleaned the way the wizard keeps them", () => {
  const c = cleanContent(hours, { days: week({ mon: open("08:00:00", "18:00"), sat: { closed: true, open: "09:00" }, wed: open("08:00", "12:00", [{ open: "13:00", close: "18:00" }]) }) });
  assert.deepEqual(c.days.mon, open("08:00", "18:00"));
  assert.deepEqual(c.days.sat, { closed: true, open: "", close: "", extra: [] });
  assert.deepEqual(c.days.wed.extra, [{ open: "13:00", close: "18:00" }]);
  assert.equal("items" in c, false);
});

test("the card can't be confirmed without real opening times", () => {
  assert.equal(contentEmpty(hours, emptyContent(hours)), true);
  assert.equal(weekProblem(emptyContent(hours).days), "Enter the opening hours for at least one day.");
  assert.match(weekProblem(week({ mon: open("18:00", "08:00") })), /Monday: the closing time must be after the opening time/);
  assert.match(weekProblem(week({ mon: open("09:00", "12:00", [{ open: "11:00", close: "14:00" }]) })), /Monday: the hours overlap/);
  assert.equal(weekProblem(week({ mon: open("08:00", "18:00") })), "");
  assert.equal(contentEmpty(hours, { days: week({ mon: open("08:00", "18:00") }) }), false);
});

test("Review says how many days the business is open", () => {
  const days = week({ mon: open("08:00", "18:00"), tue: open("08:00", "18:00") });
  assert.equal(teachSummary(hours, { days }), "Open 2 days a week");
  assert.equal(teachSummary(hours, { days: week({ mon: open("08:00", "18:00") }) }), "Open 1 day a week");
  assert.equal(teachSummary(hours, emptyContent(hours)), "None yet");
});

test("the business's card and the team's form both use Create Business's day picker", () => {
  const picker = readFileSync(new URL("../src/signup/HoursDays.jsx", import.meta.url), "utf8");
  assert.match(picker, /import \{ DayRow \} from "\.\.\/wizard\/OperationsStep"/);
  assert.match(readFileSync(new URL("../src/wizard/OperationsStep.jsx", import.meta.url), "utf8"), /export function DayRow\(/);
  const card = readFileSync(new URL("../src/signup/SignupTeach.jsx", import.meta.url), "utf8");
  assert.match(card, /<HoursDays value=\{content\.days\}/);
  assert.match(card, /days && \(empty \|\| hoursProblem\)/);
  const team = readFileSync(new URL("../src/admin/signups/SignupSteps.jsx", import.meta.url), "utf8");
  assert.match(team, /if \(key === "hours"\) return <HoursForm/);
  assert.match(team, /<HoursDays value=\{days\} onChange=\{setDays\} \/>/);
});
