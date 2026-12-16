// The Providers page (owner, 14 Dec 2026: "make a providers tab in side bar not in settings"; D-293: every outside
// service is run from the admin dashboard). Owner approved mock-up /dev/mockups/providers and /dev/mockups/provider-telnyx
// (claude/admin-kit-mockups). Pure: tested in web/tests/providersPage.test.mjs.
//
// What each service's status rests on, and nothing else (UX-1: never green by default):
//   keys      go_live_checklist's secrets: added or not added, never the value. A key the server didn't report (an older
//             server, or the read failed) is Not known.
//   health    zella_platform_health_summary (Telnyx, Vapi and Resend only), and only while provider_checks_live is on.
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
      { title: "Costs and errors", detail: "Voice costs, rates and Telnyx's own error log.", path: "/ai-phone/providers" },
    ] },
  { key: "vapi", icon: "support_agent", name: "Vapi", what: "The AI receptionist on every call",
    keys: [["VAPI_API_KEY", "Vapi key"]], health: "vapi", switches: ["calls_live"],
    controls: [
      { title: "AI receptionists", detail: "Each business's AI receptionist and its sync.", path: "/ai-phone/receptionists" },
      { title: "Calls", detail: "Every call the AI receptionist answered.", path: "/ai-phone/calls" },
      { title: "Switches", detail: "Calls are turned on and off here.", path: "/ai-phone/switches" },
      { title: "Costs and errors", detail: "Voice costs, rates and Vapi's own error log.", path: "/ai-phone/providers" },
    ] },
  { key: "deepgram", kind: "vapi", icon: "hearing", name: "Deepgram", what: "Speech to text on every call, through Vapi",
    keys: [], health: null, switches: [],
    controls: [{ title: "AI receptionists", detail: "The call settings Vapi uses.", path: "/ai-phone/receptionists" }] },
  { key: "anthropic", kind: "n8n", icon: "psychology", name: "Anthropic", what: "The AI model: call summaries, review replies, knowledge and text replies",
    keys: [], health: null, switches: ["call_intel_live", "review_ai_live", "knowledge_ai_live"],
    controls: [{ title: "Automations", detail: "The n8n workflows that use it, and their runs.", path: "/automations" },
      { title: "Switches", detail: "Each AI feature is turned on and off here.", path: "/ai-phone/switches" }] },
  { key: "cartesia", icon: "record_voice_over", name: "Cartesia", what: "Voices and voice samples",
    keys: [["CARTESIA_API_KEY", "Cartesia key"]], health: null, switches: ["voice_samples_live"],
    controls: [{ title: "Switches", detail: "Voice samples are turned on and off here.", path: "/ai-phone/switches" }] },
  { key: "elevenlabs", icon: "graphic_eq", name: "ElevenLabs", what: "Voices and voice samples",
    keys: [["ELEVENLABS_API_KEY", "ElevenLabs key"]], health: null, switches: ["voice_samples_live"],
    controls: [{ title: "Switches", detail: "Voice samples are turned on and off here.", path: "/ai-phone/switches" }] },
  { key: "stripe", icon: "payments", name: "Stripe", what: "Plans, payments and refunds",
    keys: [["STRIPE_SECRET_KEY", "Stripe key"], ["STRIPE_WEBHOOK_SECRET", "Stripe webhook signature"]], health: null, switches: [],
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
].map((p) => ({ kind: "keys", ...p }));

// Where a key Zella Voice can't see is kept, in words.
const ELSEWHERE = {
  n8n: ["Kept in n8n", "Its key is kept in n8n, which Zella Voice can't read. Check it in n8n's Credentials"],
  vapi: ["Set in Vapi", "Chosen inside Vapi for calls, which Zella Voice can't read. Check it in Vapi"],
  business: ["Each business", "Each business connects its own. See them in Integrations"],
};
export const ELSEWHERE_WORDS = new Set(Object.values(ELSEWHERE).map(([w]) => w));

export const SWITCH_WORDS = {
  sms_live: "Texts", number_orders_enabled: "Number orders", calls_live: "Calls", voice_samples_live: "Voice samples",
  email_live: "Emails", n8n_dispatch_enabled: "Sending work to n8n", calendar_sync_live: "Calendar sync",
  call_intel_live: "Call summaries", review_ai_live: "AI review replies", knowledge_ai_live: "AI knowledge answers", reviews_live: "Reviews",
};

const listJoin = (xs) => (xs.length < 2 ? xs.join("") : `${xs.slice(0, -1).join(", ")} and ${xs[xs.length - 1]}`);

// One provider's row: status, tone, what needs the owner, keys, health and switches in words.
export function providerRow(p, { checklist, health, healthFailed = false, settings } = {}) {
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
export function costWords(key, usage, { refused = false } = {}) {
  if (!VOICE.has(key)) return "Not tracked yet";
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
