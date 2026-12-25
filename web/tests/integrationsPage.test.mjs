// Settings, Integrations (D-387; the owner approved the drawing on 25 Dec 2026): its rules without a browser. The services and their order, every status rule (a read that failed
// is said, never shown as "not connected"), the figures, the filters, the words of the activity lines, the limits, and what the page asks the server (with answers put in here).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { integrationsApi } from "../src/settings/crm/integrationsApi.js";
import * as m from "../src/settings/crm/integrationsModel.js";
import { crmRows, requestRows, requestsHidden } from "../src/admin/opsKit/opsWords.js";

const read = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const NOW = Date.parse("2026-12-25T18:00:00Z"), ago = (min) => new Date(NOW - min * 60000).toISOString();
const WORDS = { name: "Sophie", customer: "Client", customers: "Clients", appointment: "Appointment", appointments: "Appointments" };
const services = (orders = true) => m.servicesFor({ orders, words: WORDS }), svc = (key) => services().find((s) => s.key === key);
const status = (key, src) => m.statusOf(svc(key), src), card = (key, src, opts = {}) => m.cardOf(svc(key), status(key, src), { now: NOW, words: WORDS, ...opts });
const MAILBOX = { route: "mailbox", active_route: "mailbox", mailbox_provider: "gmail", mailbox_status: "connected", mailbox_account: "hello@example.test", mailbox_connected_at: "2026-12-03T15:00:00Z", fallback: { from_name: "Example Salon", reply_to: "hello@example.test" } };
// everything read, nothing connected
const NONE = { calendars: [], mail: { route: null, fallback: {} }, google: { has_key: false, enabled: false }, other: [], forms: [], profile: { status: "not_connected", link: null } };

test("the services, in the owner's order; no WhatsApp (D-39); Shopify only when the industry takes orders", () => {
  assert.deepEqual(services().map((s) => s.name), ["Google Calendar", "Outlook Calendar", "Gmail", "Outlook", "Your own domain", "Google Ads", "Website form", "Website chat", "Facebook and Instagram", "Google Business Profile", "Shopify", "Export records", "Import clients", "HubSpot"]);
  assert.equal(services(false).some((s) => s.key === "shopify"), false); assert.equal(m.servicesFor().some((s) => s.key === "shopify"), false);
  for (const s of services()) assert.doesNotMatch(`${s.key} ${s.name} ${s.what}`, /whats\s?app|messag/i, s.name);
  assert.deepEqual(m.KINDS, ["All", "Calendar", "Email", "Leads", "Reviews", "Your data"]);
  // the business's own word for its customers
  assert.equal(m.servicesFor({ words: { customer: "Patient", customers: "Patients" } }).find((s) => s.key === "import").name, "Import patients");
  // Zella Voice's own features keep the app's icons; the others have their logo file
  assert.deepEqual(services().filter((s) => !s.logo).map((s) => s.key), ["own_domain", "website_form", "website_chat", "export", "import"]);
  const files = new Set(services().flatMap((s) => s.logo ?? [])), logo = read("settings/crm/BrandLogo.jsx");
  for (const f of files) assert.match(logo, new RegExp(`assets/brands/${f}\\.svg`), f);
});

test("a calendar: not connected, connected, or the sign in ended; the provider's own error is never shown", () => {
  assert.equal(status("google_calendar", NONE).state, "off");
  const src = { calendars: [{ provider: "google", status: "active", account_email: "o@example.test", connected_at: "2026-12-02T15:00:00Z", last_pushed_at: ago(2), last_pulled_at: ago(17), last_error: null }] };
  const on = card("google_calendar", src); assert.equal(on.state, "on"); assert.equal(on.note, "Synced 2 minutes ago"); assert.equal(on.verb, "Manage"); assert.equal(on.lit, true); assert.equal(on.t, "success");
  assert.equal(status("outlook_calendar", src).state, "off", "the other provider's row is not this one's");
  const bad = card("google_calendar", { calendars: [{ provider: "google", status: "error", last_error: "invalid_grant: Token has been expired or revoked." }] });
  assert.equal(bad.state, "bad"); assert.equal(bad.verb, "Reconnect"); assert.equal(bad.t, "warning"); assert.equal(bad.said, "Action required"); assert.equal(bad.note, "Sign in again to keep syncing");
  assert.doesNotMatch(JSON.stringify([bad.note, bad.problem, m.stripOf(bad, NOW), m.factsOf(bad, { zone: "America/Chicago", now: NOW })]), /invalid_grant|Token/);
  // a sync that failed once while still signed in: connected, with the problem in words
  const slow = card("google_calendar", { calendars: [{ provider: "google", status: "active", last_error: "503 backendError" }] });
  assert.equal(slow.state, "on"); assert.deepEqual(m.factsOf(slow, { zone: "America/Chicago", now: NOW }).at(-1), ["Last problem", "The last sync didn't finish."]);
  assert.equal(status("google_calendar", { calendars: [{ provider: "google", status: "disconnected" }] }).state, "off");
});

test("email: the mailbox that is connected, the other one not, and a domain that is verified, waiting or failed", () => {
  assert.equal(card("gmail", { mail: MAILBOX }).state, "on"); assert.equal(card("gmail", { mail: MAILBOX }).note, "hello@example.test");
  assert.equal(status("outlook_mail", { mail: MAILBOX }).state, "off"); assert.equal(status("own_domain", { mail: MAILBOX }).state, "off");
  const lost = card("gmail", { mail: { ...MAILBOX, mailbox_status: "needs_reconnect" } }); assert.equal(lost.state, "bad"); assert.match(lost.problem, /^Gmail no longer lets Zella Voice send/);
  assert.equal(status("outlook_mail", { mail: { ...MAILBOX, mailbox_provider: "outlook" } }).state, "on");
  const domain = (domain_status) => card("own_domain", { mail: { route: "domain", address: "hello@example.test", domain: "example.test", domain_status, fallback: {} } });
  assert.equal(domain("verified").state, "on"); assert.equal(domain("failed").state, "bad"); assert.equal(domain("failed").verb, "Manage", "a domain is put right on its page, not by a sign in");
  assert.equal(domain("pending").state, "wait"); assert.equal(domain("pending").note, "Waiting for your DNS records"); assert.equal(domain("pending").lit, false);
});

test("leads: Google Ads, the website form, the chat box and Facebook and Instagram", () => {
  assert.equal(status("google_ads", NONE).state, "off"); assert.equal(status("google_ads", { google: { has_key: true, enabled: false } }).state, "off");
  assert.equal(card("google_ads", { google: { has_key: true, enabled: true, last_lead_at: ago(900), leads_30d: 9 } }).note, "9 leads in 30 days");
  assert.equal(card("google_ads", { google: { has_key: true, enabled: true, leads_30d: 0 } }).note, "Waiting for the first lead");
  assert.equal(card("google_ads", { google: { has_key: true, enabled: true, last_lead_at: ago(9), leads_30d: 1 } }).note, "1 lead in 30 days");
  assert.equal(status("website_form", NONE).state, "off");
  assert.equal(status("website_form", { forms: [{ enabled: false }] }).state, "paused"); assert.equal(card("website_form", { forms: [{ enabled: false }] }).said, "Turned off");
  const form = card("website_form", { forms: [{ enabled: true, allowed_origins: ["https://www.example.test"] }, { enabled: false }] }, { leads: { website_form: 14 } });
  assert.equal(form.state, "on"); assert.equal(form.note, "14 leads in 30 days"); assert.deepEqual([form.forms, form.active, form.sites], [2, 1, ["www.example.test"]]);
  // the chat box has no status of its own: leads that arrived say it works; without them nothing is claimed, least of all "not connected"
  assert.equal(status("website_chat", { leads: { website_chat: 5 } }).state, "on");
  for (const leads of [undefined, {}, { website_chat: 0 }]) { const c = card("website_chat", { leads }); assert.equal(c.state, "none"); assert.equal(c.said, "Status not shown"); assert.equal(c.verb, "View"); assert.equal(c.lit, false); }
  // set up by the Zella Voice team: Request until a record exists
  const meta = card("facebook_instagram", NONE); assert.equal(meta.state, "ask"); assert.equal(meta.verb, "Request"); assert.deepEqual(m.actionsOf(meta), { ask: true });
  assert.equal(status("facebook_instagram", { other: [{ provider: "meta_lead_ads", status: "active" }] }).state, "on");
  assert.equal(status("facebook_instagram", { other: [{ provider: "Instagram", status: "inactive" }] }).state, "paused");
  assert.equal(card("facebook_instagram", { other: [{ provider: "facebook", status: "error", last_error: "OAuthException 190" }] }).verb, "Manage");
  assert.equal(status("facebook_instagram", { other: [{ provider: "meta", status: "disconnected" }, { provider: "meta_whatsapp", status: "active" }] }).state, "ask", "messaging is not lead ads");
});

test("Google Business Profile reads as the Reviews page does; Shopify from its store record", () => {
  const link = { title: "Example Salon", verification: "google_sign_in" };
  assert.equal(status("google_business_profile", NONE).state, "off"); assert.equal(status("google_business_profile", { profile: { status: "disconnected", link } }).state, "off");
  const on = card("google_business_profile", { profile: { status: "connected", link, google_email: "o***@example.test" } }); assert.equal(on.state, "on"); assert.equal(on.note, "Example Salon");
  assert.equal(card("google_business_profile", { profile: { status: "connected", link: null } }).note, "Choose your profile");
  assert.equal(status("google_business_profile", { profile: { status: "needs_reconnect", link } }).state, "bad");
  assert.equal(status("google_business_profile", { profile: { status: "not_connected", link: { title: "Typed", verification: "unverified" } } }).state, "bad");
  assert.equal(status("shopify", NONE).state, "off"); assert.equal(status("shopify", { other: [{ provider: "shopify", integration_type: "store", status: "active" }] }).state, "on");
  assert.equal(status("shopify", { other: [{ provider: "other_store", integration_type: "store", status: "error" }] }).state, "bad");
  assert.equal(status("export").state, "open"); assert.equal(card("export").note, "Clients, calls, appointments"); assert.equal(status("import").state, "soon"); assert.equal(card("hubspot").verb, null);
});

test("a read that failed is said: never 'not connected', never counted", () => {
  for (const [key, source] of [["google_calendar", "calendars"], ["outlook_calendar", "calendars"], ["gmail", "mail"], ["outlook_mail", "mail"], ["own_domain", "mail"], ["google_ads", "google"], ["website_form", "forms"], ["facebook_instagram", "other"], ["google_business_profile", "profile"], ["shopify", "other"]]) {
    const src = { ...NONE }; delete src[source];
    const c = card(key, src); assert.equal(c.state, "unknown", key); assert.equal(c.said, "Status didn't load"); assert.equal(c.verb, "Try again"); assert.equal(c.note, "Status didn't load");
    assert.deepEqual(m.actionsOf(c), { retry: true }); assert.equal(m.stripOf(c)[2], "This status didn't load."); assert.deepEqual(m.factsOf(c, { zone: "UTC", now: NOW }), []);
  }
  assert.equal(status("google_ads", { google: {} }).state, "unknown", "an answer without the status isn't read as none");
  const cards = m.cardsFor(services(), { ...NONE, google: undefined }, { now: NOW, words: WORDS }), f = m.figures(cards);
  assert.equal(f.known, false); assert.equal(m.addable(cards).some((c) => c.key === "google_ads"), false, "not offered as something to connect either");
});

test("the figures: n of m counts what can be connected, not what isn't available yet and not Export", () => {
  const all = m.figures(m.cardsFor(services(), NONE, { now: NOW, words: WORDS }));
  assert.deepEqual([all.known, all.connected, all.of, all.attention, all.percent], [true, 0, 11, 0, 0]); assert.equal(all.connectedNote, "11 more you can connect"); assert.equal(all.attentionNote, "Nothing needs attention");
  assert.equal(m.figures(m.cardsFor(services(false), NONE, { now: NOW, words: WORDS })).of, 10, "no Shopify, one fewer");
  const src = { ...NONE, calendars: [{ provider: "google", status: "active" }, { provider: "outlook", status: "error" }], mail: MAILBOX, forms: [{ enabled: true }], leads: { website_chat: 3 } };
  const f = m.figures(m.cardsFor(services(), src, { now: NOW, words: WORDS, leads: src.leads }));
  assert.deepEqual([f.connected, f.of, f.attention, f.more, f.percent], [4, 11, 1, 6, 36]); assert.equal(f.attentionNote, "Outlook Calendar"); assert.equal(f.connectedNote, "6 more you can connect");
  assert.deepEqual(m.needAttention(m.cardsFor(services(), src, { now: NOW })).map((c) => c.name), ["Outlook Calendar"]);
});

test("the kind filter, the search, and what Add integration lists", () => {
  const cards = m.cardsFor(services(), { ...NONE, mail: MAILBOX }, { now: NOW, words: WORDS });
  assert.equal(m.shown(cards).length, 14); assert.deepEqual(m.shown(cards, "Calendar").map((c) => c.key), ["google_calendar", "outlook_calendar"]);
  assert.deepEqual(m.shown(cards, "Email").map((c) => c.name), ["Gmail", "Outlook", "Your own domain"]); assert.deepEqual(m.shown(cards, "Reviews").map((c) => c.key), ["google_business_profile"]);
  assert.deepEqual(m.shown(cards, "Your data").map((c) => c.key), ["shopify", "export", "import"]); assert.equal(m.shown(cards, "Leads").length, 4);
  assert.deepEqual(m.shown(cards, "All", "  GOOGLE ").map((c) => c.name), ["Google Calendar", "Google Ads", "Google Business Profile"]);
  assert.deepEqual(m.shown(cards, "Calendar", "outlook").map((c) => c.key), ["outlook_calendar"]); assert.deepEqual(m.shown(cards, "All", "zapier"), []);
  const add = m.addable(cards).map((c) => c.key); assert.equal(add.includes("gmail"), false, "connected"); assert.equal(add.includes("export"), false); assert.equal(add.includes("hubspot"), true, "listed with Not available yet");
});

test("the server's figures: a number that isn't one is left out, never 0", () => {
  assert.equal(m.overviewOf(null), null); assert.equal(m.overviewOf("x"), null); assert.equal(m.overviewOf([]), null);
  assert.equal(m.overviewOf({}).leads, null); assert.equal(m.overviewOf({ leads_30d: { total: null } }).leads, null); assert.equal(m.leadsFigure(null), null);
  const o = m.overviewOf({ leads_30d: { total: 28, by_source: [{ source: "website_form", count: 14 }, { source: "google_ads", count: 9 }, { source: "website_chat", count: 5 }, { source: "x", count: "many" }] }, last_sync: { at: ago(2), service: "google_calendar" }, activity: [{ at: ago(2), kind: "lead" }, { at: "never" }, null], other_crm: " Vagaro " });
  assert.deepEqual(m.leadsFigure(o.leads), { value: "28", note: "Website form 14, Google Ads 9, Website chat 5" }); assert.deepEqual(o.leads.byService, { website_form: 14, google_ads: 9, website_chat: 5 });
  assert.equal(o.activity.length, 1); assert.equal(o.otherCrm, "Vagaro"); assert.deepEqual(m.lastSyncFigure(o.lastSync, NOW), { value: "2 minutes", unit: "ago", note: "Google Calendar" });
  assert.deepEqual(m.leadsFigure(m.overviewOf({ leads_30d: { total: 0, by_source: [] } }).leads), { value: "0", note: "No leads yet" });
  const none = m.overviewOf({ leads_30d: { total: 0 }, last_sync: null, activity: [], other_crm: null }); assert.equal(none.lastSync, null); assert.equal(none.otherCrm, null); assert.equal(m.lastSyncFigure(none.lastSync), null);
  assert.deepEqual(m.lastSyncFigure({ at: ago(0), service: "nobody_knows" }, NOW), { value: "Just now", unit: "", note: "A connected service" });
  // the server's own names for where a lead came from read as words
  assert.equal(m.sourceName("website"), "Website form"); assert.equal(m.sourceName("phone"), "Phone calls"); assert.equal(m.sourceName("trade_show"), "Trade show");
});

test("activity lines in words; an unknown kind or service never shows its key", () => {
  const line = (a) => m.activityLine(a, WORDS);
  assert.deepEqual([line({ kind: "calendar_synced", service: "google_calendar", count: 3 }).title, line({ kind: "calendar_synced", service: "google_calendar", count: 3 }).sub], ["Google Calendar synced", "3 appointments added to your calendar"]);
  assert.equal(line({ kind: "calendar_synced", service: "outlook_calendar", count: 1 }).sub, "1 appointment added to your calendar"); assert.equal(line({ kind: "calendar_synced", service: "google_calendar", count: 0 }).sub, "Your calendar is up to date");
  const stopped = line({ kind: "calendar_error", service: "outlook_calendar", detail: "invalid_grant" }); assert.equal(stopped.title, "Outlook Calendar stopped syncing"); assert.equal(stopped.tint, "warning"); assert.doesNotMatch(JSON.stringify(stopped), /invalid_grant/);
  assert.equal(line({ kind: "lead", service: "website_form", count: 1, detail: "Mia Example, highlights" }).title, "New lead from your website form"); assert.equal(line({ kind: "lead", service: "website_form", detail: "Mia Example, highlights" }).sub, "Mia Example, highlights");
  assert.equal(line({ kind: "lead", service: "google_ads", count: 3 }).title, "3 new leads from Google Ads"); assert.equal(line({ kind: "lead", service: "website_chat" }).title, "New lead from your website chat");
  assert.equal(line({ kind: "review", service: "google_business_profile", detail: "5 stars from Ana Example" }).title, "New Google review"); assert.equal(line({ kind: "connected", service: "gmail" }).title, "Gmail connected"); assert.equal(line({ kind: "disconnected", service: "shopify" }).title, "Shopify disconnected");
  // what the server adds is shown only when it reads as words: never an id, a key, an address or a provider's error
  for (const detail of ["lead_id=42", "3f2a9c1e-7b1d-4c2a-9e0f-112233445566", "https://example.test/x", "a_raw_key", "{\"error\":1}", "x".repeat(121), 42]) assert.equal(line({ kind: "lead", service: "google_ads", detail }).sub, "", String(detail));
  for (const a of [{ kind: "token_rotated", service: "gmail" }, { kind: "lead", service: "sales_force_9" }, { kind: "weird_kind", service: "weird_service", detail: "raw_detail" }, {}, null]) {
    const l = line(a); assert.ok(l.title && l.icon && l.tint); assert.doesNotMatch(JSON.stringify(l), /_|token|weird|sales|undefined|null"/, JSON.stringify(a));
  }
  assert.equal(line({ kind: "token_rotated", service: "gmail" }).title, "Activity on Gmail"); assert.equal(line({ kind: "lead", service: "sales_force_9" }).title, "New lead from a connected service"); assert.equal(line({}).title, "Activity on a connected service");
  assert.deepEqual(m.activityFor([{ service: "gmail" }, { service: "shopify" }], "gmail"), [{ service: "gmail" }]); assert.deepEqual(m.activityFor(undefined, "gmail"), []);
});

test("the side panel: the strip, the facts, what it does, and which button does what", () => {
  const src = { calendars: [{ provider: "google", status: "active", account_email: "o@example.test", connected_at: "2026-12-02T15:00:00Z", last_pushed_at: ago(2) }] }, on = card("google_calendar", src);
  assert.deepEqual(m.stripOf(on, NOW), ["success", "check_circle", "Connected and working. Synced 2 minutes ago."]);
  assert.deepEqual(m.factsOf(on, { zone: "America/Chicago", now: NOW }), [["Account", "o@example.test"], ["Connected on", "Dec 2, 2026"], ["Last sync", "2 minutes ago"]]);
  assert.equal(m.stripOf(card("google_calendar", { calendars: [{ provider: "google", status: "active" }] }), NOW)[2], "Connected. No sync yet.", "working is said only once it has synced");
  // a calendar's sign in starts and stops in the panel; the rest keeps its page
  assert.deepEqual(m.actionsOf(on), { start: null, stop: true }); assert.deepEqual(m.actionsOf(card("outlook_calendar", src)), { start: "Connect", stop: false });
  assert.deepEqual(m.actionsOf(card("google_calendar", { calendars: [{ provider: "google", status: "error" }] })), { start: "Reconnect", stop: true });
  assert.deepEqual(m.actionsOf(card("gmail", NONE)), { go: "Set up" }); assert.deepEqual(m.actionsOf(card("gmail", { mail: MAILBOX })), { go: "Manage" }); assert.deepEqual(m.actionsOf(card("export")), { go: "Open export" }); assert.deepEqual(m.actionsOf(card("hubspot")), {});
  assert.deepEqual(m.actionsOf(card("gmail", { mail: { ...MAILBOX, mailbox_status: "expired" } })), { go: "Reconnect" });
  for (const [key, to] of [["gmail", "settings/messages/business-email"], ["own_domain", "settings/messages/business-email"], ["google_ads", "settings/integrations/available"], ["website_form", "settings/leads"], ["google_business_profile", "reviews"], ["shopify", "settings/integrations/available"], ["export", "settings/crm/export"], ["google_calendar", "settings/calendar/connections"]]) assert.equal(svc(key).to, to, key);
  // a business has one calendar: connecting the other one says which is disconnected
  const cards = m.cardsFor(services(), src, { now: NOW }); assert.equal(m.replaces(cards.find((c) => c.key === "outlook_calendar"), cards), "Google Calendar"); assert.equal(m.replaces(cards[0], cards), null);
  assert.equal(m.replaces(m.cardsFor(services(), NONE, { now: NOW })[1], m.cardsFor(services(), NONE, { now: NOW })), null);
  // three short lines for every service that has a panel, in the business's own words and with its receptionist's own name
  for (const s of services().filter((x) => x.fixed !== "soon")) { const lines = m.doesFor(s, WORDS); assert.equal(lines.length, 3, s.name); for (const [icon, tint, text] of lines) { assert.ok(icon && tint); assert.ok(text.length <= 80, text); assert.doesNotMatch(text, /[-–—]/, text); } }
  assert.equal(m.doesFor(svc("google_calendar"), WORDS)[0][2], "Reads when you are busy, so Sophie never books over it"); assert.match(m.doesFor(svc("shopify"), WORDS)[0][2], /^Sophie tells callers/);
  assert.equal(m.stripOf(card("website_chat", { leads: { website_chat: 5 } }), NOW)[2], "Receiving leads. 5 leads in 30 days."); assert.match(m.stripOf(card("website_chat", {}))[2], /no status of its own/);
  assert.match(m.stripOf(card("gmail", { mail: MAILBOX }))[2], /^Customer emails come from hello@example\.test through Gmail/);
  assert.equal(m.connectProblem("provider_not_configured", "outlook"), "Outlook calendars can't be connected yet: Zella Voice's connection with Microsoft isn't set up. Contact Zella Voice support.");
  assert.equal(m.connectProblem("not_allowed", "google"), "Only owners and admins can connect a calendar."); assert.equal(m.connectProblem(undefined, "google"), "The calendar sign in couldn't be started. Try again.");
});

test("Using another CRM: the choices, the name's limit of 60; a request's limit of 500", () => {
  assert.deepEqual(m.CRM_CHOICES, ["None", "HubSpot", "Square Appointments", "Vagaro", "Jobber", "Housecall Pro", "ServiceTitan", "Salesforce", "Another one"]); assert.equal(m.CRM_LIMIT, 60); assert.equal(m.REQUEST_LIMIT, 500);
  assert.deepEqual(m.crmPick(null), { choice: "None", other: "" }); assert.deepEqual(m.crmPick("Vagaro"), { choice: "Vagaro", other: "" }); assert.deepEqual(m.crmPick("Acme CRM"), { choice: "Another one", other: "Acme CRM" });
  assert.deepEqual(m.crmName("None"), { name: null }); assert.deepEqual(m.crmName("Jobber", "ignored"), { name: "Jobber" }); assert.deepEqual(m.crmName("Another one", "  Acme CRM "), { name: "Acme CRM" });
  assert.equal(m.crmName("Another one", "   ").problem, "Enter the name of your CRM."); assert.deepEqual(m.crmName("Another one", "x".repeat(60)), { name: "x".repeat(60) }); assert.equal(m.crmName("Another one", "x".repeat(61)).problem, "Use 60 characters or fewer.");
  assert.ok(m.crmName("Made up").problem);
  assert.equal(m.requestProblem("  "), "Tell us which service you need."); assert.equal(m.requestProblem("x".repeat(500)), null); assert.equal(m.requestProblem("x".repeat(501)), "Use 500 characters or fewer."); assert.equal(m.requestProblem(m.META_REQUEST), null);
});

test("what the page asks the server: each status on its own, and saved or sent only once the server says so", async () => {
  const calls = [], table = (name) => { const q = { name, select: () => q, eq: () => q, neq: () => q }; return q; };
  const make = (answers) => integrationsApi({ db: { from: table, functions: { invoke: async (name, o) => { calls.push([name, o.body]); return answers.invoke ?? { data: { url: "https://accounts.example.test/start" } }; } } },
    read: async (q) => { calls.push([q.name]); if (answers[q.name] instanceof Error) throw answers[q.name]; return answers[q.name] ?? []; },
    ask: async (name, args) => { calls.push([name, args]); if (answers[name] instanceof Error) throw answers[name]; return name in answers ? answers[name] : name === "zella_website_forms" ? [] : {}; } });
  // one failed read: its services say so, every other answer is kept
  const got = await make({ zella_google_lead_status: new Error("Your role can't change this. Ask an owner or admin."), calendar_connections: [{ provider: "google", status: "active" }] }).statuses("b1");
  assert.deepEqual(got.failed, ["google"]); assert.equal(got.error, "Your role can't change this. Ask an owner or admin."); assert.deepEqual(Object.keys(got.src), ["calendars", "mail", "other", "caps", "forms", "profile"]);
  assert.equal(m.statusOf(svc("google_ads"), got.src).state, "unknown"); assert.equal(m.statusOf(svc("google_calendar"), got.src).state, "on");
  assert.deepEqual(calls.filter(([n]) => n.startsWith("zella_")).map(([n, a]) => [n, a]), ["zella_business_email_status", "zella_google_lead_status", "zella_capabilities", "zella_website_forms", "zella_google_profile_status"].map((n) => [n, { p_business_id: "b1" }]));
  assert.deepEqual((await make({ integrations: new Error("x"), calendar_connections: new Error("x") }).statuses("b1")).failed, ["calendars", "other"]);
  // the page's own reads, by the contract of sql/zella_integrations_page.sql
  calls.length = 0; const api = make({ zella_integrations_overview: { leads_30d: { total: 2, by_source: [] }, last_sync: null, activity: [], other_crm: null }, zella_other_crm_save: { other_crm: "Vagaro" }, zella_integration_request: { ticket_id: "t1" } });
  assert.equal((await api.overview("b1")).leads.total, 2); assert.equal(await api.saveCrm("b1", "Vagaro"), "Vagaro"); assert.equal(await api.request("b1", "Zapier"), "t1"); await api.stopCalendar("b1"); assert.equal(await api.startCalendar("b1", "outlook"), "https://accounts.example.test/start");
  assert.deepEqual(calls, [["zella_integrations_overview", { p_business_id: "b1" }], ["zella_other_crm_save", { p_business_id: "b1", p_name: "Vagaro" }], ["zella_integration_request", { p_business_id: "b1", p_text: "Zapier" }], ["zella_calendar_disconnect", { p_business_id: "b1" }], ["calendar-connect", { action: "start", business_id: "b1", provider: "outlook" }]]);
  assert.equal(await make({ zella_other_crm_save: { other_crm: null } }).saveCrm("b1", null), null);
  // an answer that doesn't confirm is never shown as saved or sent; a missing function fails that one read only
  await assert.rejects(make({ zella_other_crm_save: {} }).saveCrm("b1", "Vagaro"), /didn't confirm/); await assert.rejects(make({ zella_integration_request: {} }).request("b1", "x"), /didn't confirm/); await assert.rejects(make({ zella_integrations_overview: null }).overview("b1"), /didn't answer/);
  await assert.rejects(make({ zella_integrations_overview: new Error("This isn't switched on for your workspace yet. Ask the Zella Voice team.") }).overview("b1"), /isn't switched on/);
  await assert.rejects(make({ invoke: { data: null, error: { context: { json: async () => ({ error: "rate_limited" }) } } } }).startCalendar("b1", "google"), /Too many attempts/);
  await assert.rejects(make({ invoke: { data: {}, error: null } }).startCalendar("b1", "google"), /couldn't be started/);
});

test("the page: read only without the right to change, the receptionist's own name, logos on the white tile, existing pages kept", () => {
  const tab = read("settings/crm/IntegrationsTab.jsx"), panels = read("settings/crm/IntegrationPanels.jsx"), logo = read("settings/crm/BrandLogo.jsx"), model = read("settings/crm/integrationsModel.js");
  assert.match(tab, /receptionistName\(w\)/); assert.match(logo, /tw:bg-\[var\(--zella-paper\)\]/); assert.doesNotMatch(tab + panels + logo, /WhatsApp/); assert.doesNotMatch(model.replace(/\/\/[^\n]*/g, ""), /WhatsApp/, "no card and no words for it; only the rule that keeps its records out of Facebook and Instagram");
  // Connect, Disconnect, Save and Send are off for somebody who can't change settings, and while the plan is unpaid (WriteButton)
  assert.match(panels, /off = !ctx\.edit \|\| Boolean\(busy\)/); assert.equal(panels.match(/<WriteButton[^>]*disabled=\{(off|!ctx\.edit \|\| busy[^}]*)\}/g)?.length, 4);
  assert.match(panels, /if \(busy \|\| !ctx\.edit\) return;/); assert.doesNotMatch(panels, /<Button[^>]*>(Disconnect|Save|Send request|Connect)</);
  // a success is said only after the server answered
  assert.match(panels, /await api\.request\(ctx\.w\.id, text\.trim\(\)\); setText\(""\); ctx\.onNotice\(/); assert.match(panels, /await api\.saveCrm\(ctx\.w\.id, now\.name\); ctx\.onNotice\(/);
  // destructive: asked first, with what stops
  assert.match(panels, /title=\{`Disconnect \$\{card\.name\}\?`\}/); assert.match(panels, /stops reading its busy times/); assert.match(panels, /is disconnected once \{card\.name\} is connected/);
  // the failed reads say so and offer Try again; the page's own figures never read a failed answer as 0
  assert.match(tab, /title="Some connections didn't load"/); assert.match(tab, /said=\{f\.known \? null : "Not available"\}/); assert.match(tab, /value=\{wait \? "…" : lead\?\.value\}/); assert.match(panels, /\{what\} didn&apos;t load/);
  // the sign in still comes back to the page that finishes it, and the old tab's exports are gone
  assert.match(read("BusinessSettings.jsx"), /page\("connections", "Calendar connections", \(\) => <CalendarConnections w=\{w\} \/>\)/); assert.doesNotMatch(tab, /export function serviceRows|Connected by Zella Voice/);
});

test("admin, Operations, Integrations: the CRMs businesses use and their requests, each opening its ticket in Support", () => {
  assert.deepEqual(crmRows({ other_crms: [{ name: "Vagaro", businesses: 2 }, { name: " HubSpot ", businesses: "4" }, { name: "Jobber", businesses: 2 }, { name: "", businesses: 9 }, { name: "Zero", businesses: 0 }, { name: "Bad", businesses: "x" }, null] }),
    [{ name: "HubSpot", businesses: 4 }, { name: "Jobber", businesses: 2 }, { name: "Vagaro", businesses: 2 }]);
  assert.deepEqual(crmRows(null), []); assert.deepEqual(requestRows({ requests: [{ ticket_id: "t1" }, { text: "no ticket" }, null] }), [{ ticket_id: "t1" }]); assert.deepEqual(requestRows({}), []);
  const tab = read("admin/opsKit/IntegrationsTab.jsx"), ops = read("admin/opsKit/OperationsPage.jsx"), dash = read("OwnerDashboard.jsx"), support = read("SupportTickets.jsx");
  assert.match(tab, /rpc\("zella_admin_integration_asks"\)/); assert.match(tab, /title="Other CRMs businesses use"/); assert.match(tab, /title="Integration requests"/); assert.doesNotMatch(tab, />New</, "the New mark was the drawing's only");
  assert.ok(tab.indexOf("<Asks ") < tab.indexOf('title="Asked for and connected"'), "above the table that was there"); assert.match(tab, /load\.error \? <ErrorNote error=\{`Could not load this: \$\{load\.error\}`\} onRetry=\{load\.reload\} \/>/);
  assert.match(tab, /\{onOpenTicket && <Button[^>]*onClick=\{\(\) => onOpenTicket\(r\.ticket_id\)\}>Open<\/Button>\}/); assert.match(ops, /<IntegrationsTab onOpenBusiness=\{onOpenBusiness\} onOpenTicket=\{onOpenTicket\} \/>/);
  assert.match(dash, /const openTicket = allowed\(navItem\("Support"\)\) \? \(id\) => \{ setTicketToStart\(null\); setTicketToOpen\(\{ id \}\); goTo\("Support"\); \} : null;/); assert.equal(dash.match(/openTicket=\{ticketToOpen\} onTicketTaken=\{\(\) => setTicketToOpen\(null\)\}/g)?.length, 2);
  assert.match(support, /useState\(openTicket\?\.id \?\? null\)/); assert.match(support, /if \(asked\.current\) onTicketTaken\?\.\(\);/); assert.match(support, /That ticket isn't among the newest tickets listed here\./);
});

// CodeAnt on #1021: the notes are support tickets, so the server sends them only to an admin with Support access and says when it left them out
test("an admin without Support access is told why the requests aren't shown, never that there are none", () => {
  assert.equal(requestsHidden({ other_crms: [], requests_hidden: true }), true);
  assert.equal(requestsHidden({ other_crms: [] }), true, "no list at all is not an empty list");
  assert.equal(requestsHidden({ other_crms: [], requests_hidden: false, requests: [] }), false);
  assert.equal(requestsHidden({ other_crms: [], requests: [{ ticket_id: "t1" }] }), false);
  const tab = readFileSync(new URL("../src/admin/opsKit/IntegrationsTab.jsx", import.meta.url), "utf8");
  assert.match(tab, /requestsHidden\(load\.data\) \? <Muted>You need Support access to see integration requests\.<\/Muted> : requests\.length \?/);
});

// CodeAnt on #1021, the other half: a business's page (business_detail) listed ticket subjects with businesses.view alone, and an
// integration request's subject holds the start of its note
test("a business's Support tab names a ticket by its category when the server left the subject out, and says why", async () => {
  const { ticketTitle } = await import("../src/supportLabels.js");
  assert.equal(ticketTitle({ subject: "Integration request: Zapier", category: "other" }, true), "Integration request: Zapier");
  assert.equal(ticketTitle({ subject: "", category: "other" }, true), "No subject");
  assert.notEqual(ticketTitle({ subject: "Integration request: Zapier", category: "billing" }, false), "Integration request: Zapier");
  assert.doesNotMatch(ticketTitle({ subject: "Integration request: Zapier", category: "billing" }, false), /Zapier/);
  assert.equal(ticketTitle({ category: null }, false), "Support ticket");
  const tab = read("business/SupportTab.jsx");
  // with no answer from the server only an admin with Support access sees them (CodeAnt on #1025; web/tests/ticketWords.test.mjs has every case)
  assert.match(tab, /const words = ticketSubjectsMayShow\(data\.ticketSubjectsShown, can\);/);
  // the sentence has one source for every screen that says it (copy/ticketWords.js; the Activity list, Audit logs and the bell read it there too)
  const { TICKET_WORDS_NEED_SUPPORT } = await import("../src/copy/ticketWords.js");
  assert.equal(TICKET_WORDS_NEED_SUPPORT, "You need Support access to see what a ticket says.");
  assert.match(tab, /import \{ TICKET_WORDS_NEED_SUPPORT, ticketSubjectsMayShow \} from "\.\.\/copy\/ticketWords\.js";/);
  assert.match(tab, /\$\{words \? "Answering, assigning and notes happen in Support\." : TICKET_WORDS_NEED_SUPPORT\}/);
  assert.doesNotMatch(tab, /You need Support access to see what a ticket says/, "never written a second time");
  assert.doesNotMatch(tab, /t\.subject \|\| "No subject"/, "the subject is shown only through ticketTitle");
  const detail = readFileSync(new URL("../supabase/functions/owner-provision-business/detail.ts", import.meta.url), "utf8");
  // one rule for the ticket list's subjects and the activity's entries about a ticket (ticket_words.ts)
  assert.match(detail, /const ticketWords = can\.has\(TICKET_WORDS_PERMISSION\);/);
  assert.match(readFileSync(new URL("../supabase/functions/owner-provision-business/ticket_words.ts", import.meta.url), "utf8"), /export const TICKET_WORDS_PERMISSION = "support\.manage";/);
  assert.match(detail, /ticketSubjectsShown: ticketWords/);
});
