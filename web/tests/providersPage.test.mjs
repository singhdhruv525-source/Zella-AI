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
  for (const k of ["supabase", "telnyx", "vapi", "deepgram", "anthropic", "cartesia", "elevenlabs", "stripe", "resend", "n8n",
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
  assert.match(providerRow(PROVIDERS.find((p) => p.key === "cartesia"), { checklist: checklist({ CARTESIA_API_KEY: true }) }).health, /doesn't check/i);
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
  const elsewhere = rows.filter((r) => ["Kept in n8n", "Set in Vapi", "Each business"].includes(r.status)).length;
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
