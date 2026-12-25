// Operations, one page in the UI Kit (owner, 20 Dec 2026: four tabs Health, Go live, Automations, Integrations). The
// tabs, their addresses, where the old addresses go, and the words for vendors and technical names. Pure:
// web/tests/operationsKit.test.mjs.

export const TAP = "tw:min-h-[var(--zella-tap-min)]";
export const PAGE = 25;

export const TABS = Object.freeze([["health", "Health"], ["go-live", "Go live"], ["automations", "Automations"], ["integrations", "Integrations"]]);
const KEYS = TABS.map(([k]) => k);
// inside Automations: the list of automations, every run, the failed runs and the templates (read only)
export const AUTOMATION_VIEWS = Object.freeze([["directory", "Automations"], ["runs", "Runs"], ["failed", "Failed runs"], ["templates", "Templates"]]);
const VIEW_KEYS = AUTOMATION_VIEWS.map(([k]) => k);

export const GO_LIVE_PATH = "/operations/go-live";

// the tab and the Automations view from the address: /operations, /operations/<tab>, /operations/automations/<view>;
// the old ?view=go-live still opens Go live
export function opsRoute(sub, view, search = "") {
  const tab = KEYS.includes(sub) ? sub : new URLSearchParams(search).get("view") === "go-live" ? "go-live" : "health";
  return { tab, view: tab === "automations" && VIEW_KEYS.includes(view) ? view : "directory" };
}
export const opsPath = (tab, view) => (tab === "health" ? "/operations" : tab === "automations" && view && view !== "directory" ? `/operations/automations/${view}` : `/operations/${tab}`);

// the old pages' addresses (Automations, Integrations) land on their tab of this page; null when it isn't one of them
export function opsLegacyTarget(pathname, search = "") {
  const p = String(pathname ?? "").replace(/\/+$/, "");
  if (p === "/integrations") return "/operations/integrations";
  if (p === "/operations" && new URLSearchParams(search).get("view") === "go-live") return GO_LIVE_PATH;
  const m = /^\/automations(?:\/([a-z-]+))?$/.exec(p);
  if (!m) return null;
  const v = m[1];
  if (!v || v === "directory" || v === "overview") return "/operations/automations";
  if (v === "infrastructure") return "/operations";
  return VIEW_KEYS.includes(v) ? `/operations/automations/${v}` : "/operations/automations";
}

// vendors are named with their role (owner, 20 Dec 2026)
export const VENDOR_ROLE = Object.freeze({
  telnyx: "Telnyx, the phone carrier", vapi: "Vapi, the voice provider", resend: "Resend, the email service", n8n: "n8n, the automation workers",
  stripe: "Stripe, the payment service", meta: "Meta, for Facebook and Instagram leads", google: "Google", microsoft: "Microsoft", shopify: "Shopify, the online store",
});
export function vendorWords(name) {
  const k = String(name ?? "").trim().toLowerCase();
  if (VENDOR_ROLE[k]) return VENDOR_ROLE[k];
  return k ? k.replace(/[_-]+/g, " ").replace(/^./, (c) => c.toUpperCase()) : "A provider";
}

// a go live item's technical name, only for the folded "For the engineer" detail: "Secret RESEND_API_KEY" ->
// { kind: "Secret", name: "RESEND_API_KEY" }
export function techName(hint = "") {
  const m = /^(.*?)\s*([A-Za-z0-9_]+(?:\s+on\s+[a-z_]+)?)$/.exec(String(hint));
  return m ? { kind: m[1] || "Name", name: m[2] } : { kind: "Name", name: String(hint) };
}

// a go live item's detail in plain words: vendor names get their role
export function plainDetail(text) {
  return String(text ?? "").replace("Checks that Telnyx, Vapi and Resend answer", "Checks that the phone carrier, the voice provider and the email service answer");
}

// go live items whose server label names a vendor without its role (owner, 20 Dec 2026: vendors with their role)
export const PLAIN_LABEL = Object.freeze({
  TELNYX_API_KEY: "Key for Telnyx, the phone carrier (phone numbers)",
  VAPI_API_KEY: "Key for Vapi, the voice provider (voice agents)",
  RESEND_API_KEY: "Key for Resend, the email service (sends every email)",
  RESEND_DOMAINS_API_KEY: "Key for Resend, the email service, that verifies business domains",
  N8N_WEBHOOK_URL: "Address of n8n, the automation workers (automations and emails)",
  N8N_API_KEY: "Key that reads workflow status from n8n, the automation workers",
  N8N_API_URL: "Address of n8n's own API (https)",
  STRIPE_WEBHOOK_SECRET: "Signature check for Stripe, the payment service",
  n8n_base_url: "Address of n8n, the automation workers",
  zella_n8n_secret: "Shared secret that n8n, the automation workers, checks",
});
export const plainLabel = (row) => PLAIN_LABEL[row?.key] ?? row?.label ?? "";

// Who sees a change button (owner, 20 Dec 2026): an admin whose role has the permission, or a Zella Voice owner, who
// always passes in the database too. Hiding is not forbidding (UX-3): the database checks every change again.
export const may = (me, permission) => me?.platform_owner === true || Boolean(me?.permissions?.includes(permission));

// "Mark as reviewed" shows while it has something to close: a failed workflow run whose dead letter is still open, or that
// has none, or that still needs a person. A dead letter is open, retried or dismissed (a reviewed one is dismissed); there
// is no "resolved" state, so the old test for it offered the button again on a run that was already reviewed.
export const mayReviewRun = (kind, run, deadLetter) =>
  Boolean(run) && kind === "workflow" && run.status === "failed" && (!deadLetter || deadLetter.status === "open" || Boolean(run.needs_manual));

// Operations, Integrations (D-387): what zella_admin_integration_asks answered, as the two cards draw it.
// Only what reads as a name and a count is drawn; a request without its ticket has nothing to open and is left out.
export const crmRows = (data) => (Array.isArray(data?.other_crms) ? data.other_crms : []).filter((c) => c && typeof c.name === "string" && c.name.trim() && Number.isFinite(Number(c.businesses)) && Number(c.businesses) > 0)
  .map((c) => ({ name: c.name.trim(), businesses: Number(c.businesses) })).sort((a, b) => b.businesses - a.businesses || a.name.localeCompare(b.name));
export const requestRows = (data) => (Array.isArray(data?.requests) ? data.requests : []).filter((r) => r && r.ticket_id);
// the notes are support tickets: the server sends them only to an admin with Support access, and says so when it leaves them out, so the card never says "no requests" then
export const requestsHidden = (data) => data?.requests_hidden === true || !Array.isArray(data?.requests);
