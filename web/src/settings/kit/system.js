// Settings, System in words (owner, 20 Dec 2026: "One System tab, in words"): every server key and feature switch as a
// phrase, never its name in code. Pure: tested in web/tests/settingsKit.test.mjs.
import { LIVE_SWITCHES } from "../../copy/liveSwitches.js";
import { humanize } from "../../copy/labels.js";

// The server keys platform_status reports (owner-provision-business ops.ts SERVER_SECRETS), each as a vendor with
// its role. A key not listed reads as the server's own label.
export const KEY_WORDS = Object.freeze({
  ZELLA_APP_URL: "The app address used in links",
  ZELLA_SERVER_SECRET_KEY: "The server key for public pages and incoming events",
  ZELLA_ALLOWED_ORIGINS: "Websites allowed to call Zella Voice",
  ZELLA_LINK_SECRET: "The signing key for continue my plan links",
  STRIPE_WEBHOOK_SECRET: "Stripe, the payment service: event signature",
  TELNYX_API_KEY: "Telnyx, the phone carrier",
  VAPI_API_KEY: "Vapi, the voice provider",
  N8N_WEBHOOK_URL: "n8n, the automation workers: address",
  N8N_API_KEY: "n8n, the automation workers: status key",
  N8N_API_URL: "n8n, the automation workers: status address",
  RESEND_API_KEY: "Resend, the email service",
  RESEND_DOMAINS_API_KEY: "Resend, the email service: domain checks",
  GOOGLE_CALENDAR_CLIENT_ID: "Google Calendar app: its name",
  GOOGLE_CALENDAR_CLIENT_SECRET: "Google Calendar app: its key",
  MICROSOFT_CALENDAR_CLIENT_ID: "Microsoft calendar app: its name",
  MICROSOFT_CALENDAR_CLIENT_SECRET: "Microsoft calendar app: its key",
  CALENDAR_REDIRECT_URL: "Calendar sign in return address",
  GOOGLE_MAIL_CLIENT_ID: "Gmail sending app: its name",
  GOOGLE_MAIL_CLIENT_SECRET: "Gmail sending app: its key",
  MICROSOFT_MAIL_CLIENT_ID: "Outlook sending app: its name",
  MICROSOFT_MAIL_CLIENT_SECRET: "Outlook sending app: its key",
  MAILBOX_REDIRECT_URL: "Mailbox sign in return address",
});
export const GROUP_WORDS = Object.freeze({ core: "Zella Voice itself", providers: "Calls, numbers and payments", email: "Email", calendar: "Calendars", automations: "Automations" });
const GROUP_ORDER = Object.keys(GROUP_WORDS);

// platform_status's configuration as words, grouped: [{ group, title, rows: [{ name, state, tone, required }] }].
// The key is used only to look up its words; it is never returned.
export function keyGroups(configuration) {
  const rows = (Array.isArray(configuration) ? configuration : []).map((c) => ({
    group: GROUP_ORDER.includes(c.group) ? c.group : "core",
    name: KEY_WORDS[c.key] ?? (c.label || "A server setting"),
    state: c.set ? "Added" : c.required ? "Missing, needed" : "Not added",
    tone: c.set ? "success" : c.required ? "danger" : "neutral",
    required: Boolean(c.required),
  }));
  return GROUP_ORDER.map((g) => ({ group: g, title: GROUP_WORDS[g], rows: rows.filter((r) => r.group === g) })).filter((g) => g.rows.length);
}

// Extra switch words for the ones copy/liveSwitches.js doesn't list.
const MORE_SWITCHES = {
  payments_live: "Payments",
  setup_test_calls_live: "Test calls in setup",
  setup_test_calls_enabled: "Test calls in setup can be offered",
  sms_marketing_allowed: "Marketing texts allowed",
  locations_pilot_enabled: "Locations pilot",
  retention_purge_enabled: "Deleting runs for kept data",
};
// The thing a switch turns on, in words.
export const switchName = (key) => LIVE_SWITCHES[key]?.thing ?? MORE_SWITCHES[key] ?? humanize(String(key ?? "").replace(/_(live|enabled|allowed)$/, ""));

// dev_overview's flags as words, sorted by name: [{ name, on, updated_at }].
export function switchRows(flags) {
  return (Array.isArray(flags) ? flags : []).map((f) => ({ name: switchName(f.key), on: f.on === true, updated_at: f.updated_at ?? null }))
    .sort((a, b) => a.name.localeCompare(b.name));
}

// The environment in words: never the project's id.
export const environmentWords = (d) => (d?.projectRef ? "Production" : "Unknown");

// where events come in, and how each is checked on arrival (the n8n workflow files and edge functions)
export const EVENT_SOURCES = [
  ["Telnyx, the phone carrier: texts and calls", "A shared secret"],
  ["Vapi, the voice provider: call results, tools, booking and knowledge", "A shared secret"],
  ["Resend, the email service: email events and replies", "A signature"],
  ["Stripe, the payment service", "A signature, within 5 minutes, each event once"],
  ["Meta: Facebook, Instagram and WhatsApp", "A signature"],
  ["Website forms", "Each business's form key, its allowed websites and a rate limit"],
];
