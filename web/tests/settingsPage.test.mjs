// The Settings page (D-385): which tab or page an address opens for each role, whether the business is open, and that its saving buttons know the payment stop.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { chrome, renderInChrome } from "./render/renderInChrome.mjs";
import { settingsFor } from "../src/settings/settingsAccess.js";
import * as m from "../src/settings/crm/settingsModel.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8"), DIR = new URL("../src/settings/crm/", import.meta.url), FILES = readdirSync(DIR).filter((f) => f.endsWith(".jsx"));
// the real registry, read from its source: a page's render is a tab's name, or drawn (any function)
const REAL = [...src("BusinessSettings.jsx").matchAll(/\{ key: "([a-z]+)", label: "([^"]+)", icon: "[a-z_]+", items: \[\n([\s\S]*?)\n    \] \}/g)].map(([, key, label, body]) => ({ key, label, items: [...body.matchAll(/^ {6}page\("([a-z-]+)", "([^"]+)", (?:"([a-z]+)"|\()/gm)].map(([, k, l, tab]) => ({ key: k, label: l, render: tab ?? (() => null) })) }));
const place = (role, section, sub) => { const p = m.placeOf(role, settingsFor(role, REAL.filter((c) => c.key !== "integrations" || role !== "manager")), section, sub); return [p.group?.key ?? p.tab, String(p.page?.key ?? null), Boolean(p.missing)].join(" "); };

test("every page of the registry opens for the owner: as its tab, or behind Back to a real tab, or in a group", () => {
  assert.ok(REAL.length === 16 && REAL.every((c) => c.items.length), "the registry is read whole");
  const tabs = m.TABS.map(([k]) => k);
  for (const c of REAL) for (const i of c.items) {
    const p = m.placeOf("owner", REAL, c.key, i.key); assert.ok(!p.missing, `${c.key}/${i.key}`);
    if (typeof i.render === "string") { assert.ok(tabs.includes(i.render), i.render); assert.deepEqual(p, { tab: i.render }); }
    else if (m.GROUPS[c.key]) assert.equal(p.group.key, c.key); else assert.ok(tabs.includes(p.tab), `${c.key}/${i.key} goes back to a tab, not ${p.tab}`);
  }
});
test("no address puts anybody on a tab, or behind Back to a tab, that their role doesn't have", () => {
  for (const role of ["owner", "admin", "manager", "staff", "viewer"]) { const tabs = m.tabsFor(role).map(([k]) => k), mine = settingsFor(role, REAL);
    for (const c of [...REAL, ...m.TABS.map(([key]) => ({ key, items: [] })), { key: "nothing", items: [] }]) for (const sub of [undefined, "nothing", ...c.items.map((i) => i.key)]) { const p = m.placeOf(role, mine, c.key, sub); assert.ok(p.tab ? tabs.includes(p.tab) : p.group && p.page, `${role} ${c.key}/${sub}: ${p.tab}`); } }
});
test("old addresses, the bare ones, and those a role can't open", () => {
  assert.equal(place("owner"), "business null false"); assert.equal(place("owner", "profile", "hours"), "hours null false"); assert.equal(place("owner", "phone"), "communication null false");
  assert.equal(place("owner", "calendar", "connections"), "integrations connections false", "Google and Outlook send the person back here"); assert.equal(place("owner", "messages", "business-email"), "communication business-email false");
  assert.equal(place("owner", "security", "privacy"), "security privacy false"); assert.equal(place("owner", "billing"), "billing plan false"); assert.equal(place("owner", "nothing"), "business null true"); assert.equal(place("owner", "profile", "nothing"), "business null true"); assert.equal(place("owner", "constructor"), "business null true");
  for (const at of [["integrations"], ["calendar"], ["calendar", "connections"], ["integrations", "available"]]) assert.equal(place("manager", ...at), "business null true", at.join("/")); assert.equal(place("manager", "calendar", "rules"), "hours rules false");
  const refused = (role, ...at) => Boolean(m.placeOf(role, settingsFor(role, REAL), ...at).refused); assert.equal(refused("manager", "integrations"), true); assert.equal(refused("manager", "calendar", "connections"), true); assert.equal(refused("manager", "nothing"), false); assert.equal(refused("staff", "hours"), true);
  for (const role of ["staff", "viewer"]) { assert.equal(place(role), "me profile false"); assert.equal(place(role, "hours"), "me profile true"); for (const at of [["notifications"], ["notifications", "history"]]) assert.equal(place(role, ...at), "notifications history false"); assert.equal(place(role, "help"), "help center false"); assert.deepEqual(m.tabsFor(role), []); }
});

const NY = "America/New_York", s = { hours: [1, 2, 3, 4, 5].map((weekday) => ({ weekday, opens: "09:00", closes: "18:00" })).concat([{ weekday: 5, opens: "18:00", closes: "02:00" }]), closures: [] }, at = (t, x = s) => { const o = m.openState(x, NY, new Date(t)); return o && `${o.open ? "open" : "closed"}: ${o.words}`; };
test("open or closed, on the business's clock: shifts past midnight, ranges that touch, holidays and clock changes", () => {
  assert.equal(at("2027-01-07T15:00Z"), "open: Closes at 6:00 PM"); assert.equal(at("2027-01-07T23:30Z"), "closed: Opens tomorrow at 9:00 AM");
  assert.equal(at("2027-01-08T20:00Z"), "open: Closes Saturday at 2:00 AM", "Friday's two ranges touch, so 6 PM isn't the end"); assert.equal(at("2027-01-09T05:30Z"), "open: Closes at 2:00 AM", "Friday's shift, on Saturday");
  assert.equal(at("2027-01-09T09:00Z"), "closed: Opens Monday at 9:00 AM"); assert.equal(at("2027-03-15T13:30Z"), "open: Closes at 6:00 PM", "daylight saving: 9:30 there");
  const closed = { ...s, closures: [{ starts_on: "2027-01-07", ends_on: "2027-01-08", opens: null, closes: null }] }; assert.equal(at("2027-01-07T15:00Z", closed), "closed: Opens Monday at 9:00 AM");
  assert.equal(at("2027-01-07T15:00Z", { ...s, closures: [{ starts_on: "2027-01-07", ends_on: "2027-01-07", opens: "10:00", closes: "14:00" }] }), "open: Closes at 2:00 PM");
  assert.equal(at("2027-01-07T15:00Z", { hours: [], closures: [] }), null, "not set is never called closed"); const all = { hours: [0, 1, 2, 3, 4, 5, 6].map((weekday) => ({ weekday, opens: "00:00", closes: "23:59" })), closures: [] }; assert.equal(at("2027-01-07T15:00Z", all), "open: Open 24 hours");
});
test("hours: totals, and what is asked before saving", () => {
  assert.equal(m.hoursWord(m.minutesOf([{ opens: "09:00", closes: "12:30" }, { opens: "22:00", closes: "02:00" }])), "7.5 hours"); assert.equal(m.hoursWord(60), "1 hour"); assert.deepEqual(m.rowsOf(m.weekOf(s.hours)), s.hours);
  assert.equal(m.hoursProblem({ ...m.weekOf([]), 1: [{ opens: "09:00", closes: "" }] }), "Monday: enter an opening and a closing time."); assert.equal(m.hoursProblem(m.weekOf(s.hours)), null);
});
test("the profile's phone and website as the database keeps them", () => {
  for (const [a, b] of [["(212) 555-0199", "+12125550199"], ["1 212 555 0199", "+12125550199"], ["+44 20 7946 0958", "+442079460958"], ["", ""], ["123", null], ["+1 555", null]]) assert.equal(m.phoneOf(a), b, a);
  assert.equal(m.webOf("salon.test"), "https://salon.test"); assert.equal(m.webOf("http://salon.test"), "http://salon.test"); assert.equal(m.webOf(" "), "");
});
test("services, messages, rules and sources in words", () => {
  assert.equal(m.serviceAnswer({ name: "Color", price: "From $180", duration_minutes: 90 }), "Color costs from $180 and takes 1 hour and 30 minutes. Would you like to book it?"); assert.equal(m.serviceAnswer({ name: "Color" }), "We offer Color. Would you like to book it?");
  const said = m.sampleOf("Hi {{first_name}}, your {{appointment}}.{{reschedule_line}} {{new_thing}}", { business: "B", appointment: "Visit" }); assert.equal(said, "Hi Ana, your visit. (new thing)");
  assert.deepEqual(["a".repeat(160), "a".repeat(161), "é".repeat(160), "ñ’".repeat(36)].map(m.smsParts), [1, 2, 1, 2]);
  assert.equal(m.ruleWhen({ source: "website", answer_equals: { new: "Yes" } }, [{ key: "new", question: "New client?" }]), "Source is website, New client? Yes"); assert.equal(m.ruleWhen({}), "All new leads"); assert.equal(m.ruleThen({ assign_to: "x", set_priority: "high" }, {}), "Assigned to a former staff member, high priority");
  assert.equal(m.keyOf("Are you new?", ["are_you_new"]), "are_you_new_2"); assert.match(m.keyOf("¿¿¿", []), /^[a-z0-9_]{1,40}$/);
  assert.deepEqual(m.sourceRows([..."aaabbccde"].map((x) => ({ source: x })), (k) => k), [["a", 3], ["b", 2], ["c", 2], ["Other sources", 2]]);
});
test("a payment stop: every button that saves is the one that knows it, the shared ones too, and what saves at once is off", () => {
  for (const f of FILES) assert.doesNotMatch(src(`settings/crm/${f}`), /<Button [^>]*(type="submit"|variant="destructive")/, f);
  assert.equal(src("settings/crm/parts.jsx").match(/<WriteButton /g).length, 3, "a card's Save, a panel's and a confirmation's");
  assert.match(src("settings/crm/SettingsHub.jsx"), /edit: manage && !stopped/); assert.match(src("settings/crm/LeadsTab.jsx"), /edit = ctx\.lead && !ctx\.stopped/);
  for (const f of FILES) for (const [tag] of src(`settings/crm/${f}`).matchAll(/<Switch [^>]*?(?:=>[^>]*?)*\/>/g)) if (/\{\.\.\.p\}/.test(tag) === false) assert.match(tag, /disabled=\{(off|!edit \|\| busy)\}/, `${f}: ${tag}`);
});
test("the shared save controls, open when the stop begins, can't save any more and say why", { skip: chrome ? false : "no Chrome installed" }, async () => {
  const shown = await renderInChrome(fileURLToPath(new URL("./render/settingsPaymentStop.entry.jsx", import.meta.url))); assert.equal(shown.crash, undefined, shown.crash);
  assert.deepEqual(shown, { card: [false, true, 0], panel: [false, true, 0], confirm: [false, true, 0], says: ["Changes are paused until the plan payment is made.", "Changes are paused until the plan payment is made."] });
});
test("a list saved as a whole is saved only over the one on screen, and the profile over what the database has now", () => {
  assert.match(src("settings/crm/ServicesTab.jsx"), /if \(!same\(\(await get\(ctx\.w\)\)\.services \?\? \[\], seen\)\)/); assert.match(src("settings/crm/HoursTab.jsx"), /if \(!same\(latest, form\.saved\)\)/); assert.match(src("settings/crm/settingsApi.js"), /p_fields: \{ \.\.\.now\.business, \.\.\.fields \}/);
});
test("a new website form is made once, with its websites: a refused or empty list makes none (review of #1013)", async () => {
  const code = src("settings/crm/settingsApi.js"), body = code.slice(code.indexOf("export async function createForm")).replace("export ", ""), make = new Function("ask", "words", `${body}; return createForm;`)(null, (x) => new Error(x));
  const run = async (answer) => { const sent = []; const call = async (fn, a) => { sent.push(fn); if (fn === "zella_clean_origins") { if (answer instanceof Error) throw answer; return answer; } assert.deepEqual(a.p_allowed_origins, answer); return "key"; }; await make("b", "Contact", ["https://a.test"], call).catch(() => sent.push("refused")); return sent; };
  assert.deepEqual(await run(["https://a.test"]), ["zella_clean_origins", "zella_create_website_form"]); assert.deepEqual(await run(new Error("BAD_ORIGIN")), ["zella_clean_origins", "refused"]); assert.deepEqual(await run([]), ["zella_clean_origins", "refused"]);
  assert.doesNotMatch(src("settings/crm/LeadsTab.jsx"), /zella_create_website_form|p_allowed_origins: \[\]/);
});
test("voice and AI vendors, keys and ids are never on the page", () => { for (const f of FILES) assert.doesNotMatch(src(`settings/crm/${f}`), /Cartesia|Vapi|Telnyx|public_key\}/, f); });
