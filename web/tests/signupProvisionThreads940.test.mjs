// CodeAnt on PR 940 (signup setting up, D-351): the hours card always says why "That's right" is off, the setting up
// card never flashes before there is a job, every step state has its own label, and the day picker keeps the wizard's
// 44px hit area outside the wizard too.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { hoursReason, emptyWeek } from "../src/signup/signupModel.js";
import { stepLabel } from "../src/admin/signups/settingUp.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("an empty or half filled week still gives a reason (thread 5017009622)", () => {
  assert.match(hoursReason(emptyWeek()), /\w/);
  const half = emptyWeek(); half.mon = { closed: false, open: "09:00", close: "", extra: [] };
  assert.match(hoursReason(half), /\w/);
  const full = emptyWeek();
  for (const d of Object.keys(full)) full[d] = d === "sun" ? { closed: true, open: "", close: "", extra: [] } : { closed: false, open: "09:00", close: "17:00", extra: [] };
  assert.equal(hoursReason(full), "");
  const card = src("signup/SignupTeach.jsx");
  assert.doesNotMatch(card, /hoursProblem && !empty/);
  assert.match(card, /hoursReason\(/);
});

test("the setting up card shows nothing until the read answered with a job", () => {
  const card = src("admin/signups/SettingUp.jsx");
  assert.doesNotMatch(card, /Skeleton/);
  assert.match(card, /if \(!loadError && !data\?\.job\) return null;/);
});

test("each step state has its own label: optional is Optional, running is In progress, neither is Later", () => {
  assert.equal(stepLabel("optional"), "Optional");
  assert.equal(stepLabel("running"), "In progress");
  assert.equal(stepLabel("done"), "Done");
  assert.equal(stepLabel("failed"), "Stopped");
  assert.equal(stepLabel("waiting"), "Waiting");
  assert.equal(stepLabel("later"), "Later");
  assert.match(src("admin/signups/SettingUp.jsx"), /stepLabel\(s\.state\)/);
});

test("the day picker keeps the 44px hit area outside the wizard", () => {
  assert.match(src("signup/HoursDays.jsx"), /zv-hours/);
  assert.match(src("styles/components.css"), /:is\(\.wiz, \.ps, \.zv-hours\) :is\(\[data-slot="switch"\]/);
});
