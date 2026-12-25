// The Providers page's words (web/src/admin/providers.js): each outside service's status comes only from what the
// server reported (keys as added or not, health checks, switches), never green by default (UX-1).
import test from "node:test";
import assert from "node:assert/strict";
import { PROVIDERS, providerRow, providerRows, providerSummary, providerPath, providerFromPath, costWords } from "../src/admin/providers.js";

const secrets = (set) => Object.entries(set).map(([key, v]) => ({ key, set: v }));
const checklist = (set, on = {}) => ({ secrets: secrets(set), switches: Object.entries(on).map(([key, v]) => ({ key, on: v, saved: true })) });
const telnyx = PROVIDERS.find((p) => p.key === "telnyx");

test("every provider names its keys, what it does and where it is controlled", () => {
  for (const p of PROVIDERS) {
    assert.ok(p.name && p.what && p.icon, p.key);
    assert.ok(Array.isArray(p.keys) && (p.keys.length > 0 || p.kind !== "keys"), p.key);
    assert.ok(Array.isArray(p.controls), p.key);
    for (const c of p.controls) assert.ok(c.title && c.detail && c.path.startsWith("/"), `${p.key} ${c.title}`);
  }
  // every outside service Zella Voice uses, not only the ones it holds a key for (owner, 16 Dec 2026)
  for (const k of ["supabase", "telnyx", "vapi", "deepgram", "anthropic", "cartesia", "stripe", "resend", "n8n",
    "google", "microsoft", "google-business", "google-ads", "meta", "shopify"]) assert.ok(PROVIDERS.some((p) => p.key === k), k);
});

test("a provider whose keys are all added is Connected", () => {
  const r = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: true }) });
  assert.equal(r.status, "Connected");
  assert.equal(r.tone, "success");
});

test("no key added is Not connected, and says which", () => {
  const r = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: false }) });
  assert.equal(r.status, "Not connected");
  assert.equal(r.tone, "neutral");
  assert.match(r.needs, /Telnyx key not added/);
});

test("some keys added but not all needs attention", () => {
  const stripe = PROVIDERS.find((p) => p.key === "stripe");
  const r = providerRow(stripe, { checklist: checklist({ STRIPE_SECRET_KEY: true, STRIPE_WEBHOOK_SECRET: false }) });
  assert.equal(r.status, "Needs attention");
  assert.equal(r.tone, "warning");
  assert.match(r.needs, /webhook/i);
});

test("a key the server didn't report is Not known, never Connected or Not connected", () => {
  const cartesia = PROVIDERS.find((p) => p.key === "cartesia");
  const r = providerRow(cartesia, { checklist: checklist({ TELNYX_API_KEY: true }) });
  assert.equal(r.status, "Not known");
  assert.equal(r.tone, "neutral");
  // nothing read at all: the page's alert says so once, so the row adds no sentence
  assert.equal(providerRow(telnyx, { checklist: null }).status, "Not known");
  assert.equal(providerRow(telnyx, { checklist: null }).needs, "");
});

test("a failing health check needs attention; a passing one is shown; with checks off health is unknown", () => {
  const set = checklist({ TELNYX_API_KEY: true }, { provider_checks_live: true });
  const down = providerRow(telnyx, { checklist: set, health: { providers: [{ provider: "telnyx", ok: false, detail: "timeout", checked_at: "2026-12-16T10:00:00Z" }] } });
  assert.equal(down.status, "Needs attention");
  assert.match(down.needs, /not answering/i);
  const up = providerRow(telnyx, { checklist: set, health: { providers: [{ provider: "telnyx", ok: true, checked_at: "2026-12-16T10:00:00Z" }] } });
  assert.equal(up.status, "Connected");
  assert.equal(up.health, "Answering");
  const off = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: true }, { provider_checks_live: false }), health: { providers: [{ provider: "telnyx", ok: false }] } });
  assert.equal(off.status, "Connected");
  assert.match(off.health, /off/i);
  // a provider Zella Voice doesn't check
  assert.match(providerRow(PROVIDERS.find((p) => p.key === "deepgram"), { checklist: checklist({}, { provider_checks_live: true }) }).health, /doesn't check/i);
});

test("a switched off service says so, without counting as needing the owner", () => {
  const r = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: true }, { sms_live: false, number_orders_enabled: false }) });
  assert.equal(r.status, "Connected");
  assert.ok(r.switches.some((s) => s.key === "sms_live" && s.on === false));
  assert.equal(r.needsYou, false);
});

test("the summary counts what it knows and says what it doesn't", () => {
  const rows = providerRows({ checklist: checklist({ TELNYX_API_KEY: true, VAPI_API_KEY: false }) });
  const s = providerSummary(rows);
  assert.equal(s.connected, rows.filter((r) => r.status === "Connected").length);
  assert.equal(s.total + s.elsewhere, PROVIDERS.length);
  assert.ok(s.unknown > 0);
  assert.equal(providerSummary(providerRows({ checklist: null })).connected, null);
});

test("costs: only the voice providers' estimate, only for the owners; otherwise said plainly", () => {
  const usage = { voice: { can_see_cost: true, by_provider: [{ provider: "vapi", currency: "USD", estimated_cost: 212.4 }] } };
  assert.equal(costWords("vapi", usage), "$212.40");
  assert.equal(costWords("telnyx", usage), "None recorded");
  assert.equal(costWords("vapi", { voice: { can_see_cost: false } }), "Owners only");
  assert.equal(costWords("stripe", usage), "Not tracked yet");
  assert.equal(costWords("vapi", null), "Not available");
  // an admin whose role can't read usage (analytics.view) is told so, never Not available
  assert.equal(costWords("vapi", null, { refused: true }), "Not for your role");
  assert.equal(costWords("stripe", null, { refused: true }), "Not tracked yet");
});

test("addresses: /providers and /providers/<key>; an unknown key is not a provider", () => {
  assert.equal(providerPath(null), "/providers");
  assert.equal(providerPath("telnyx"), "/providers/telnyx");
  assert.equal(providerFromPath("telnyx")?.key, "telnyx");
  assert.equal(providerFromPath("nope"), null);
});

test("a health read that failed says so, never No check has run yet", () => {
  const r = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: true }, { provider_checks_live: true }), health: null, healthFailed: true });
  assert.equal(r.health, "Health couldn't be read just now");
  assert.equal(r.status, "Connected");
});

test("words: several missing keys read as No keys added; switched off services in one sentence", () => {
  const google = PROVIDERS.find((p) => p.key === "google");
  const keys = Object.fromEntries(google.keys.map(([k]) => [k, false]));
  assert.equal(providerRow(google, { checklist: checklist(keys) }).needs, "No keys added");
  const r = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: true }, { sms_live: false, number_orders_enabled: false }) });
  assert.equal(r.needs, "Texts and number orders are switched off");
  const one = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: true }, { sms_live: false, number_orders_enabled: true }) });
  assert.equal(one.needs, "Texts are switched off");
});

test("a service whose key Zella Voice can't see says where it is kept, never Connected or Not connected", () => {
  const read = { checklist: checklist({ TELNYX_API_KEY: true }) };
  const at = (k) => providerRow(PROVIDERS.find((p) => p.key === k), read);
  assert.equal(at("anthropic").status, "Kept in n8n");
  assert.match(at("anthropic").needs, /n8n/);
  assert.equal(at("meta").status, "Kept in n8n");
  assert.equal(at("deepgram").status, "Set in Vapi");
  assert.equal(at("shopify").status, "Each business");
  assert.equal(at("google-ads").status, "Each business");
  for (const k of ["anthropic", "deepgram", "shopify"]) { assert.equal(at(k).tone, "neutral"); assert.equal(at(k).needsYou, false); }
});

test("Supabase is Connected once the server answered, Not known when it didn't", () => {
  const sb = PROVIDERS.find((p) => p.key === "supabase");
  assert.equal(providerRow(sb, { checklist: checklist({}) }).status, "Connected");
  assert.equal(providerRow(sb, { checklist: null }).status, "Not known");
});

test("the summary counts only services Zella Voice can check, and says how many are set up elsewhere", () => {
  const rows = providerRows({ checklist: checklist({ TELNYX_API_KEY: true }) });
  const s = providerSummary(rows);
  const elsewhere = rows.filter((r) => ["Kept in n8n", "Set in Vapi", "Each business", "Not in use yet"].includes(r.status)).length;
  assert.equal(s.elsewhere, elsewhere);
  assert.equal(s.total, rows.length - elsewhere);
});

test("switches come from the platform settings read, which has every switch; one never saved is Off", () => {
  const anthropic = PROVIDERS.find((p) => p.key === "anthropic");
  const settings = { settings: [{ key: "call_intel_live", value: true }, { key: "review_ai_live", value: false }] };
  const r = providerRow(anthropic, { checklist: checklist({}), settings });
  assert.deepEqual(r.switches.map((x) => [x.key, x.on]), [["call_intel_live", true], ["review_ai_live", false], ["knowledge_ai_live", false]]);
  // without that read, the checklist's switches are used, and a switch neither read has is Not known (null)
  const t = providerRow(telnyx, { checklist: checklist({ TELNYX_API_KEY: true }, { sms_live: true }) });
  assert.deepEqual(t.switches.map((x) => [x.key, x.on]), [["sms_live", true], ["number_orders_enabled", null]]);
});

import { usageFacts, workflowRows, historyWords, WORKFLOWS } from "../src/admin/providers.js";

test("usage facts: Zella Voice's own counts for each service, in words; not installed and failed reads say so", () => {
  const usage = {
    numbers: { state: "ok", counts: { active: 2, paused: 1 } },
    orders: { state: "ok", counts: { requested: 1, completed: 4, needs_check: 1 } },
    registrations: { state: "ok", counts: { approved: 7, submitted: 1 } },
    messagingProfiles: { state: "not_installed" },
    calendars: { state: "ok", counts: { "google:active": 3, "microsoft:error": 1 } },
    meta: { state: "failed" },
    googleAds: { state: "ok", counts: { enabled: 2, off: 1 } },
    stores: { state: "ok", counts: {} },
  };
  const t = Object.fromEntries(usageFacts("telnyx", usage));
  assert.equal(t["Phone numbers"], "3: 2 active, 1 paused");
  assert.equal(t["Number orders waiting"], "2");
  assert.equal(t["Texting registrations"], "8: 7 approved, 1 submitted");
  assert.equal(t["Messaging profiles"], "Not installed yet");
  assert.equal(Object.fromEntries(usageFacts("google", usage))["Businesses' calendars"], "3 connected");
  assert.equal(Object.fromEntries(usageFacts("microsoft", usage))["Businesses' calendars"], "0 connected, 1 with a problem");
  assert.equal(Object.fromEntries(usageFacts("meta", usage))["Connected pages"], "Couldn't be read");
  assert.equal(Object.fromEntries(usageFacts("google-ads", usage))["Lead form keys"], "2 on, 1 off");
  assert.equal(Object.fromEntries(usageFacts("shopify", usage))["Connected stores"], "None yet");
  assert.deepEqual(usageFacts("stripe", usage), []);
  assert.deepEqual(usageFacts("telnyx", null).length > 0, true);
  assert.equal(Object.fromEntries(usageFacts("telnyx", null))["Phone numbers"], "Not available");
});

test("n8n workflows: each service lists the workflows that call it, with n8n's own word for each", () => {
  assert.ok(WORKFLOWS.anthropic.includes("Call Intelligence"));
  assert.ok(WORKFLOWS.meta.includes("Meta Leads"));
  const n8n = { configured: true, ok: true, workflows: [
    { name: "Zella Voice - Call Intelligence", active: true, lastExecution: { status: "error", startedAt: "2026-12-16T09:00:00Z" } },
    { name: "Zella Voice - Knowledge", active: false, lastExecution: null },
  ] };
  const rows = workflowRows("anthropic", n8n);
  const ci = rows.find((r) => r.name === "Call Intelligence");
  assert.equal(ci.state, "On, last run failed");
  assert.equal(ci.tone, "warning");
  assert.equal(rows.find((r) => r.name === "Knowledge").state, "Off");
  assert.equal(rows.find((r) => r.name === "Review Replies").state, "Not in n8n");
  assert.equal(workflowRows("anthropic", { configured: false })[0].state, "n8n's key isn't added");
  assert.equal(workflowRows("anthropic", { configured: true, ok: false, error: "x" })[0].state, "n8n couldn't be read");
  assert.equal(workflowRows("anthropic", null)[0].state, "Not available");
  assert.deepEqual(workflowRows("stripe", n8n), []);
});

test("history words: an audit action in plain words, never its code", () => {
  assert.equal(historyWords("telephony.number_order_requested"), "Number order requested");
  assert.equal(historyWords("billing.payments_switch"), "Payments switch");
  assert.equal(historyWords("platform.live_switch_on"), "Live switch on");
});

test("health checks cover Stripe, Cartesia and Anthropic too; no ElevenLabs (D-335)", () => {
  assert.equal(PROVIDERS.find((p) => p.key === "elevenlabs"), undefined);
  for (const k of ["telnyx", "vapi", "resend", "stripe", "cartesia", "anthropic"]) assert.equal(PROVIDERS.find((p) => p.key === k).health, k, k);
  const on = (set) => checklist(set, { provider_checks_live: true });
  const stripe = PROVIDERS.find((p) => p.key === "stripe");
  const down = providerRow(stripe, { checklist: on({ STRIPE_SECRET_KEY: true, STRIPE_WEBHOOK_SECRET: true }), health: { providers: [{ provider: "stripe", ok: false, detail: "key rejected (401)", checked_at: "2026-12-16T10:00:00Z" }] } });
  assert.equal(down.status, "Needs attention");
  assert.match(down.needs, /key rejected/);
});

test("a key kept in n8n that a health check proved works is Connected; one that fails needs attention", () => {
  const anthropic = PROVIDERS.find((p) => p.key === "anthropic");
  const set = checklist({}, { provider_checks_live: true });
  const ok = providerRow(anthropic, { checklist: set, health: { providers: [{ provider: "anthropic", ok: true, checked_at: "2026-12-16T10:00:00Z" }] } });
  assert.equal(ok.status, "Connected");
  assert.equal(ok.tone, "success");
  const bad = providerRow(anthropic, { checklist: set, health: { providers: [{ provider: "anthropic", ok: false, detail: "HTTP 500", checked_at: "2026-12-16T10:00:00Z" }] } });
  assert.equal(bad.status, "Needs attention");
  assert.equal(bad.needsYou, true);
  // no check yet: where it's kept, as before
  assert.equal(providerRow(anthropic, { checklist: set }).status, "Kept in n8n");
});

test("costs: Stripe's fees, then a bill an owner typed in, else Not tracked yet", () => {
  const costs = { stripe: { fees: { USD: 9630 }, complete: true, available: true } };
  const bills = { rows: [{ provider: "resend", amount_cents: 2000, currency: "USD" }] };
  assert.equal(costWords("stripe", null, { costs }), "$96.30 in fees");
  assert.equal(costWords("stripe", null, { costs: { stripe: { fees: { USD: 100 }, complete: false, available: true } } }), "At least $1.00 in fees");
  assert.equal(costWords("stripe", null, { costs: { stripe: { fees: {}, complete: true, available: false } } }), "Not tracked yet");
  assert.equal(costWords("resend", null, { bills }), "$20.00, typed in");
  assert.equal(costWords("n8n", null, { bills }), "Not tracked yet");
  assert.equal(costWords("stripe", null, { costsRefused: true }), "Owners only");
});

import { providerAlerts } from "../src/admin/providers.js";

test("open alerts: a service's own open alerts, matched by its name, newest first; a partial list says so", () => {
  const data = { total: 3, rows: [
    { id: "a1", kind: "provider_down", severity: "urgent", title: "Telnyx is not responding", detail: "timeout", status: "open", last_seen_at: "2026-12-16T10:00:00Z" },
    { id: "a2", kind: "provider_down", severity: "urgent", title: "Vapi is not responding", status: "open", last_seen_at: "2026-12-16T11:00:00Z" },
    { id: "a3", kind: "spam_spike", severity: "warning", title: "Spam calls rising", status: "open", last_seen_at: "2026-12-16T12:00:00Z" },
  ] };
  const t = providerAlerts("telnyx", data);
  assert.equal(t.rows.length, 1);
  assert.equal(t.rows[0].title, "Telnyx is not responding");
  assert.equal(t.partial, false);
  assert.equal(providerAlerts("stripe", data).rows.length, 0);
  // a service named in two words; and a service no longer listed (ElevenLabs, D-335) has no alerts here
  assert.equal(providerAlerts("elevenlabs", { total: 1, rows: [{ id: "b", kind: "provider_down", title: "Elevenlabs is not responding", status: "open" }] }).rows.length, 0);
  assert.equal(providerAlerts("google-business", { total: 1, rows: [{ id: "c", kind: "budget", title: "Google Business Profile is at 80% of its budget", status: "open" }] }).rows.length, 1);
  assert.equal(providerAlerts("telnyx", { total: 40, rows: data.rows }).partial, true);
  assert.equal(providerAlerts("telnyx", null).state, "unavailable");
});

test("Persona is listed as not in use yet, never as connected", () => {
  const persona = PROVIDERS.find((p) => p.key === "persona");
  assert.ok(persona);
  const r = providerRow(persona, { checklist: checklist({}) });
  assert.equal(r.status, "Not in use yet");
  assert.equal(r.tone, "neutral");
  assert.equal(r.needsYou, false);
});

test("an open alert for a service makes it need attention, whatever its keys say", () => {
  const alerts = { total: 1, rows: [{ id: "a", kind: "provider_down", title: "Vapi is not responding", detail: "HTTP 503", status: "open" }] };
  const vapi = PROVIDERS.find((p) => p.key === "vapi");
  const r = providerRow(vapi, { checklist: checklist({ VAPI_API_KEY: true }), alerts });
  assert.equal(r.status, "Needs attention");
  assert.equal(r.needsYou, true);
  assert.match(r.needs, /Vapi is not responding/);
  assert.equal(providerRow(vapi, { checklist: checklist({ VAPI_API_KEY: true }) }).status, "Connected");
});

test("no control links back to the page it's on (the old AI and phone Providers view is gone)", () => {
  for (const p of PROVIDERS) for (const c of p.controls) {
    assert.notEqual(c.path, "/ai-phone/providers", `${p.key} ${c.title}`);
    assert.notEqual(c.path, `/providers/${p.key}`, `${p.key} ${c.title}`);
  }
});

import { balanceFacts, lastSeenFact, statusPageFor, budgetWords, costSeries } from "../src/admin/providers.js";

test("balances: Telnyx credit in words, no ElevenLabs (D-335), low ones flagged; owners only for money", () => {
  const b = { telnyx: { available: true, balance: "12.50", availableCredit: "12.50", currency: "USD", low: true, words: "Under $20 left" },
    elevenlabs: { available: true, used: 61000, limit: 100000, percent: 61, resetsAt: "2027-01-01T00:00:00Z", low: false },
    cartesia: { available: false, reason: "Cartesia has no read only credits address" } };
  const t = balanceFacts("telnyx", b);
  assert.deepEqual(t[0].slice(0, 2), ["Balance", "$12.50"]);
  assert.equal(t[0][2], true);
  assert.deepEqual(balanceFacts("telnyx", { telnyx: { available: true, ownersOnly: true, low: false } })[0].slice(0, 2), ["Balance", "Owners only"]);
  assert.deepEqual(balanceFacts("elevenlabs", b), []);
  assert.equal(balanceFacts("cartesia", b)[0][1], "Can't be read: Cartesia has no read only credits address");
  // a key that was never added is setup still to do, not a failed read (owner, 25 Dec 2026)
  assert.equal(balanceFacts("telnyx", { telnyx: { available: false, reason: "key not added" } })[0][1], "Not set up");
  assert.equal(balanceFacts("telnyx", { telnyx: { available: false, reason: "key rejected (401)" } })[0][1], "Can't be read: key rejected (401)");
  assert.deepEqual(balanceFacts("stripe", b), []);
  assert.equal(balanceFacts("telnyx", null)[0][1], "Not available");
});

test("last message received: a time, never content; none yet, not installed and failed said as such", () => {
  assert.deepEqual(lastSeenFact("stripe", { stripe: { state: "ok", at: "2026-12-16T10:00:00Z" } }), { at: "2026-12-16T10:00:00Z", word: null });
  assert.equal(lastSeenFact("stripe", { stripe: { state: "ok", at: null } }).word, "Nothing received yet");
  assert.equal(lastSeenFact("meta", { meta: { state: "not_installed" } }).word, "Not installed yet");
  assert.equal(lastSeenFact("vapi", { vapi: { state: "failed" } }).word, "Couldn't be read");
  assert.equal(lastSeenFact("cartesia", { stripe: { state: "ok" } }), null);
  assert.equal(lastSeenFact("vapi", null).word, "Not available");
});

test("status pages: the service's own report; anything but none is shown", () => {
  const pages = { pages: [{ provider: "telnyx", indicator: "minor", description: "Delayed SMS in the US", url: "https://status.telnyx.com" }, { provider: "supabase", indicator: "none", description: "All Systems Operational", url: "https://status.supabase.com" }] };
  assert.equal(statusPageFor("telnyx", pages).tone, "warning");
  assert.equal(statusPageFor("telnyx", pages).problem, true);
  assert.equal(statusPageFor("supabase", pages).problem, false);
  assert.equal(statusPageFor("vapi", pages), null);
});

test("budgets: spent of budget in words; 80% warns and 100% is over", () => {
  const data = { rows: [{ provider: "vapi", monthly_cents: 30000, currency: "USD", spent_cents: 24600, used_percent: 82 }, { provider: "resend", monthly_cents: 1000, currency: "USD", spent_cents: 2000, used_percent: 200 }] };
  assert.deepEqual(budgetWords("vapi", data), { text: "$246.00 of $300.00 (82%)", tone: "warning", monthlyCents: 30000 });
  assert.equal(budgetWords("resend", data).tone, "danger");
  assert.equal(budgetWords("stripe", data), null);
});

test("cost series: one service's months, oldest first, in dollars", () => {
  const h = { months: [{ month: "2026-12-01", spend: [{ provider: "vapi", currency: "USD", cents: 21240 }] }, { month: "2026-11-01", spend: [{ provider: "vapi", currency: "USD", cents: 18000 }, { provider: "resend", currency: "USD", cents: 2000 }] }] };
  assert.deepEqual(costSeries("vapi", h), [{ month: "Nov", dollars: 180 }, { month: "Dec", dollars: 212.4 }]);
  assert.deepEqual(costSeries("stripe", h), [{ month: "Nov", dollars: 0 }, { month: "Dec", dollars: 0 }]);
  assert.deepEqual(costSeries("vapi", null), []);
});

// CodeAnt on #862 (4992329970, 4992330066): an alert belongs to the one service whose name its title starts with, as a
// whole word, the longest name winning, so "Google-Business ..." or "Google Business Profile ..." is never Google's
test("an alert counts for one service only: Google's alerts never take Google Business Profile's or Google Ads'", async () => {
  const { providerAlerts } = await import("../src/admin/providers.js");
  const one = (title) => ({ total: 1, rows: [{ id: "x", kind: "budget", title, status: "open" }] });
  assert.equal(providerAlerts("google", one("Google-Business has used 80% of its monthly budget")).rows.length, 0);
  assert.equal(providerAlerts("google", one("Google-Ads is over its monthly budget")).rows.length, 0);
  assert.equal(providerAlerts("google", one("Google Business Profile is at 80% of its budget")).rows.length, 0);
  assert.equal(providerAlerts("google-business", one("Google-Business has used 80% of its monthly budget")).rows.length, 1);
  assert.equal(providerAlerts("google-ads", one("Google-Ads is over its monthly budget")).rows.length, 1);
  assert.equal(providerAlerts("google", one("Google is over its monthly budget")).rows.length, 1);
  assert.equal(providerAlerts("google", one("Googlex is down")).rows.length, 0, "a whole word only");
});

// CodeAnt on #862 (4992329976): Stripe's fees for this month come in data.stripe; they count in Stripe's chart, unless
// an owner typed Stripe's bill for that month (then the bill is the month's cost, never both)
test("Stripe's cost history includes this month's fees, and a typed bill is never added on top", async () => {
  const { costSeries } = await import("../src/admin/providers.js");
  const base = { months: [{ month: "2026-11-01", spend: [] }, { month: "2026-12-01", spend: [] }],
    stripe: { month: "2026-12-01", fees: { USD: 1234 }, complete: true, available: true } };
  assert.deepEqual(costSeries("stripe", base).map((s) => s.dollars), [0, 12.34]);
  const billed = { ...base, months: [base.months[0], { month: "2026-12-01", spend: [{ provider: "stripe", currency: "USD", cents: 5000, from_bill: true }] }] };
  assert.deepEqual(costSeries("stripe", billed).map((s) => s.dollars), [0, 50]);
  assert.deepEqual(costSeries("stripe", { ...base, stripe: { ...base.stripe, available: false, fees: {} } }).map((s) => s.dollars), [0, 0]);
  assert.deepEqual(costSeries("vapi", base).map((s) => s.dollars), [0, 0], "only Stripe's own chart");
});

// CodeAnt on #862 (4992329980): a table with more rows than the read counts is said, never shown as an exact count
test("a count over the read's limit is said as more than it, never as an exact number", async () => {
  const { usageFacts } = await import("../src/admin/providers.js");
  const facts = Object.fromEntries(usageFacts("telnyx", { numbers: { state: "too_many", limit: 10000 } }));
  assert.equal(facts["Phone numbers"], "More than 10,000");
});

// CodeAnt on #862 (4992483253): a workflow whose last run couldn't be read says so, never "On" as if all is well
test("a workflow whose last run wasn't read says so", async () => {
  const { workflowRows } = await import("../src/admin/providers.js");
  const rows = workflowRows("anthropic", { configured: true, ok: true, workflows: [
    { name: "Zella Voice - Call Intelligence", active: true, lastExecution: { status: "unread", startedAt: null, stoppedAt: null } }] });
  const ci = rows.find((r) => r.name === "Call Intelligence");
  assert.equal(ci.state, "On, last run not read");
  assert.equal(ci.tone, "neutral");
  const { readFileSync } = await import("node:fs");
  assert.match(readFileSync(new URL("../src/settings/panels/N8nStatus.jsx", import.meta.url), "utf8"), /unread: \["neutral", "Not read"\]/);
});

// CodeAnt on #862 (4992484024): moving to another service starts its own forms, never the last service's typed values
test("each service's page is its own: the detail is keyed by the service", async () => {
  const { readFileSync } = await import("node:fs");
  assert.match(readFileSync(new URL("../src/admin/ProvidersPage.jsx", import.meta.url), "utf8"), /<ProviderDetail key=\{p\.key\} p=\{p\}/);
});
