// The Providers page (owner, 14 Dec 2026: "make a providers tab in side bar not in settings"; D-293: every outside
// service is run from the admin dashboard). Owner approved mock-up /dev/mockups/providers and /dev/mockups/provider-telnyx
// (claude/admin-kit-mockups). Pure: tested in web/tests/providersPage.test.mjs.
//
// What each service's status rests on, and nothing else (UX-1: never green by default):
//   keys      go_live_checklist's secrets: added or not added, never the value. A key the server didn't report (an older
//             server, or the read failed) is Not known.
//   health    zella_platform_health_summary, only while provider_checks_live is on: Telnyx, Vapi, Resend and Anthropic
//             checked by n8n, Stripe, Cartesia and ElevenLabs by the server's provider_check (Check again).
//   switches  platform_settings_list: On or Off, as the database reads them (one never saved is Off); without that
//             read, go_live_checklist's switches, and a switch neither has is Not known.
//   cost      usage_summary's voice estimate per provider, for the two Zella Voice owners only (AP10).
// Every outside service Zella Voice uses is listed (owner, 16 Dec 2026: "all the external apps we are using"). `kind`:
//   keys      Zella Voice's server holds its keys, so the page can say whether they're added
//   host      Supabase itself: Connected once the server answered
//   n8n       its key is kept in n8n's credentials (Anthropic, Meta, Google Business Profile): Kept in n8n
//   vapi      chosen inside Vapi for calls (Deepgram, speech to text): Set in Vapi
//   business  each business connects its own (Shopify stores, Google Ads lead forms): Each business
// The last three are never called Connected or Not connected: Zella Voice can't see them.

export const PROVIDERS = [
  { key: "supabase", kind: "host", icon: "database", name: "Supabase", what: "Database, sign in, files and the server functions",
    keys: [], health: null, switches: [],
    controls: [{ title: "Platform operations", detail: "Scheduled jobs, failed events and alerts.", path: "/operations" },
      { title: "Developer settings", detail: "Server configuration, as set or not set.", path: "/settings/developer" }] },
  { key: "telnyx", icon: "call", name: "Telnyx", what: "Phone numbers and texts",
    keys: [["TELNYX_API_KEY", "Telnyx key"]], health: "telnyx", switches: ["sms_live", "number_orders_enabled"],
    controls: [
      { title: "Phone numbers", detail: "Search, ask to buy, approve and release numbers.", path: "/ai-phone/numbers" },
      { title: "Texting", detail: "Each business's messaging profile and texting registration.", path: "/messaging" },
      { title: "Switches", detail: "Texts and number orders are turned on and off here.", path: "/ai-phone/switches" },
    ] },
  { key: "vapi", icon: "support_agent", name: "Vapi", what: "The AI receptionist on every call",
    keys: [["VAPI_API_KEY", "Vapi key"]], health: "vapi", switches: ["calls_live"],
    controls: [
      { title: "AI receptionists", detail: "Each business's AI receptionist and its sync.", path: "/ai-phone/receptionists" },
      { title: "Calls", detail: "Every call the AI receptionist answered.", path: "/ai-phone/calls" },
      { title: "Switches", detail: "Calls are turned on and off here.", path: "/ai-phone/switches" },
    ] },
  { key: "deepgram", kind: "vapi", icon: "hearing", name: "Deepgram", what: "Speech to text on every call, through Vapi",
    keys: [], health: null, switches: [],
    controls: [{ title: "AI receptionists", detail: "The call settings Vapi uses.", path: "/ai-phone/receptionists" }] },
  { key: "anthropic", kind: "n8n", icon: "psychology", name: "Anthropic", what: "The AI model: call summaries, review replies, knowledge and text replies",
    keys: [], health: "anthropic", switches: ["call_intel_live", "review_ai_live", "knowledge_ai_live"],
    controls: [{ title: "Automations", detail: "The n8n workflows that use it, and their runs.", path: "/automations" },
      { title: "Switches", detail: "Each AI feature is turned on and off here.", path: "/ai-phone/switches" }] },
  { key: "cartesia", icon: "record_voice_over", name: "Cartesia", what: "Voices and voice samples",
    keys: [["CARTESIA_API_KEY", "Cartesia key"]], health: "cartesia", switches: ["voice_samples_live"],
    controls: [{ title: "Switches", detail: "Voice samples are turned on and off here.", path: "/ai-phone/switches" }] },
  { key: "elevenlabs", icon: "graphic_eq", name: "ElevenLabs", what: "Voices and voice samples",
    keys: [["ELEVENLABS_API_KEY", "ElevenLabs key"]], health: "elevenlabs", switches: ["voice_samples_live"],
    controls: [{ title: "Switches", detail: "Voice samples are turned on and off here.", path: "/ai-phone/switches" }] },
  { key: "stripe", icon: "payments", name: "Stripe", what: "Plans, payments and refunds",
    keys: [["STRIPE_SECRET_KEY", "Stripe key"], ["STRIPE_WEBHOOK_SECRET", "Stripe webhook signature"]], health: "stripe", switches: [],
    controls: [{ title: "Plans", detail: "Plans, prices and each business's subscription.", path: "/plans" },
      { title: "Billing settings", detail: "Payments and refunds.", path: "/settings/billing" }] },
  { key: "resend", icon: "mail", name: "Resend", what: "Emails from Zella Voice and each business",
    keys: [["RESEND_API_KEY", "Resend key"], ["RESEND_DOMAINS_API_KEY", "Resend key for business domains"]], health: "resend", switches: ["email_live"],
    controls: [{ title: "Texts and email", detail: "Who emails are sent from.", path: "/settings/comms" },
      { title: "Switches", detail: "Emails are turned on and off here.", path: "/ai-phone/switches" }] },
  { key: "n8n", icon: "account_tree", name: "n8n", what: "Background work: texts, call backs, reminders",
    keys: [["N8N_WEBHOOK_URL", "n8n address"], ["N8N_API_KEY", "n8n key"], ["N8N_API_URL", "n8n API address"]], health: null, switches: ["n8n_dispatch_enabled"],
    controls: [{ title: "Automations", detail: "Each workflow and its runs.", path: "/automations" },
      { title: "Platform operations", detail: "Scheduled jobs and failed events.", path: "/operations" }] },
  { key: "google", icon: "calendar_month", name: "Google", what: "Businesses' calendars and Gmail sending",
    keys: [["GOOGLE_CALENDAR_CLIENT_ID", "Calendar app ID"], ["GOOGLE_CALENDAR_CLIENT_SECRET", "Calendar app secret"],
      ["GOOGLE_MAIL_CLIENT_ID", "Gmail app ID"], ["GOOGLE_MAIL_CLIENT_SECRET", "Gmail app secret"]], health: null, switches: ["calendar_sync_live"],
    controls: [{ title: "Integrations", detail: "Each business's connected calendar and mailbox.", path: "/integrations" }] },
  { key: "microsoft", icon: "calendar_month", name: "Microsoft", what: "Businesses' Outlook calendars and sending",
    keys: [["MICROSOFT_CALENDAR_CLIENT_ID", "Calendar app ID"], ["MICROSOFT_CALENDAR_CLIENT_SECRET", "Calendar app secret"],
      ["MICROSOFT_MAIL_CLIENT_ID", "Outlook app ID"], ["MICROSOFT_MAIL_CLIENT_SECRET", "Outlook app secret"]], health: null, switches: ["calendar_sync_live"],
    controls: [{ title: "Integrations", detail: "Each business's connected calendar and mailbox.", path: "/integrations" }] },
  { key: "google-business", kind: "n8n", icon: "rate_review", name: "Google Business Profile", what: "Google reviews and the replies to them",
    keys: [], health: null, switches: ["reviews_live"],
    controls: [{ title: "Automations", detail: "The review workflows and their runs.", path: "/automations" }] },
  { key: "google-ads", kind: "business", icon: "ads_click", name: "Google Ads", what: "Lead forms, with each business's own key",
    keys: [], health: null, switches: [],
    controls: [{ title: "Integrations", detail: "Each business's lead sources.", path: "/integrations" }] },
  { key: "meta", kind: "n8n", icon: "campaign", name: "Meta", what: "Facebook and Instagram lead forms and messages",
    keys: [], health: null, switches: [],
    controls: [{ title: "Automations", detail: "The Meta workflows and their runs.", path: "/automations" },
      { title: "Integrations", detail: "Each business's lead sources.", path: "/integrations" }] },
  { key: "shopify", kind: "business", icon: "storefront", name: "Shopify", what: "Each business's store orders, read only",
    keys: [], health: null, switches: [],
    controls: [{ title: "Integrations", detail: "Each business's connected store.", path: "/integrations" }] },
  { key: "persona", kind: "unused", icon: "badge", name: "Persona", what: "Owners' ID checks",
    keys: [], health: null, switches: [],
    controls: [{ title: "Verification", detail: "Where ID documents are checked by hand today.", path: "/verification" }] },
].map((p) => ({ kind: "keys", ...p }));

// Where a key Zella Voice can't see is kept, in words.
const ELSEWHERE = {
  n8n: ["Kept in n8n", "Its key is kept in n8n, which Zella Voice can't read. Check it in n8n's Credentials"],
  vapi: ["Set in Vapi", "Chosen inside Vapi for calls, which Zella Voice can't read. Check it in Vapi"],
  business: ["Each business", "Each business connects its own. See them in Integrations"],
  // built but switched off: the identity webhook answers not enabled until the owner chooses a provider
  unused: ["Not in use yet", "ID documents are checked by hand in Verification. The Persona connection is built and switched off"],
};
export const ELSEWHERE_WORDS = new Set(Object.values(ELSEWHERE).map(([w]) => w));

export const SWITCH_WORDS = {
  sms_live: "Texts", number_orders_enabled: "Number orders", calls_live: "Calls", voice_samples_live: "Voice samples",
  email_live: "Emails", n8n_dispatch_enabled: "Sending work to n8n", calendar_sync_live: "Calendar sync",
  call_intel_live: "Call summaries", review_ai_live: "AI review replies", knowledge_ai_live: "AI knowledge answers", reviews_live: "Reviews",
};

const listJoin = (xs) => (xs.length < 2 ? xs.join("") : `${xs.slice(0, -1).join(", ")} and ${xs[xs.length - 1]}`);

// One provider's row: status, tone, what needs the owner, keys, health and switches in words.
export function providerRow(p, reads = {}) {
  const row = baseRow(p, reads);
  // an open alert about the service (the database raises one when it fails twice in a row) needs the owner
  const open = providerAlerts(p.key, reads.alerts).rows;
  if (!open.length) return row;
  return { ...row, status: "Needs attention", tone: "warning", needsYou: true, needs: open[0].title + (open[0].detail ? `: ${String(open[0].detail).slice(0, 120)}` : "") };
}

function baseRow(p, { checklist, health, healthFailed = false, settings } = {}) {
  const secrets = Array.isArray(checklist?.secrets) ? checklist.secrets : null;
  const switches = Array.isArray(checklist?.switches) ? checklist.switches : [];
  const keys = p.keys.map(([key, label]) => {
    const s = secrets?.find((x) => x.key === key);
    return { key, label, state: !s ? "Not known" : s.set ? "Added" : "Not added" };
  });
  const saved = Array.isArray(settings?.settings) ? settings.settings : null;
  const sw = (key) => {
    if (saved) { const row = saved.find((x) => x.key === key); return { key, on: row?.value === true }; }
    return switches.find((x) => x.key === key);
  };
  const rowSwitches = p.switches.map((key) => ({ key, label: SWITCH_WORDS[key] ?? key, on: sw(key) ? sw(key).on === true : null }));

  const checksOn = sw("provider_checks_live")?.on === true;
  const h = p.health && Array.isArray(health?.providers) ? health.providers.find((x) => x.provider === p.health) : null;
  let healthWord, failing = false, checkedAt = null;
  if (!p.health) healthWord = "Zella Voice doesn't check this service yet";
  else if (!checksOn) healthWord = "Health checks are off, so health is unknown";
  else if (healthFailed) healthWord = "Health couldn't be read just now";
  else if (!h || !h.checked_at) healthWord = "No check has run yet";
  else { failing = h.ok !== true; healthWord = failing ? "Not answering" : "Answering"; checkedAt = h.checked_at; }

  const base = { key: p.key, icon: p.icon, name: p.name, what: p.what, keys, switches: rowSwitches, health: healthWord, checkedAt, controls: p.controls, kind: p.kind };
  if (ELSEWHERE[p.kind]) {
    const [status, needs] = ELSEWHERE[p.kind];
    // a health check proves (or disproves) a key Zella Voice can't see
    if (checkedAt && !failing) return { ...base, status: "Connected", tone: "success", needs: "", needsYou: false };
    if (checkedAt && failing) return { ...base, status: "Needs attention", tone: "warning", needs: `${p.name} is not answering${h?.detail ? `: ${String(h.detail).slice(0, 120)}` : ""}`, needsYou: true };
    return { ...base, status, tone: "neutral", needs, needsYou: false };
  }
  if (p.kind === "host") {
    return { ...base, status: secrets ? "Connected" : "Not known", tone: secrets ? "success" : "neutral", needs: "", needsYou: false };
  }
  const missing = keys.filter((k) => k.state === "Not added").map((k) => k.label);
  const unknown = keys.some((k) => k.state === "Not known");
  let status, tone, needs = "";
  if (unknown) { status = "Not known"; tone = "neutral"; needs = secrets ? "The server didn't say whether its key is added" : ""; }
  else if (missing.length === keys.length) { status = "Not connected"; tone = "neutral"; needs = keys.length > 1 ? "No keys added" : `${missing[0]} not added`; }
  else if (missing.length) { status = "Needs attention"; tone = "warning"; needs = `${listJoin(missing)} not added`; }
  else if (failing) { status = "Needs attention"; tone = "warning"; needs = `${p.name} is not answering${h?.detail ? `: ${String(h.detail).slice(0, 120)}` : ""}`; }
  else { status = "Connected"; tone = "success"; }
  if (!needs) {
    const off = rowSwitches.filter((s) => s.on === false).map((s) => s.label);
    if (off.length) {
      const said = listJoin(off.map((w, i) => (i ? w.charAt(0).toLowerCase() + w.slice(1) : w)));
      needs = `${said} ${off.length > 1 || /s$/.test(off[0]) ? "are" : "is"} switched off`;
    }
  }
  return { ...base, status, tone, needs, needsYou: status === "Needs attention" };
}

export const providerRows = (reads) => PROVIDERS.map((p) => providerRow(p, reads));

// The three numbers on top. Null when nothing could be read (shown in words, never 0).
// Services set up elsewhere (n8n, Vapi, each business) aren't counted: Zella Voice can't check them.
export function providerSummary(rows) {
  const elsewhere = rows.filter((r) => ELSEWHERE_WORDS.has(r.status)).length;
  const checked = rows.filter((r) => !ELSEWHERE_WORDS.has(r.status));
  const known = checked.filter((r) => r.status !== "Not known");
  if (!known.length) return { connected: null, total: checked.length, needsYou: null, unknown: checked.length, elsewhere };
  return { connected: checked.filter((r) => r.status === "Connected").length, total: checked.length,
    needsYou: checked.filter((r) => r.needsYou).length, unknown: checked.length - known.length, elsewhere };
}

const usd = (v, c) => { try { return new Intl.NumberFormat("en-US", { style: "currency", currency: c || "USD" }).format(v); } catch { return `${v} ${c}`; } };
const VOICE = new Set(["vapi", "telnyx"]);
// This month's cost in words: the voice estimate (Vapi, Telnyx) for the owners; anything else isn't tracked yet.
const cents = (c, cur) => usd(c / 100, cur);
export function costWords(key, usage, { refused = false, costs = null, costsRefused = false, bills = null } = {}) {
  if (!VOICE.has(key)) {
    if (key === "stripe") {
      if (costsRefused) return "Owners only";
      const st = costs?.stripe;
      const fees = st?.available ? Object.entries(st.fees ?? {}).filter(([, v]) => Number.isFinite(Number(v))) : [];
      if (st?.available && fees.length) return `${st.complete ? "" : "At least "}${fees.map(([c, v]) => cents(Number(v), c)).join(" and ")} in fees`;
      if (st?.available && st.complete) return "No fees yet";
    }
    const bill = (Array.isArray(bills?.rows) ? bills.rows : []).find((b) => b.provider === key);
    if (bill && Number.isFinite(Number(bill.amount_cents))) return `${cents(Number(bill.amount_cents), bill.currency)}, typed in`;
    return "Not tracked yet";
  }
  if (refused) return "Not for your role";
  const v = usage?.voice;
  if (!v) return "Not available";
  if (v.can_see_cost !== true) return "Owners only";
  const rows = (Array.isArray(v.by_provider) ? v.by_provider : []).filter((r) => r.provider === key && Number.isFinite(Number(r.estimated_cost)));
  if (!rows.length) return "None recorded";
  return rows.map((r) => usd(Number(r.estimated_cost), r.currency)).join(" and ");
}

export const providerPath = (key) => (key ? `/providers/${key}` : "/providers");
export const providerFromPath = (key) => PROVIDERS.find((p) => p.key === key) ?? null;

// ---------- Zella Voice's own records for each service (provider_usage, counts only) ----------
const STATUS_WORD = { needs_check: "to check", needs_reconnect: "need reconnecting", needs_attention: "need attention" };
const word = (s) => STATUS_WORD[s] ?? String(s).replace(/_/g, " ");
const total = (counts) => Object.values(counts).reduce((a, b) => a + b, 0);
const byStatus = (c) => {
  if (!c) return "Not available";
  if (c.state === "not_installed") return "Not installed yet";
  if (c.state === "too_many") return tooMany(c);
  if (c.state !== "ok") return "Couldn't be read";
  const n = total(c.counts);
  if (!n) return "None yet";
  const parts = Object.entries(c.counts).sort((a, b) => b[1] - a[1]).map(([k, v]) => `${v} ${word(k)}`);
  return parts.length === 1 ? parts[0] : `${n}: ${parts.join(", ")}`;
};
// more rows than the read counts: said as more than its limit, never as an exact number (CodeAnt on #862)
const tooMany = (c) => `More than ${Number(c.limit || 10000).toLocaleString("en-US")}`;
const pick = (c, fn) => (!c ? "Not available" : c.state === "not_installed" ? "Not installed yet" : c.state === "too_many" ? tooMany(c) : c.state !== "ok" ? "Couldn't be read" : fn(c.counts));
const WAITING = ["requested", "approved", "placing", "needs_check"];
const calendarWords = (provider) => (counts) => {
  let on = 0, bad = 0;
  for (const [k, v] of Object.entries(counts)) {
    const [p, s] = k.split(":");
    if (p !== provider) continue;
    if (s === "active") on += v; else if (s === "error" || s === "disconnected") bad += v;
  }
  return `${on} connected${bad ? `, ${bad} with a problem` : ""}`;
};

// [label, words] rows for a service's page. An empty list when Zella Voice keeps no records of its own for it.
export function usageFacts(key, usage) {
  const u = usage ?? {};
  switch (key) {
    case "telnyx": return [
      ["Phone numbers", byStatus(u.numbers)],
      ["Number orders waiting", pick(u.orders, (c) => String(WAITING.reduce((a, s) => a + (c[s] ?? 0), 0)))],
      ["Texting registrations", byStatus(u.registrations)],
      ["Messaging profiles", byStatus(u.messagingProfiles)],
      // the first daily spend limit a new profile gets (owner-provision-business/providers.ts FIRST_DAILY_LIMIT)
      ["Daily spend limit", "$1.00 a day on each new messaging profile, until the plans set it"],
    ];
    case "google": return [["Businesses' calendars", pick(u.calendars, calendarWords("google"))]];
    case "microsoft": return [["Businesses' calendars", pick(u.calendars, calendarWords("microsoft"))]];
    case "meta": return [["Connected pages", byStatus(u.meta)]];
    case "google-ads": return [["Lead form keys", pick(u.googleAds, (c) => (total(c) ? `${c.enabled ?? 0} on, ${c.off ?? 0} off` : "None yet"))]];
    case "shopify": return [["Connected stores", byStatus(u.stores)]];
    default: return [];
  }
}

// ---------- the n8n workflows that call each service (n8n/workflows/*.json, by the addresses they call) ----------
export const WORKFLOWS = {
  telnyx: ["Follow up Texts", "SMS Sender", "Staff Texts", "Connection Tests"],
  vapi: ["Call Reconciliation", "Outbound Calls", "Connection Tests"],
  anthropic: ["Call Intelligence", "Knowledge", "Review Replies", "Spam Response"],
  resend: ["Admin Alerts", "Email Sender", "Follow up Emails", "Inbound Email", "Owner Emails", "Connection Tests"],
  google: ["Calendar Sync", "Email Sender", "Follow up Emails"],
  microsoft: ["Calendar Sync", "Email Sender", "Follow up Emails"],
  "google-business": ["Review Replies"],
  meta: ["Meta Health", "Meta Leads", "Meta Sender", "Meta Webhook"],
};
// "Zella Voice - Follow-up Texts" -> "Follow up Texts" (the server's workflowLabel, n8n.ts)
const label = (name) => String(name).replace(/^Zella(\s+Voice)?\s*[-:]\s*/i, "").replace(/[-\u2010\u2013\u2014]+/g, " ").replace(/\s+/g, " ").trim();

export function workflowRows(key, n8n) {
  const names = key === "n8n" ? null : WORKFLOWS[key];
  if (!names) return [];
  const one = (state) => [{ name: "n8n", state, tone: "neutral" }];
  if (!n8n) return one("Not available");
  if (n8n.configured === false) return one("n8n's key isn't added");
  if (n8n.ok !== true) return one("n8n couldn't be read");
  const found = new Map((Array.isArray(n8n.workflows) ? n8n.workflows : []).map((w) => [label(w.name), w]));
  return names.map((name) => {
    const w = found.get(name);
    if (!w) return { name, state: "Not in n8n", tone: "neutral", at: null };
    if (!w.active) return { name, state: "Off", tone: "neutral", at: w.lastExecution?.startedAt ?? null };
    const s = w.lastExecution?.status;
    if (s === "error" || s === "crashed") return { name, state: "On, last run failed", tone: "warning", at: w.lastExecution.startedAt ?? null };
    // its run history couldn't be read just now (n8n.ts lastOf; CodeAnt on #862)
    if (s === "unread") return { name, state: "On, last run not read", tone: "neutral", at: null };
    if (!s) return { name, state: "On, no runs yet", tone: "success", at: null };
    return { name, state: "On", tone: "success", at: w.lastExecution.startedAt ?? null };
  });
}

// ---------- history (provider_history) ----------
// "telephony.number_order_requested" -> "Number order requested"
export function historyWords(action) {
  const tail = String(action ?? "").split(".").slice(1).join(" ") || String(action ?? "");
  const w = tail.replace(/_/g, " ").replace(/\s+/g, " ").trim();
  return w ? w.charAt(0).toUpperCase() + w.slice(1) : "A change";
}

// ---------- open alerts (alerts_list, status open) ----------
// An alert's service: the one whose name, health name or key starts its title as a whole word, the longest winning, so
// "Google-Business has used 80%" and "Google Business Profile ..." are never Google's (CodeAnt on #862)
const NAMES = PROVIDERS.flatMap((x) => [x.name, x.health, x.key].filter(Boolean).map((n) => [String(n).toLowerCase(), x.key]))
  .sort((a, b) => b[0].length - a[0].length);
function alertOwner(title) {
  const t = String(title ?? "").toLowerCase();
  const hit = NAMES.find(([n]) => t === n || (t.startsWith(n) && /^[\s:,.]/.test(t.slice(n.length))));
  return hit ? hit[1] : null;
}
// The database names a service in an alert's title with initcap ("Telnyx is not responding", "Elevenlabs ..."), so a
// title is matched on the service's name or its key, ignoring case. alerts_list gives 25 at most: more is said as partial.
export function providerAlerts(key, data) {
  const p = PROVIDERS.find((x) => x.key === key);
  if (!data || !Array.isArray(data.rows)) return { state: "unavailable", rows: [], partial: false };
  if (!p) return { state: "ok", rows: [], partial: false };
  const rows = data.rows.filter((a) => a.status === "open" && alertOwner(a.title) === key)
    .sort((a, b) => String(b.last_seen_at ?? "").localeCompare(String(a.last_seen_at ?? "")));
  return { state: "ok", rows, partial: Number(data.total) > data.rows.length };
}

// ---------- balances (provider_balances): money for the owners only, allowances for everyone ----------
// [label, words, low]
export function balanceFacts(key, data) {
  if (!["telnyx", "elevenlabs", "cartesia"].includes(key)) return [];
  const label = key === "telnyx" ? "Balance" : "This month's allowance";
  const b = data?.[key];
  if (!b) return [[label, "Not available", false]];
  if (b.available !== true) return [[label, `Can't be read: ${b.reason || "no answer"}`, false]];
  if (key === "telnyx") {
    if (b.ownersOnly) return [[label, "Owners only", b.low === true]];
    const v = Number(b.availableCredit ?? b.balance);
    return [[label, Number.isFinite(v) ? usd(v, b.currency) : "Not available", b.low === true]];
  }
  return [[label, Number.isFinite(Number(b.percent)) ? `${Number(b.percent)}% of this month's characters used` : "Not available", b.low === true]];
}

// ---------- the last message each service sent Zella Voice (provider_last_seen): a time only ----------
export function lastSeenFact(key, data) {
  const k = key;
  const known = ["stripe", "telnyx", "vapi", "resend", "meta", "google-ads", "google", "microsoft", "n8n"];
  if (!known.includes(k)) return null;
  const v = data?.[k];
  if (!v) return { at: null, word: "Not available" };
  if (v.state === "not_installed") return { at: null, word: "Not installed yet" };
  if (v.state !== "ok") return { at: null, word: "Couldn't be read" };
  return v.at ? { at: v.at, word: null } : { at: null, word: "Nothing received yet" };
}

// ---------- the service's own public status page (provider_status_pages) ----------
const INDICATOR = { none: ["success", false], minor: ["warning", true], maintenance: ["info", true], major: ["danger", true], critical: ["danger", true] };
export function statusPageFor(key, data) {
  const p = (Array.isArray(data?.pages) ? data.pages : []).find((x) => x.provider === key);
  if (!p) return null;
  const [tone, problem] = INDICATOR[p.indicator] ?? ["neutral", false];
  return { tone, problem, description: p.indicator === "unknown" ? "Its status page couldn't be read" : p.description || "No description", url: p.url };
}

// ---------- budgets (provider_budgets) ----------
export function budgetWords(key, data) {
  const b = (Array.isArray(data?.rows) ? data.rows : []).find((r) => r.provider === key);
  if (!b) return null;
  const pct = Number(b.used_percent);
  const text = `${cents(Number(b.spent_cents) || 0, b.currency)} of ${cents(Number(b.monthly_cents), b.currency)}${Number.isFinite(pct) ? ` (${pct}%)` : ""}`;
  return { text, tone: pct >= 100 ? "danger" : pct >= 80 ? "warning" : "success", monthlyCents: Number(b.monthly_cents) };
}

// ---------- 6 months of one service's costs (provider_cost_history), oldest first ----------
const MONTH = (iso) => new Date(`${String(iso).slice(0, 7)}-15T12:00:00Z`).toLocaleDateString("en-US", { month: "short", timeZone: "UTC" });
export function costSeries(key, data) {
  const months = Array.isArray(data?.months) ? [...data.months] : [];
  return months.sort((a, b) => String(a.month).localeCompare(String(b.month))).map((m) => {
    const own = (Array.isArray(m.spend) ? m.spend : []).filter((s) => s.provider === key && (s.currency ?? "USD") === "USD");
    let c = own.reduce((a, s) => a + (Number(s.cents) || 0), 0);
    // Stripe's fees for this month come apart (data.stripe); they count unless an owner typed Stripe's bill for that
    // month, which is then the month's cost, never both (CodeAnt on #862)
    const st = data?.stripe;
    if (key === "stripe" && st?.available && String(st.month).slice(0, 7) === String(m.month).slice(0, 7) && !own.some((s) => s.from_bill))
      c += Number(st.fees?.USD) || 0;
    return { month: MONTH(m.month), dollars: Math.round(c) / 100 };
  });
}
