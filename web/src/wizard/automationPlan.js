// Create a business, the automations step by the business's plan (owner approved mock-up create-automations, 15 Dec
// 2026; D-311): the step's pure parts. The database decides what a plan includes (sql/zella_automation_plan_rules.sql);
// `info` is its answer (zella_setup_automation_plan through owner-provision-business setup_automation_plan):
// { plan: { tier, name, priceCents, interval, automationRuns, unlimitedRuns } | null, packs: [{ code, name, included,
// availability, priceCents }], automations: { [kind or name]: pack code | "not_listed" | null }, recordings: {...} }.
// The timing and channel choices are the CRM's own list (automationOptions.js, the one the database accepts).
// Tested in web/tests/automationPlan.test.mjs.
import { AUTOMATION_OPTIONS } from "../automationOptions.js";

// an option's words inside a sentence: lower case, except a word written in capitals ("by AI call")
const inSentence = (t) => String(t).split(" ").map((w) => (w.length > 1 && w === w.toUpperCase() ? w : w.toLowerCase())).join(" ");

// a price in whole dollars the US way: 1900 -> "$19"
export const dollars = (cents) => `$${(Number(cents) / 100).toLocaleString("en-US", { maximumFractionDigits: 2 })}`;

// the pack an automation is in: a pack code, "not_listed" (in no pack: hidden until priced), or null (the business's
// own industry automation or its own rule: every plan). An automation the answer doesn't name is the business's own.
export const packOf = (info, key) => (info?.automations && key in info.automations ? info.automations[key] : null);

// the Essentials kinds (zella_automation_pack): every plan, so they can be switched on whatever the answer says
const ESSENTIALS = new Set(["appointment_reminder", "appointment_confirmation", "no_show_follow_up", "post_appointment_follow_up", "missed_call_follow_up"]);

// whether the plan includes an automation (Essentials and the business's own always; "not_listed" never; a pack as the
// database says). With no plan saved, only Essentials and the business's own (the database maps them then too). An
// answer without the automations map proves nothing about a paid kind, so only Essentials then (CodeAnt on #846).
export function allowed(info, key) {
  // an empty map proves nothing either (CodeAnt on #846)
  if (!info?.automations || typeof info.automations !== "object" || !Object.keys(info.automations).length) return ESSENTIALS.has(key);
  const pack = packOf(info, key);
  if (pack === null || pack === "essentials") return true;
  if (pack === "not_listed") return false;
  return Boolean(info?.packs?.find((p) => p.code === pack)?.included);
}

// a pack's badge in words: included in the plan, a price on this plan, or the plans that have it
export function packTag(pack, planName) {
  if (!pack) return { tone: "neutral", text: "In no plan yet" };
  if (pack.included) return { tone: "success", text: `Included in ${planName}` };
  if (pack.priceCents !== null && pack.priceCents !== undefined) return { tone: "neutral", text: `${dollars(pack.priceCents)} a month on ${planName}` };
  if (pack.code === "ai_call_back") return { tone: "neutral", text: "Apex and Custom only" };
  return { tone: "neutral", text: `Not in ${planName}` };
}

// a pack group's badge and hint: in the plan's words, or with no plan saved, every plan for Essentials and a request to
// choose the plan for the rest (no plan name or price to show yet)
export function packWords(pack, plan) {
  if (plan) return { tag: packTag(pack, plan.name), hint: packHint(pack, plan.name) };
  return pack?.included ? { tag: { tone: "success", text: "Included in every plan" }, hint: "" } : { tag: null, hint: "Choose the plan first, on the Plan and pricing step." };
}

// what a pack the plan doesn't include asks of the admin
export function packHint(pack, planName) {
  if (!pack || pack.included) return "";
  if (pack.priceCents !== null && pack.priceCents !== undefined) {
    return `Not in ${planName}. Add the ${pack.name} pack on the Add ons step, or choose a plan that includes it, to switch these on.`;
  }
  return `Not in ${planName}. Choose a plan that includes it to switch this on.`;
}

// one automation's choices in plain words, from the CRM's own option list: "Remind them 1 day before and 2 hours before."
export function summary(type, settings = {}) {
  const fields = AUTOMATION_OPTIONS[type] ?? [];
  const parts = [];
  for (const f of fields) {
    const v = settings[f.key];
    if (f.kind === "chips") {
      const picked = (Array.isArray(v) ? v : v === undefined || v === null ? [] : [v]).map(Number);
      const labels = f.options.filter(([o]) => picked.includes(Number(o))).map(([, l]) => inSentence(l));
      if (labels.length) parts.push(`${f.label} ${labels.join(" and ")}`);
    } else if (f.kind === "check") {
      if (v === true) parts.push(`${f.label}, ${f.text.toLowerCase()}`);
    } else {
      const o = f.options.find(([ov]) => String(ov) === String(v));
      if (o) parts.push(`${f.label} ${inSentence(o[1])}`);
    }
  }
  return parts.length ? `${parts.map((p) => p[0].toUpperCase() + p.slice(1)).join(". ")}.` : "";
}

// call recordings and transcripts by plan, in words
export function recordingTag(rec, planName) {
  if (!rec || !rec.availability) return null;
  if (rec.availability === "included") return { tone: "success", text: rec.retentionDays ? `Included in ${planName}, kept ${rec.retentionDays} days` : `Included in ${planName}` };
  if (rec.availability === "price") return { tone: "neutral", text: rec.added ? `Added, ${dollars(rec.priceCents)} a month` : `${dollars(rec.priceCents)} a month on ${planName}` };
  if (rec.availability === "contract") return { tone: "neutral", text: "In the contract" };
  return { tone: "neutral", text: `Not in ${planName}` };
}

// whether calls are recorded now, as the database answers it (zella_recording_effective); never assumed
export function recordingState(rec) {
  if (rec?.on === true) return { tone: "success", text: "On" };
  if (rec?.on === false) return { tone: "neutral", text: "Off" };
  return { tone: "neutral", text: "Set in Recording policy" };
}

// the recording card's words, from the same answer as recordingState: a missing answer never reads as Off (CodeAnt on #846)
export function recordingWords(rec) {
  if (rec?.on === true) return "Calls to this business are recorded now. A Zella Voice owner changes it in Settings, Legal, Policy configuration.";
  if (rec?.on === false) return "Recording is off for this business. It stays off until counsel approves the wording callers hear and deletion at the voice provider is switched on. A Zella Voice owner switches it on for each business in Settings, Legal, Policy configuration.";
  return "Whether calls are recorded is set in the Recording policy. A Zella Voice owner changes it in Settings, Legal, Policy configuration.";
}

// one the plan doesn't include that was already on when the step loaded (running) and is still on: the database keeps
// it on (a downgrade's effect on running automations is a separate decision, D-311), so the step does too
export const keptOn = (item) => Boolean(item?.running && item?.enabled);

// the setup save's automations: anything the plan doesn't include goes switched off, as the step shows it (the step
// never offers it on; the database refuses it anyway), except one already running (CodeAnt on #846). With no answer
// (the read failed) the save sends what was chosen and the database decides.
export function withinPlan(info, automations, rules) {
  if (!info) return { automations: automations ?? {}, industryRules: rules ?? [] };
  const std = Object.fromEntries(Object.entries(automations ?? {}).map(([type, item]) => [type, allowed(info, type) || keptOn(item) ? item : { ...item, enabled: false }]));
  const own = (rules ?? []).map((r) => (allowed(info, r.name) || keptOn(r) ? r : { ...r, enabled: false }));
  return { automations: std, industryRules: own };
}
