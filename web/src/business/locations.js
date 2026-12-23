// The Locations screens' words and order (approved mock-up MA2; owner decisions LO1 to LO15, AA3, AA6, AA10, AA11).
// Everything here only describes what the server sent: zella_locations_list, zella_location_allowance,
// zella_location_settings, zella_location_go_live_state, zella_location_number_holds and zella_location_requests
// (sql/zella_locations.sql, zella_location_lifecycle.sql, zella_location_go_live.sql). The database decides who may do
// what, what counts and what is allowed (NN-6, ARC-2); a refusal comes back as a stable code and is put into words here
// (DB-12, UX-10). Nothing here invents a number the server didn't send (UX-1, NN-11).
// Pure: web/tests/locations.test.mjs.
import { formatPhone } from "../lib/format.js";
import { moneyText } from "../lib/money.js";
import { actionLabel } from "../copy/auditActions.js";

export const STATE_WORD = Object.freeze({ live: "Live", setup: "Setting up", need: "Needs you", paused: "Paused", closed: "Closed", unknown: "Not known" });
// the tint and pill tone of each state (status always has its word too, UX-14)
export const STATE_TONE = Object.freeze({ live: "success", setup: "warning", need: "danger", paused: "neutral", closed: "neutral", unknown: "neutral" });

const STATUS = { active: "live", setting_up: "setup", paused: "paused", closed: "closed" };
export const stateOf = (l) => STATUS[l?.status] ?? "unknown";

// Action first (D4): needs you, setting up, live, paused; inside a group the server's own order (main first, then name).
const RANK = { need: 0, setup: 1, live: 2, paused: 3, unknown: 4 };
export function sortForAction(items) {
  return (Array.isArray(items) ? items : []).filter((l) => stateOf(l) !== "closed")
    .map((l, i) => [l, i]).sort((a, b) => (RANK[stateOf(a[0])] - RANK[stateOf(b[0])]) || (a[1] - b[1])).map(([l]) => l);
}

const open = (items) => (Array.isArray(items) ? items : []).filter((l) => stateOf(l) !== "closed");

// The Locations section exists only when the server says this business can have more than one location (the pilot
// switch is on for it and its plan allows more), or it already has more than one. Nothing read: no section (fails
// closed). A one location business on Core never sees it (REQ-LOC-01).
export function showLocations(allowance, list) {
  if (Number(list?.all_locations) > 1) return true;
  if (!allowance) return false;
  return allowance.feature_on === true && (allowance.most === null || Number(allowance.most) > 1);
}

// The setup wizard's Locations step: "on" when it applies, "off" only when a valid allowance and list say it doesn't,
// "unavailable" when either read failed or answered without its facts (shown with Try again, never as "doesn't apply")
export function locationsStepState(allowance, list) {
  // only real integers count, as evidence either way: the switch, the plan's most when the switch is on (an integer, or
  // null for no limit) and how many locations the business has; anything missing or malformed is unavailable
  const count = Number.isInteger(list?.all_locations) && list.all_locations >= 0;
  const switchOk = typeof allowance?.feature_on === "boolean";
  const mostOk = allowance?.feature_on !== true || allowance.most === null || Number.isInteger(allowance.most);
  if ((count && list.all_locations > 1) || (switchOk && mostOk && allowance.feature_on && (allowance.most === null || allowance.most > 1))) return "on";
  return count && switchOk && mostOk ? "off" : "unavailable";
}

// The wizard's Locations eligibility after a read: st is locationsStepState's answer, or "unavailable" for a read that
// failed. A failed read keeps the last confirmed answer (failed: true, said on screen), never hiding a step it showed;
// a confirmed "off" while the step holds unsaved forms keeps the step (hold) until they are saved or discarded, so they
// are never dropped without asking (UX-5). prev and the result: { confirmed: "on" | "off" | null, failed, hold }.
export function locationsAfterRead(prev, st, dirty) {
  if (st === "on") return { confirmed: "on", failed: false, hold: false };
  // a hold already in place stays while the forms are unsaved, through any number of "off" reads
  if (st === "off") return { confirmed: "off", failed: false, hold: (prev?.confirmed === "on" || Boolean(prev?.hold)) && Boolean(dirty) };
  return { confirmed: prev?.confirmed ?? null, failed: true, hold: Boolean(prev?.hold) };
}
export const locationsStepShown = (s, dirty) => s?.confirmed === "on" || (Boolean(s?.hold) && Boolean(dirty));
// what the wizard says about it: "" when there is nothing to say
export function locationsNotice(s, dirty) {
  if (s?.failed) {
    return locationsStepShown(s, dirty)
      ? "Couldn't check again whether this business can have more than one location. The Locations step stays as it was last checked. Nothing was changed."
      : "Couldn't check whether this business can have more than one location, so the Locations step isn't shown. Nothing was changed.";
  }
  if (s?.confirmed === "off" && locationsStepShown(s, dirty)) return "This business can no longer have more than one location. Save or discard what you entered on Locations; the step then goes.";
  return "";
}

// The rail's hint beside Locations: a warning when one is not live, a quiet "1 of 3" when the plan allows more, none
// when all are live or nothing was read.
export function railHint(allowance, items) {
  if (!allowance || !Array.isArray(items)) return null;
  const list = open(items);
  const setup = list.filter((l) => stateOf(l) === "setup").length;
  if (setup) return { text: `${setup} not live`, tone: "warn" };
  if (list.length === 1) {
    const room = allowance.most === null ? allowance.included : allowance.most;
    if (Number(room) > 1) return { text: `1 of ${room}`, tone: "quiet" };
  }
  return null;
}

const PLAN = { core: "Core", nova: "Nova", apex: "Apex", custom: "Custom", base: "Base", pro: "Pro" };
export const planName = (tier) => PLAN[tier] ?? "The plan";
const price = (al) => moneyText(al?.extra_price_cents, al?.currency ?? "USD").replace(/\.00$/, "");

// The Locations tile, the allowance strip's words, and how many are extras (LO1, LO2)
export function allowanceView(al) {
  if (!al) return null;
  const plan = planName(al.tier);
  const inc = Number(al.included), used = Number(al.used);
  const extra = Math.max(0, used - inc);
  let note, more;
  if (!al.extras_allowed) { note = `${plan} includes ${inc}`; more = ""; }
  else if (al.most === null) { note = `${plan} includes ${inc}, more at ${price(al)} a month each`; more = ` More at ${price(al)} a month each.`; }
  else { note = `${plan} includes ${inc}, up to ${al.most}`; more = ` Up to ${Number(al.most) - inc} more at ${price(al)} a month each.`; }
  if (extra) note = `${extra} extra at ${price(al)} a month`;
  return { plan, value: `${used} of ${inc}`, note, strip: `${Math.min(used, inc)} used of ${inc} included${extra ? `, ${extra} extra` : ""}.${more}`, extra };
}

// The strip's parts: one per included location (used or free), one per extra in use, free slots up to the plan's most,
// and a "+ $39" slot when there is no most.
export function slotsOf(al) {
  if (!al) return { slots: [], more: null };
  const inc = Number(al.included), used = Number(al.used);
  const slots = [];
  for (let i = 0; i < Math.max(inc, used); i += 1) slots.push(i < used ? (i < inc ? "used" : "extra") : "free");
  if (al.extras_allowed && al.most !== null) while (slots.length < Number(al.most)) slots.push("free");
  return { slots, more: al.extras_allowed && al.most === null ? `+ ${price(al)}` : null };
}

// Whether Add location is offered, from the server's next (included, paid, limit_reached, not_enabled) and the admin's
// businesses.manage. When it isn't, the words that show instead (never shown and then refused).
export function addMode(al, canManage) {
  if (!al) return { mode: "unknown", text: "" };
  if (!canManage) return { mode: "role", text: "Your admin role doesn't allow adding a location." };
  if (al.next === "included" || al.next === "paid") return { mode: al.next, text: "" };
  if (al.next === "limit_reached") return { mode: "limit", text: `${planName(al.tier)} allows up to ${al.most ?? al.used} locations. A bigger plan is set on Billing.` };
  return { mode: "off", text: "Locations isn't switched on for this business. The two Zella Voice owners switch it on." };
}

// Time zones: a word for the screens, a short form beside a time, and whether a location's zone differs from Main's
const ZONES = [
  [/^America\/(New_York|Detroit|Toronto|Indiana\/(?!Knox$|Tell_City$)|Kentucky\/)|^US\/Eastern/, "Eastern time", "ET"],
  [/^America\/(Chicago|Winnipeg|Menominee|North_Dakota\/|Indiana\/(Knox|Tell_City))|^US\/Central/, "Central time", "CT"],
  // Arizona keeps standard time all year, so it differs from Denver from March to November
  [/^America\/Phoenix|^US\/Arizona/, "Arizona time", "MST"],
  [/^America\/(Denver|Boise|Edmonton)|^US\/Mountain/, "Mountain time", "MT"],
  [/^America\/(Los_Angeles|Vancouver)|^US\/Pacific/, "Pacific time", "PT"],
  [/^America\/(Anchorage|Juneau|Sitka|Nome)|^US\/Alaska/, "Alaska time", "AKT"],
  [/^Pacific\/Honolulu|^US\/Hawaii/, "Hawaii time", "HT"],
];
const zoneOf = (tz) => ZONES.find(([re]) => re.test(String(tz ?? "")));
export function zoneWord(tz) {
  if (!tz) return "";
  const z = zoneOf(tz);
  if (z) return z[1];
  try {
    const name = new Intl.DateTimeFormat("en-US", { timeZone: tz, timeZoneName: "longGeneric" }).formatToParts(new Date(0)).find((p) => p.type === "timeZoneName")?.value;
    return name ? name.replace(/ Time$/, " time") : String(tz).split("/").pop().replace(/_/g, " ");
  } catch { return String(tz).split("/").pop().replace(/_/g, " "); }
}
export function zoneAbbr(tz) {
  const z = zoneOf(tz);
  if (z) return z[2];
  try { return new Intl.DateTimeFormat("en-US", { timeZone: tz, timeZoneName: "short" }).formatToParts(new Date(0)).find((p) => p.type === "timeZoneName")?.value ?? ""; } catch { return ""; }
}
// Two cities in one zone are the same zone; an unknown zone is never called different (no zone word on a guess)
export const zoneDiffers = (tz, mainTz) => Boolean(tz && mainTz) && zoneWord(tz) !== zoneWord(mainTz);

// AA10: each setting says it is the business's or changed for this location
export function settingChip(state) {
  if (state === "same_as_business") return { text: "Same as the business", changed: false };
  if (state === "changed_here") return { text: "Changed here", changed: true };
  return null;
}

// The go-live steps (zella_location_go_live_steps), in the server's order
export const STEP_LABEL = Object.freeze({
  number: "Number", hours: "Hours", transfers: "Transfers", greeting: "Greeting", texting: "Texting", services: "Services offered",
  knowledge: "Location knowledge", staff: "Staff", test_call: "Test call", owner_signoff: "Owner sign off",
});
export function goLiveView(st) {
  if (!st) return null;
  if (st.uses_business_checklist) return { main: true };
  const steps = (Array.isArray(st.steps) ? st.steps : []).map((s) => {
    let word = "To do", tone = "todo";
    if (s.state === "done") { word = "Done"; tone = "done"; }
    else if (s.state === "warning") { word = "Warning"; tone = "warn"; }
    else if (s.step === "test_call" && !st.test_calls_on) { word = "Blocked, switch off"; tone = "blocked"; }
    else if (s.step === st.next) { word = "Next"; tone = "next"; }
    return { key: s.step, label: STEP_LABEL[s.step] ?? s.step, word, tone, blocking: Boolean(s.blocking), detail: s.detail, count: s.count };
  });
  return { main: false, steps, done: Number(st.done) || 0, total: Number(st.total) || steps.length, label: `${Number(st.done) || 0} of ${Number(st.total) || steps.length} done`,
    next: st.next ?? null, ready: st.ready === true, testCallsOn: st.test_calls_on === true };
}

// The next unfinished step in words, and the one action this page has for it (null when the page has none: the step
// is done elsewhere, by someone else, or behind a switch that is off)
export function nextStepView(st, { name, number, numberActive = false, testCallsOn }) {
  if (st?.ready) return { title: `${name} is ready to go live`, body: "Every go live check is done, including the owner's sign off.", action: "go_live", button: "Go live" };
  const num = number ? formatPhone(number) : "its number";
  switch (st?.next) {
    case "number": return number && !numberActive
      ? { title: `${name}'s number isn't active yet`, body: `${num} is assigned to ${name} but isn't active, so it can't take calls yet. Turn it on, or forward it and verify it, on Phone and integrations.`, action: "phone", button: "Open Phone and integrations" }
      : { title: `${name} has no number yet`, body: "Every location answers on its own number. Add it on Phone and integrations.", action: "phone", button: "Open Phone and integrations" };
    case "hours": return { title: "Hours aren't set", body: `Set the business's hours on Hours and services, or change them here for ${name}.`, action: null };
    case "transfers": return { title: "No transfer number yet", body: "Add the number calls go to when a caller asks for a person.", action: "transfers", button: "Edit transfers" };
    case "greeting": return { title: "No greeting yet", body: `Write what callers hear when ${name} answers.`, action: "greeting", button: "Edit greeting" };
    case "texting": return { title: "Texting isn't approved for this number yet", body: "One texting registration covers all of the business's numbers. The carrier approves it.", action: null };
    case "services": return { title: `No services offered at ${name} yet`, body: "Services come from the business's Hours and services step.", action: null };
    case "knowledge": return { title: "No location knowledge yet", body: `Add at least one answer callers can hear about ${name}, like where to park.`, action: "knowledge", button: "Add location knowledge" };
    case "test_call": return testCallsOn
      ? { title: "Test call next", body: `A test call to ${num} checks that ${name} answers.`, action: "test_call", button: "Request a test call" }
      : { title: "Test call: blocked", body: `The Setup test calls switch is off, so no test call can be placed to ${num}. ${name} can't go live until it's on. Only the two Zella Voice owners switch it on.`, action: null };
    case "owner_signoff": return { title: "Waiting for the owner's sign off", body: "Every other check is done. Only the business's owner signs off.", action: null };
    default: return { title: "Go live checks", body: "Nothing to do here right now.", action: null };
  }
}

// LO12: one texting registration per business
export function textingWord(step) {
  if (!step) return "";
  if (step.state === "done") return "Texting approved";
  if (step.detail === "not_started") return "Not on the business's texting registration yet";
  if (step.detail === "not_recorded") return "Not recorded yet";
  if (step.detail === "rejected") return "Texting registration refused";
  return "Waiting for the carrier";
}

// "08:00" -> "8:00 AM"
export function timeText(hm) {
  const m = /^(\d{1,2}):(\d{2})/.exec(String(hm ?? ""));
  if (!m) return "";
  const h = Number(m[1]);
  return `${h % 12 === 0 ? 12 : h % 12}:${m[2]} ${h < 12 ? "AM" : "PM"}`;
}
// one weekday's hours (0 Sunday to 6 Saturday, business_hours.weekday) in words
export function hoursText(hours, weekday) {
  const spans = (Array.isArray(hours) ? hours : []).filter((h) => Number(h.weekday) === weekday)
    .sort((a, b) => String(a.opens).localeCompare(String(b.opens)));
  return spans.length ? spans.map((h) => `${timeText(h.opens)} to ${timeText(h.closes)}`).join(" and ") : "Closed";
}
const WEEK = [[1, "Mon"], [2, "Tue"], [3, "Wed"], [4, "Thu"], [5, "Fri"], [6, "Sat"], [0, "Sun"]];
export function weekRows(hours, abbr = "") {
  return WEEK.map(([d, day]) => { const t = hoursText(hours, d); return { weekday: d, day, text: t !== "Closed" && abbr ? `${t} ${abbr}` : t }; });
}
// the start (00:00) of a calendar date in a time zone, as a UTC instant (DB-10): what a "resume on" date means for a
// location, whatever zone the browser or the database session is in. "YYYY-MM-DD" in, an ISO string out, else null.
export function zoneMidnight(date, tz) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(date ?? ""));
  if (!m) return null;
  const wall = Date.UTC(+m[1], +m[2] - 1, +m[3]);
  const offset = (at) => {   // the zone's offset from UTC at an instant, in ms
    const p = Object.fromEntries(new Intl.DateTimeFormat("en-US", { timeZone: tz || "America/New_York", hourCycle: "h23",
      year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit" })
      .formatToParts(new Date(at)).map((x) => [x.type, x.value]));
    return Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour, +p.minute, +p.second) - at;
  };
  try {
    let t = wall - offset(wall);
    t = wall - offset(t);   // a second pass settles a daylight saving change between the two guesses
    return new Date(t).toISOString();
  } catch { return null; }
}
// the weekday now in a time zone (0 Sunday)
export function weekdayIn(tz, now = Date.now()) {
  try {
    const w = new Intl.DateTimeFormat("en-US", { timeZone: tz || "America/New_York", weekday: "short" }).format(new Date(now));
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].indexOf(w);
  } catch { return new Date(now).getUTCDay(); }
}
// today's hours in the location's own zone (DB-10). Not "open now": that is the server's to say.
export function todayHours(hours, tz, now = Date.now(), abbr = "") {
  if (!Array.isArray(hours)) return "";
  const t = hoursText(hours, weekdayIn(tz, now));
  return t === "Closed" ? "Closed today" : `Today ${t}${abbr ? ` ${abbr}` : ""}`;
}

// A reply that never came back: the server may have done it (UX-10). Never "Nothing was changed" for these.
export const outcomeUnknown = (code) => /failed to fetch|network|timed out/i.test(String(code ?? ""));
// The server's codes in words (DB-12, UX-10): what happened and that nothing changed
const ERR = {
  NOT_ALLOWED: "Your admin role doesn't allow this, or the location is no longer there.",
  REASON_REQUIRED: "Add a reason of at least 3 characters.",
  MFA_REQUIRED: "Confirm your two step sign in first.",
  LOCATIONS_NOT_ENABLED: "Locations isn't switched on for this business.",
  LOCATION_LIMIT_REACHED: "The plan allows no more locations.",
  PAID_LOCATION_NEEDS_OWNER: "A paid extra location needs the business's owner.",
  NAME_REQUIRED: "Give the location a name of 1 to 80 characters.",
  LOCATION_NAME_TAKEN: "Another location already has that name.",
  LOCATION_NOT_IN_BUSINESS: "That location isn't one of this business's open locations.",
  NOT_ACTIVE: "Only a live location can be paused or made main.",
  BAD_DATE: "Choose a date after today.",
  ONLY_ACTIVE_LOCATION: "A business always has one location answering. To stop the business, use Manage on the business.",
  NOT_PAUSED: "This location isn't paused.",
  LOCATION_CLOSED: "This location is closed.",
  CONFIRM_NAME_MISMATCH: "The name you typed doesn't match.",
  MAIN_LOCATION: "This is the main location. Make another location main first.",
  OPEN_CALLBACKS: "It still has open callbacks. Move or close them first.",
  MAIN_RENAME_NOT_ENABLED: "The main location keeps its name until Locations is switched on for this business.",
  STAFF_ONLY_HERE: "Some staff work only here. Give them another location on its page first.",
  NUMBER_NOT_IN_BUSINESS: "This number no longer belongs to this business.",
  CLASHES_CHANGED: "The bookings that can't move changed since the preview. Check them again before canceling.",
  MEMBERS_ONLY_HERE: "Some team members work only here. Give them another location or end their access first.",
  HOLD_NOT_OVER: "The 30 days aren't over yet.",
  ALREADY_DECIDED: "This number was already decided.",
  BAD_CHOICE: "Choose keep, move or release.",
  NOT_IN_SETUP: "This location isn't setting up.",
  STEPS_NOT_DONE: "Some go live checks aren't done yet.",
  SETUP_TEST_CALLS_OFF: "The Setup test calls switch is off.",
  NO_NUMBER: "This location has no number yet.",
  TEST_CALL_OPEN: "A test call is already waiting.",
  NOT_READY: "Some go live checks aren't done yet.",
  INVALID_SETTING: "That value isn't valid for this setting.",
  // a location's own fallback number is never a Zella Voice number (sql/zella_location_fallback_number.sql, D-273)
  FALLBACK_LOOPS: "That's a Zella Voice number, so it can't be the fallback number: calls sent there would come straight back. Use a phone a person answers.",
  BAD_SETTING: "That setting can't be changed here.",
  NOT_REQUESTED: "This request was already decided.",
  REQUEST_EXPIRED: "This request expired.",
  BAD_INPUT: "Something in the request wasn't valid.",
  INVALID_NUMBER: "Enter a US number with its country code, like +1 555 555 0190.",
  NUMBER_IN_USE: "That number is already used by another business or location.",
  NUMBER_ALREADY_ORDERED: "This location's new number is already ordered.",
  NO_NEW_NUMBER_CHOSEN: "Choose a new Zella Voice number for this location first.",
};
export function errorWords(code, terms = {}) {
  const c = String(code ?? "").trim();
  if (!c) return "That didn't work. Nothing was changed.";
  // the answer was lost, not refused: a change may have been saved before it, so never say nothing changed (UX-2)
  if (outcomeUnknown(c)) return "Couldn't reach the server, so we can't confirm what happened. Refresh to check before trying again.";
  if (c === "FUTURE_BOOKINGS") return `It still has future ${terms.appointments ?? "appointments"}. Move or cancel them first. Nothing was changed.`;
  if (/could not find the function|PGRST202/i.test(c)) return "This needs the latest Zella Voice update. Nothing was changed.";
  if (ERR[c]) return `${ERR[c]} Nothing was changed.`;
  return /^[A-Z][A-Z0-9_]{2,}$/.test(c) ? `That didn't work (code ${c}). Nothing was changed.` : `${c.replace(/\.?$/, ".")} Nothing was changed.`;
}

// D3: a location still setting up after 7 days is "not live too long"; oldest first
export const NOT_LIVE_DAYS = 7;
export function notLiveTooLong(items, now = Date.now(), days = NOT_LIVE_DAYS) {
  return open(items).filter((l) => stateOf(l) === "setup" && l.created_at)
    .map((l) => ({ ...l, days: Math.floor((now - Date.parse(l.created_at)) / 86400000), ms: now - Date.parse(l.created_at) }))
    .filter((l) => l.ms > days * 86400000).sort((a, b) => b.ms - a.ms).map(({ ms: _ms, ...l }) => l);
}

// The business's own words for its customers and bookings, from its industry settings (BIZ-10)
export function termsOf(term) {
  const t = (k, fallback) => String((typeof term === "function" && term(k)) || fallback).toLowerCase();
  return { customers: t("customers", "customers"), appointments: t("appointments", "appointments"), appointment: t("appointment", "appointment") };
}

// The Businesses desk: words only for a business with 2 or more open locations
export function deskLocations(list) {
  const items = open(list?.items);
  if (!list || items.length < 2) return null;
  // setting up and paused locations aren't answering as live; both still count as locations
  const notLive = items.filter((l) => ["setup", "paused"].includes(stateOf(l))).length;
  return { count: items.length, notLive, countText: `${items.length} locations`, statusText: notLive ? `Live, ${notLive} location${notLive === 1 ? "" : "s"} not live` : "Live" };
}


// The platform Overview's Locations card. Only the pilot business (LO14) can have more than one location, so the card
// is that business's list; it shows only when it has 2 or more.
export function overviewCard(pilot, list, now = Date.now()) {
  const items = open(list?.items);
  if (!pilot?.business_id || items.length < 2) return null;
  const live = items.filter((l) => stateOf(l) === "live").length;
  const late = notLiveTooLong(items, now);
  return { several: 1, live: `${live} of ${items.length}`, tooLong: late.length,
    rows: late.slice(0, 5).map((l) => ({ title: `${l.name}, ${pilot.business_name ?? "the pilot business"}`, days: `${l.days} days`, id: l.id, businessId: pilot.business_id })) };
}

// Pause: what happens, in the business's words (LO4, AA18). Counts the server doesn't send before pausing aren't shown.
// extra: the location's is_extra from the server; undefined when it wasn't sent, so neither included nor paid is claimed
export function pauseLines(name, terms, al, extra) {
  return {
    yes: [`Calls are still answered: callers hear ${name} is closed for now and can leave a message.`, `Future ${terms.appointments} stay, and their reminders still go out.`],
    no: [`No new ${terms.appointments} at ${name}.`],
    counts: extra === true ? `${name} still counts as a paid extra location while it's paused.`
      : extra === false ? `${name} still counts as one of the ${al?.included ?? "plan's"} locations ${planName(al?.tier)} includes.`
        : `${name} still counts toward the business's locations while it's paused.`,
  };
}
// Close: the bill line (LO5)
export function closeBilling(l, name, al) {
  if (l?.is_extra === true) return "The extra location charge stops at the end of this billing period.";
  if (l?.is_extra !== false) return `If ${name} is a paid extra location, its charge stops at the end of this billing period. If it's included, the bill doesn't change.`;
  return `${name} is one of the ${al?.included ?? "plan's"} locations ${planName(al?.tier)} includes. The bill doesn't change.`;
}

const monthDay = (iso) => { const d = new Date(iso); return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" }); };
// LO13: a closed location's number, held 30 days, then the owner chooses
export function holdLine(h) {
  const n = `Number ${formatPhone(h?.e164) || "not known"}`;
  switch (h?.status) {
    case "held": return `${n} held until ${monthDay(h.held_until)}, then the owner chooses to keep, move or release it.`;
    case "decision_due": return `${n}: the 30 days are over. The owner chooses to keep, move or release it.`;
    case "kept": return `${n} kept as an extra number.`;
    case "moved": return `${n} moved to another location.`;
    case "release_asked": return `${n}: release asked for.`;
    case "number_left": return `${n} moved to another business.`;
    default: return n;
  }
}

// A location card's rows, from zella_location_card (open now, staff, waiting), the go-live state and the settings. A
// failed read says "Couldn't load", never 0 or "Nothing waiting" (UX-1).
export function cardRows({ loc, goLive, goLiveError, card, cardError, mainTz }) {
  const rows = [];
  const abbr = zoneDiffers(loc?.time_zone, mainTz) ? zoneAbbr(loc?.time_zone) : "";
  const err = (label) => rows.push({ label, text: "Couldn't load", tone: "error" });
  const o = openNowView(card?.open_now, abbr);
  if (o) rows.push({ label: "Today", text: o.note }); else if (cardError) err("Today");
  const st = staffView(card?.staff);
  if (st) rows.push({ label: "Staff", text: st.text }); else if (cardError) err("Staff");
  const gl = goLive ? goLiveView(goLive) : null;
  if (goLiveError) err("Go live");
  else if (gl?.main) rows.push({ label: "Go live", text: "Uses the business's go live checks" });
  // a location already live or paused shows its count only: "next" is for one still setting up
  else if (gl) rows.push({ label: "Go live", text: stateOf(loc) !== "setup" || gl.ready || !gl.next ? gl.label : `${gl.label}, next: ${(STEP_LABEL[gl.next] ?? "").toLowerCase()}`,
    bar: stateOf(loc) === "setup" ? gl.steps : gl.steps.map((x) => ({ ...x, tone: x.tone === "done" ? "done" : "todo" })) });
  const w = waitingView(card?.waiting);
  if (w) rows.push({ label: "Waiting", text: `${w.text}${w.overdue ? `, ${w.overdueText}` : ""}`, tone: w.overdue ? "hot" : undefined, small: w.backfill });
  else if (cardError) err("Waiting");
  const texting = gl?.steps?.find((x) => x.key === "texting");
  if (texting) rows.push({ label: "Texting", text: textingWord({ state: texting.tone === "done" ? "done" : "to_do", detail: texting.detail }) });
  return rows;
}

// ---------------------------------------------------------------------------------------------------------------------
// The backend's screen reads: zella_location_card(s), zella_location_history, zella_location_close_preview and the
// number choice detail on the go-live number step (sql/zella_location_screens.sql, zella_location_close_choices.sql,
// zella_location_numbers.sql). Words only; every number and state is the server's.
// ---------------------------------------------------------------------------------------------------------------------
const clock = (iso, tz) => { try { return new Date(iso).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", timeZone: tz || "America/New_York" }); } catch { return ""; } };
const dayIn = (iso, tz) => { try { return new Date(iso).toLocaleDateString("en-CA", { timeZone: tz || "America/New_York" }); } catch { return ""; } };

// the day a paused location resumes, on the location's own clock (DB-10)
export function resumeDay(iso, tz) {
  const d = new Date(iso);
  if (!iso || Number.isNaN(d.getTime())) return "";
  try { return d.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: tz || "America/New_York" }); } catch { return ""; }
}

// open now (zella_location_open_at): open or closed on the location's clock, today's closing or the next opening
// the "Open now" total: each active location counted as its card reads it (openNowView), and unknown (null) when a
// location's open state wasn't sent, never a short count (UX-1; CodeAnt on pull request 816)
export function openNowTotal(cards) {
  const active = cards.filter((c) => c?.status === "active");
  if (active.some((c) => !c.open_now)) return null;
  return active.filter((c) => openNowView(c.open_now)?.open).length;
}

export function openNowView(o, abbr = "") {
  if (!o) return null;
  const z = abbr ? ` ${abbr}` : "";
  if (o.reason === "paused") return { value: "Paused", note: o.next_open ? `Paused, resumes ${new Date(o.next_open).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: o.time_zone || "America/New_York" })}` : "Paused, answering as closed for now", open: false };
  if (o.reason === "closed") return { value: "Closed", note: "This location is closed", open: false };
  if (o.reason === "no_hours_set") return { value: "Open", note: "No hours set, so it counts as open", open: true };
  if (o.open) return { value: "Open", note: o.closes_at ? `Open now, closes ${clock(o.closes_at, o.time_zone)}${z}` : "Open now", open: true };
  if (o.reason === "closed_day") return { value: "Closed", note: `Closed today${o.label ? ` (${o.label})` : ""}`, open: false };
  if (!o.next_open) return { value: "Closed", note: "Closed now", open: false };
  const today = String(o.local_time ?? "").slice(0, 10);
  const next = dayIn(o.next_open, o.time_zone);
  const tomorrow = today && new Date(Date.parse(`${today}T12:00:00Z`) + 86400000).toISOString().slice(0, 10);
  const when = next === today ? "" : next === tomorrow ? " tomorrow" : ` ${new Date(o.next_open).toLocaleDateString("en-US", { weekday: "long", timeZone: o.time_zone })}`;
  return { value: "Closed", note: `Closed now, opens ${clock(o.next_open, o.time_zone)}${z}${when}`, open: false };
}

const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;
// waiting (zella_location_waiting): counts only, never names or numbers (PRV-7)
export function waitingView(w) {
  if (!w) return null;
  const cb = Number(w.callbacks_due) || 0, calls = Number(w.calls_need_person) || 0, over = Number(w.overdue) || 0, un = Number(w.unassigned_counted_as_main) || 0;
  const parts = [cb ? `${plural(cb, "callback", "callbacks")} due` : "", calls ? `${plural(calls, "call needs", "calls need")} a person` : ""].filter(Boolean);
  return { total: cb + calls, text: parts.length ? parts.join(", ") : "Nothing waiting", overdue: over, overdueText: over ? `${over} overdue` : "",
    backfill: un ? `Includes ${un} with no location yet, counted for Main until older records are sorted by location.` : "" };
}

// staff (zella_location_staff)
export function staffView(s) {
  if (!s) return null;
  const n = Number(s.staff) || 0, b = Number(s.bookable) || 0;
  return { value: n, text: b ? `${n} staff, ${b} can be booked` : "No one can be booked here yet", note: b ? `${b} can be booked` : "No one can be booked yet",
    onlyHere: (Number(s.staff_only_here) || 0) + (Number(s.members_only_here) || 0) };
}

// calls today against the same weekday last week, up to the same time of day (zella_location_calls_today)
export function callsView(c, now = Date.now()) {
  if (!c) return null;
  const day = new Date(now).toLocaleDateString("en-US", { weekday: "long", timeZone: c.time_zone || "America/New_York" });
  return { value: Number(c.today) || 0, note: `${Number(c.same_day_last_week) || 0} last ${day} by ${timeText(c.compared_until)}` };
}

// a location card's metric with no view: Loading until the card's read answers, Couldn't load when it failed, and
// Not sent for this location when the card came without that metric, never "Loading" for a read that finished (UX-1)
export function metricGap(read) {
  if (!read) return { value: "…", note: "Loading" };
  if (read.cardError || !read.card) return { value: "Not available", note: "Couldn't load" };
  return { value: "Not available", note: "Not sent for this location" };
}

// action first, then overdue work among live ones (mock-up order), inside a group the server's order
export function sortCards(items, cards = {}) {
  const rank = (l) => { const s = stateOf(l); return s === "need" ? 0 : s === "setup" ? 1 : s === "live" && Number(cards[l.id]?.waiting?.overdue) > 0 ? 2 : s === "live" ? 3 : s === "paused" ? 4 : 5; };
  return (Array.isArray(items) ? items : []).filter((l) => stateOf(l) !== "closed")
    .map((l, i) => [l, i]).sort((a, b) => (rank(a[0]) - rank(b[0])) || (a[1] - b[1])).map(([l]) => l);
}

// the number choice (location_number_choices.status, on the go-live number step's detail)
const MODE = {
  forward_unverified: "Your number, forwarded, not verified yet", forward_verified: "Your number, forwarded, verified",
  waiting_for_order: "New Zella Voice number, waiting for its order", ordered: "New Zella Voice number, ordered, waiting for approval", assigned: "New Zella Voice number",
};
export const numberModeWord = (status) => MODE[status] ?? "";
// the number step's next action from the choice: choose one, order the new number, or verify forwarding
export function numberNext(status, { name, number, testCallsOn }) {
  const num = number ? formatPhone(number) : "its number";
  if (status === "forward_unverified") return testCallsOn
    ? { title: "Forwarding isn't verified yet", body: `${name} forwards ${num}. A setup test call to it verifies forwarding.`, action: "test_call", button: "Request a test call" }
    : { title: "Forwarding isn't verified yet", body: `${name} forwards ${num}. It's verified by a setup test call, and the Setup test calls switch is off. Only the two Zella Voice owners switch it on.`, action: null };
  if (status === "waiting_for_order") return { title: "The new number isn't ordered yet", body: `Order ${name}'s new Zella Voice number. A Zella Voice owner approves the order.`, action: "order", button: "Order the number" };
  if (status === "ordered") return { title: "The new number is waiting for approval", body: "A Zella Voice owner approves the order on Number orders. It lands at this location once it's added.", action: null };
  return { title: `${name} has no number yet`, body: "Every location answers on its own number: a new Zella Voice number, or its own number forwarded.", action: "choose", button: "Choose the number" };
}

const SETTING_WORD = { time_zone: "time zone", address: "address", hours: "hours", closures: "closed days", greeting: "greeting", transfers: "transfers", services: "services", knowledge: "location knowledge" };
const BY = { platform: "Zella Voice team", member: "", schedule: "", system: "" };
// one row of a location's history (zella_location_history): what, when on the location's clock, who and why
export function historyRow(h, tz, abbr = "", label = actionLabel) {
  const d = new Date(h.at);
  const when = `${d.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: tz })}, ${d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", timeZone: tz })}${abbr ? ` ${abbr}` : ""}`;
  const key = h.after?.key ?? h.before?.key;
  const title = `${label(h.action)}${key && SETTING_WORD[key] ? `: ${SETTING_WORD[key]}` : ""}`;
  const who = h.by === "schedule" ? "On its scheduled date" : [h.by_name, BY[h.by] ?? ""].filter(Boolean).join(", ") || (h.by === "system" ? "Zella Voice" : "");
  return { title, meta: `${when}.${who ? ` ${who}.` : ""}${h.reason ? ` Reason: ${String(h.reason).replace(/\.$/, "")}.` : ""}` };
}

// why a booking can't move to the target (zella_location_fit)
export function clashWord(code, target) {
  return ({ target_closed_then: `${target} is closed then`, staff_not_at_target: `Its staff member doesn't work at ${target}`,
    resource_at_another_location: "Its room or chair belongs to another location", target_not_open: `${target} isn't live`,
    target_not_in_business: `${target} isn't one of this business's locations` })[code] ?? "It can't move there";
}
// the close flow's first step, from the preview and the card (null where not read: never 0, UX-1)
export function closeTiles(preview, staff, numbers) {
  const b = Array.isArray(preview?.bookings) ? preview.bookings : null;
  // future: the server's count of every waiting booking (total_bookings); the list stops at 500 (complete false)
  const total = Number(preview?.total_bookings);
  return { future: b ? (Number.isFinite(total) && total >= b.length ? total : b.length) : null, fits: b ? b.filter((x) => x.fits).length : null, clashes: b ? b.filter((x) => !x.fits).length : null,
    callbacks: preview ? Number(preview.open_callbacks) || 0 : null,
    peopleOnly: staff ? (Number(staff.staff_only_here) || 0) + (Number(staff.members_only_here) || 0) : null, numbers };
}

// Adds each form in order (add) and stops at the first failure, reading the list again (read) so the screen shows
// what is saved now. A form is never cleared on a name match: a server refusal (LOCATION_NAME_TAKEN included) keeps
// its form with the server's words, and a lost answer (network or timeout, no server reply) keeps it too, saying the
// save couldn't be confirmed; a retry of a save that did go through gets LOCATION_NAME_TAKEN, which is the truth.
// Returns { done: [{ form, result }], failed, error, lost }.
export const LOST_SAVE = "We couldn't confirm whether this location was saved. Check the saved locations and the requests waiting for approval on this step, then try again if it isn't there.";
export async function addLocations(forms, { add, read }) {
  const done = [];
  for (const form of forms) {
    try {
      done.push({ form, result: await add(form) });
    } catch (error) {
      await read().catch(() => null);
      return { done, failed: form, error, lost: error?.code === "network" || error?.code === "timeout" };
    }
  }
  return { done, failed: null, error: null, lost: false };
}
// the paid extra location requests still waiting for approval (zella_location_requests), read after a lost answer so
// a request that went through can be seen: unread (not asked), error (the read failed: never shown as none) or ready
export function pendingRequestsView(requests) {
  if (requests === undefined) return { state: "unread", items: [] };
  if (!Array.isArray(requests?.items)) return { state: "error", items: [] };
  return { state: "ready", items: requests.items.filter((r) => r.status === "requested").map((r) => ({ id: r.id, name: r.name })) };
}

// Reads in order: each read gets a number and only the newest may publish, so an older answer that arrives late never
// replaces a newer one. publish gets { status: "loading" } when a read starts and { status: "done", value } when the
// newest one ends (value null when it failed). stop() ends publishing, for a screen that is gone.
export function latestReads(fetch, publish) {
  let seq = 0, stopped = false;
  const read = () => {
    const mine = ++seq;
    if (!stopped) publish({ status: "loading" });
    const end = (value) => { if (!stopped && mine === seq) publish({ status: "done", value }); };
    return Promise.resolve().then(fetch).then(end, () => end(null));
  };
  read.stop = () => { stopped = true; };
  return read;
}

// what a save that stopped says: the ones that went through, then the one that stopped and why
export function addFailureWords(r, words) {
  const said = r.done.map((d) => `${d.form.name.trim()} ${d.result?.result === "requested" ? "sent for approval" : "added"}`);
  return `${said.length ? `${said.join(", ")}. ` : ""}${r.failed.name.trim()}: ${r.lost ? LOST_SAVE : words(r.error?.code)}`;
}

// the close flow's move, in words from what zella_location_close_move says it did (never the preview's counts, UX-2)
export function closeMoveWords(r, toName, terms) {
  if (!r) return "Saved. Read the list again to see what moved.";
  const n = (k) => Number(r[k]) || 0;
  const one = terms.appointment ?? terms.appointments.replace(/s$/, "");
  const moved = n("moved"), cancelled = n("cancelled"), left = n("left"), cb = n("callbacks_moved");
  const parts = [];
  if (moved || cancelled || !cb) parts.push(`${moved} ${moved === 1 ? one : terms.appointments} moved to ${toName}`);
  if (cancelled) parts.push(`${cancelled} canceled`);
  if (cb) parts.push(`${cb} callback${cb === 1 ? "" : "s"} moved${parts.length ? "" : ` to ${toName}`}`);
  let text = `${parts.join(", ")}.`;
  if (left) text += ` ${left} still at this location: they clash, so closing is refused until they're moved or canceled.`;
  if (n("drafts")) text += " The messages are drafts for a person to approve.";
  return text;
}

// The number hold's Move to: the first open location that isn't main, else the first one the select lists
export const holdTarget = (open) => (open ?? []).find((l) => !l.is_main)?.id ?? (open ?? [])[0]?.id ?? "";

// zella_location_add_with_number's answer: added or sent for approval, and nothing else counts as done
export function addResultOf(r) {
  const res = r?.result;
  if (res !== "added" && res !== "requested") return { ok: false, requested: false };
  return { ok: true, requested: res === "requested", number: r?.number && typeof r.number === "object" ? r.number : undefined };
}

// Every page of zella_locations_list (the server returns at most 100 a call), until the items cover the server's total,
// so no open location is left out. A missing or malformed page, an empty page before the total is reached, or more pages
// than the safety cap (maxPages) is a failed read, never a short list shown as complete (UX-1). fetchPage(limit, offset)
// returns one page.
export async function collectPages(fetchPage, page = 100, maxPages = 5000) {
  const fail = (code) => Object.assign(new Error(code), { code });
  const items = [];
  let first = null, firstTotal = null;
  for (let n = 0; ; n += 1) {
    if (n >= maxPages) throw fail("LIST_TOO_LONG");
    const r = await fetchPage(page, n * page);
    if (!r || typeof r !== "object" || !Array.isArray(r.items)) throw fail("BAD_RESPONSE");
    first ??= r;
    items.push(...r.items);
    // a missing, null or non-numeric total can't say the list is complete: a failed read, never a short success
    // only a number, or a string holding one (booleans and blank strings would read as 0)
    const total = typeof r.total === "number" ? r.total : typeof r.total === "string" && r.total.trim() !== "" ? Number(r.total) : NaN;
    if (!Number.isFinite(total) || total < 0) throw fail("LIST_INCOMPLETE");
    // the total is the same on every page, and each page holds exactly what its offset leaves (a full page, or the
    // rest): a total that moved or a page that doesn't match its offset is a failed read, never a short list
    if (n > 0 && total !== firstTotal) throw fail("LIST_INCOMPLETE");
    firstTotal = total;
    const offset = n * page;
    if (r.offset !== undefined && r.offset !== null && Number(r.offset) !== offset) throw fail("LIST_INCOMPLETE");
    if (r.items.length !== Math.max(0, Math.min(page, total - offset))) throw fail("LIST_INCOMPLETE");
    if (items.length >= total) break;
  }
  return { ...first, items, limit: items.length, offset: 0 };
}

// Add location when the outcome isn't known: whether the list could be read again to check
export const addUnknownWords = (refreshed) => refreshed
  ? "The server's answer couldn't be confirmed, so it may have been added or sent. The Locations list is refreshed: check it before trying again."
  : "The server's answer couldn't be confirmed, so it may have been added or sent, and the Locations list couldn't be refreshed either. Check the list before trying again.";

// useLocations().reload(): checked only when the list and the paid location requests were both read, so a paid add
// whose answer was lost can be seen (a refusal or failure of the requests read leaves it unchecked)
export const readChecked = ({ list, requests }) => Array.isArray(list?.items) && Array.isArray(requests?.items);

// Add location after an unknown outcome: Add stays unavailable until the list has been read again and checked; a failed
// read offers Try again for the read, never Add (check: null nothing unknown, "checking", "failed" or "ok")
export function addGate(check) {
  if (check === "checking") return { canAdd: false, note: "Checking the Locations list", retry: false };
  if (check === "failed") return { canAdd: false, note: "The Locations list couldn't be checked. Try again before adding.", retry: true };
  return { canAdd: true, note: "", retry: false };
}
// the leave guard's line: after an unknown outcome it may already have been added or sent
export const addGuardText = (unknown) => (unknown
  ? "What you entered here will be lost. It may already have been added or sent: check the Locations list."
  : "What you entered here will be lost. Nothing was sent.");

// The clashes the admin saw on the preview, sent with a move that cancels them (the server cancels nothing if they
// changed, CLASHES_CHANGED); null when not cancelling
export function clashIds(preview, cancelling) {
  if (!cancelling || !Array.isArray(preview?.bookings)) return null;
  return preview.bookings.filter((b) => b && !b.fits).map((b) => b.appointment_id);
}

// ---- kept from PR #184 (behaviour main lacks), merged 4 Dec 2026 ----

// A close whose reply was lost, read again: the location now closed means the close went through
export const closedAfterUnknown = (tried, l) => Boolean(tried) && l?.status === "closed";

// Add location's slot bar: each open location's own billing (is_extra), never its place in the list
export function slotNote(l, priceText) {
  if (l?.is_extra === true) return `Paid, ${priceText} a month`;
  if (l?.is_extra === false) return "Included";
  return "In use";
}

// The title of a change that didn't come back: a lost reply may have been saved, so it is "Not confirmed", never the
// refusal's title ("Not paused", "Not sent") (UX-10)
export const failTitle = (code, refusedTitle) => (outcomeUnknown(code) ? "Not confirmed" : refusedTitle);

// A save made of one call per person that stopped part way: how many were saved, and what is known of the rest. A
// refusal: the others weren't saved. A lost reply: the next one may have been saved too, so nothing is claimed.
export function partialStopWords(saved, total, code, terms = {}, noun = "people", verb = "work") {
  const head = `Saved where ${saved} of ${total} ${noun} ${verb}`;
  if (outcomeUnknown(code)) return `${head}. Then the server's reply was lost, so the next change may have been saved too. The page is read again: check it before changing anyone else.`;
  return `${head}, then this stopped: ${errorWords(code, terms).replace(/ Nothing was changed\.$/, "")} The others weren't saved.`;
}

// zella_location_history pages back by (created_at, id): the next page's cursor is both parts the server sent, so two
// changes at the same moment are never skipped or shown twice. null: no older page.
export function historyCursor(r) {
  if (!r?.next_before) return null;
  return { before: r.next_before, beforeId: r.next_before_id ?? null };
}
export const historyArgs = (locationId, cursor) =>
  ({ p_location: locationId, p_limit: 10, p_before: cursor?.before ?? null, p_before_id: cursor?.beforeId ?? null });

// The go-live number step (zella_location_numbers.sql): numberNext has words only for these choice states, plus no
// choice and no number; any other state (assigned, forward_verified) is a chosen number that isn't active yet, so it goes
// to nextStepView ("isn't active yet"), never "has no number yet"
const NUMBER_NEXT = new Set(["forward_unverified", "waiting_for_order", "ordered"]);
export const numberRoute = (choice, hasNumber) => (NUMBER_NEXT.has(choice) || (!choice && !hasNumber) ? "numberNext" : "nextStepView");

// a requests or holds answer without an items list is unread (null), never "none waiting"
export const itemsOrNull = (r) => (Array.isArray(r?.items) ? r : null);

// LocConfirm's error: a lost reply is titled "Not confirmed" on the shared confirm pop-up (errorTitle), a refusal keeps
// "Not done"
export function locConfirmError(e, terms = {}) {
  const err = new Error(e?.words ?? errorWords(e?.code, terms));
  err.unknown = outcomeUnknown(e?.code);
  return err;
}
export const locConfirmTitle = (e) => (e?.unknown ? "Not confirmed" : "Not done");

// The paid location requests read (zella_location_requests): null when it failed or was refused, so the list says
// requests waiting for approval can't be shown, never nothing (UX-1)
export const requestsNotice = (requests) => (!Array.isArray(requests?.items)
  ? "Paid location requests couldn't load, so any waiting for approval aren't shown here." : "");

// A read that failed (nothing was asked to change, so nothing is said about saving)
export function readErrorWords(code, terms = {}) {
  return outcomeUnknown(code) ? "Couldn't reach the server. Check your connection and try again." : errorWords(code, terms);
}
