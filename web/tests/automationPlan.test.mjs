// Create a business, the automations step by the business's plan (owner approved mock-up create-automations, 15 Dec
// 2026; D-311): the database's answer decides what can be switched on; the step shows packs with the plan's words and
// prices, never offers what the plan doesn't include, and the save sends it switched off.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { allowed, dollars, packHint, packOf, packTag, packWords, recordingState, recordingTag, recordingWords, summary, withinPlan } from "../src/wizard/automationPlan.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
// Core, as production's price list v11 has it (read only, 15 Dec 2026)
const CORE = {
  plan: { tier: "core", name: "Core", priceCents: 23900, interval: "monthly", automationRuns: 1000 },
  packs: [
    { code: "essentials", name: "Essentials", included: true, availability: "included", priceCents: null },
    { code: "follow_up_plus", name: "Follow-up Plus", included: false, availability: "add_on", priceCents: 1900 },
    { code: "win_back_recall", name: "Win-back and recall", included: false, availability: "add_on", priceCents: 2900 },
    { code: "ai_call_back", name: "AI call-back", included: false, availability: "not_available", priceCents: null },
  ],
  automations: { appointment_reminder: "essentials", new_lead_callback: "ai_call_back", lead_reactivation: "win_back_recall",
    quote_follow_up: "not_listed", "Rebooking reminder": "follow_up_plus", "Emergency intake": null },
  recordings: { availability: "price", priceCents: 1900, retentionDays: null, added: false },
};

test("what the plan includes: Essentials and the business's own always, a pack as the database says, unlisted never", () => {
  assert.equal(allowed(CORE, "appointment_reminder"), true);
  assert.equal(allowed(CORE, "Emergency intake"), true, "the business's own industry automation, every plan");
  assert.equal(allowed(CORE, "a rule the answer doesn't name"), true);
  assert.equal(allowed(CORE, "new_lead_callback"), false);
  assert.equal(allowed(CORE, "Rebooking reminder"), false);
  assert.equal(allowed(CORE, "quote_follow_up"), false);
  assert.equal(packOf(CORE, "quote_follow_up"), "not_listed");
  assert.equal(allowed({ plan: null, packs: [], automations: { lead_reactivation: "win_back_recall" } }, "lead_reactivation"), false, "no plan: no paid pack");
});

test("packs and recordings in the plan's words and prices, the US way", () => {
  assert.equal(dollars(23900), "$239");
  assert.deepEqual(packTag(CORE.packs[1], "Core"), { tone: "neutral", text: "$19 a month on Core" });
  assert.deepEqual(packTag(CORE.packs[0], "Core"), { tone: "success", text: "Included in Core" });
  assert.deepEqual(packTag(CORE.packs[3], "Core"), { tone: "neutral", text: "Apex and Custom only" });
  assert.match(packHint(CORE.packs[1], "Core"), /^Not in Core\. Add the Follow-up Plus pack on the Add ons step, or choose a plan that includes it, to switch these on\.$/);
  assert.deepEqual(recordingTag(CORE.recordings, "Core"), { tone: "neutral", text: "$19 a month on Core" });
  assert.deepEqual(recordingTag({ availability: "included", retentionDays: 30 }, "Nova"), { tone: "success", text: "Included in Nova, kept 30 days" });
});

test("an automation's choices in plain words, from the CRM's own option list", () => {
  assert.equal(summary("appointment_reminder", { hours_before: [24, 2] }), "Remind them 1 day before and 2 hours before.");
  assert.equal(summary("no_show_follow_up", { minutes_after: 15, channel: "sms" }), "Reach out after 15 minutes. Reach out by text.");
  assert.equal(summary("no_show_follow_up", { minutes_after: 15, channel: "call" }), "Reach out after 15 minutes. Reach out by AI call.", "AI stays in capitals");
  assert.equal(summary("missed_call_follow_up", { minutes_after: 5, max_attempts: 2, fallback_sms: true }),
    "Call back after 5 minutes. Try up to 2 tries. If they don't answer, send a text message.");
});

test("the save sends what the plan doesn't include switched off", () => {
  const out = withinPlan(CORE, { appointment_reminder: { enabled: true }, new_lead_callback: { enabled: true } },
    [{ name: "Rebooking reminder", enabled: true }, { name: "Emergency intake", enabled: true }]);
  assert.deepEqual([out.automations.appointment_reminder.enabled, out.automations.new_lead_callback.enabled], [true, false]);
  assert.deepEqual(out.industryRules.map((r) => r.enabled), [false, true]);
});

test("the step is the approved mock-up's kit parts, asks the database, and keeps no old wizard styles", () => {
  const s = src("wizard/AutomationsStep.jsx");
  for (const part of ["@/components/ui/item", "@/components/ui/switch", "@/components/ui/sheet", "@/components/ui/card", "@/components/ui/native-select", "@/components/ui/alert"]) {
    assert.ok(s.includes(part), part);
  }
  assert.match(s, /callOwnerFunction\("setup_automation_plan", \{ businessId \}\)/);
  assert.doesNotMatch(s, /wiz-|owner-field|<AutoSelect|<Toggle/);
  assert.match(s, /<Switch checked=\{row\.enabled && !locked\} disabled=\{locked\}/, "a switch the plan doesn't include is off and can't be turned on");
  assert.match(s, /Open recording policy/);
  assert.match(src("CreateBusinessWizard.jsx"), /const planned = withinPlan\(automationPlan\.current, setup\.automations, setup\.industryRules\);/);
});

// CodeAnt on #846 (automationPlan.js:24, automation_plan.ts:30): an answer that doesn't map the automations proves nothing
// about a paid kind; only the Essentials kinds can be switched on then. The database's no plan answer maps them.
test("an answer without the automations map offers only the Essentials kinds", () => {
  for (const info of [{ plan: null }, { plan: null, packs: [] }, { plan: { name: "Core" }, automations: null }]) {
    assert.equal(allowed(info, "appointment_reminder"), true);
    assert.equal(allowed(info, "missed_call_follow_up"), true);
    for (const k of ["lead_reactivation", "new_lead_callback", "quote_follow_up", "Rebooking reminder", "Emergency intake"]) assert.equal(allowed(info, k), false, k);
  }
  const noPlan = { plan: null, packs: [{ code: "essentials", name: "Essentials", included: true }, { code: "win_back_recall", name: "Win-back and recall", included: false }],
    automations: { appointment_reminder: "essentials", lead_reactivation: "win_back_recall", "Emergency intake": null } };
  assert.deepEqual(["appointment_reminder", "lead_reactivation", "Emergency intake"].map((k) => allowed(noPlan, k)), [true, false, true]);
  // with no plan, a pack has no plan name or price to show: Essentials says every plan, a paid one asks for the plan
  assert.deepEqual(packWords(noPlan.packs[0], null), { tag: { tone: "success", text: "Included in every plan" }, hint: "" });
  assert.deepEqual(packWords(noPlan.packs[1], null), { tag: null, hint: "Choose the plan first, on the Plan and pricing step." });
  assert.deepEqual(packWords(CORE.packs[1], CORE.plan), { tag: packTag(CORE.packs[1], "Core"), hint: packHint(CORE.packs[1], "Core") });
});

// CodeAnt on #846 (automationPlan.js:79): one already running that the plan doesn't include stays on (the database keeps
// it on: a downgrade's effect is a separate decision); one switched on by the industry's defaults only goes off
test("the save keeps an automation already running that the plan doesn't include", () => {
  const out = withinPlan(CORE, { lead_reactivation: { enabled: true, running: true }, new_lead_callback: { enabled: true },
    quote_follow_up: { enabled: false, running: true } }, [{ name: "Rebooking reminder", enabled: true, running: true }, { name: "Rebooking reminder", enabled: true }]);
  assert.deepEqual([out.automations.lead_reactivation.enabled, out.automations.new_lead_callback.enabled, out.automations.quote_follow_up.enabled], [true, false, false]);
  assert.deepEqual(out.industryRules.map((r) => r.enabled), [true, false]);
  // with no answer at all (the read failed), the save sends what was chosen and the database decides
  assert.deepEqual(withinPlan(null, { lead_reactivation: { enabled: true } }, []).automations.lead_reactivation.enabled, true);
});

// CodeAnt on #846 (AutomationsStep.jsx:158): the recordings row says On or Off only as the database answers it
test("recordings say On or Off only as the database answers", () => {
  assert.deepEqual(recordingState({ on: true }), { tone: "success", text: "On" });
  assert.deepEqual(recordingState({ on: false }), { tone: "neutral", text: "Off" });
  assert.deepEqual(recordingState({ availability: "price" }), { tone: "neutral", text: "Set in Recording policy" });
  assert.doesNotMatch(src("wizard/AutomationsStep.jsx"), /<StatusBadge tone="neutral">Off<\/StatusBadge>/);
});

test("the wizard marks what was already running when it loads", () => {
  const s = src("wizard/setupData.js");
  assert.match(s, /running: row\.status !== "disabled"/);
  assert.match(s, /industryRules = \(data\.industryRules \|\| \[\]\)\.map\(\(r\) => \(\{ \.\.\.r, running: r\.enabled === true \}\)\)/);
});

// CodeAnt on #846 (4992285954, 4992289505): the card's words follow the same answer as its On or Off badge, so a missing
// answer never reads as Off
test("the recording card's words agree with its badge: on, off, or not answered", () => {
  assert.match(recordingWords({ on: true }), /^Calls to this business are recorded now\./);
  assert.match(recordingWords({ on: false }), /^Recording is off for this business\./);
  const unknown = recordingWords({ availability: "price" });
  assert.match(unknown, /Recording policy/);
  assert.doesNotMatch(unknown, /is off|stays off|recorded now/);
  assert.equal(recordingWords(null), unknown);
});

// CodeAnt on #846 (4992449302): an empty automations map proves nothing about a paid kind, the same as no map
test("an empty automations map unlocks only Essentials", () => {
  assert.equal(allowed({ automations: {} }, "appointment_reminder"), true);
  assert.equal(allowed({ automations: {} }, "lead_reactivation"), false);
  assert.equal(allowed({ automations: {} , packs: [] }, "waitlist_offer"), false);
});

// CodeAnt on #846 (AutomationsStep.jsx:165): the recording policy opens through the app's own navigation, so the
// wizard's unsaved changes question (addLeaveGuard) asks first; a full page link reloaded and lost the step's edits
test("Open recording policy goes through the app's navigation, never a full page link", () => {
  const s = src("wizard/AutomationsStep.jsx");
  assert.doesNotMatch(s, /href="\/settings\/legal\/policy"/);
  assert.match(s, /import \{ navigate \} from "\.\.\/router";/);
  assert.match(s, /onClick=\{\(\) => navigate\("\/settings\/legal\/policy"\)\}>Open recording policy<\/Button>/);
});
