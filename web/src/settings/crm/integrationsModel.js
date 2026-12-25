// The Integrations tab's rules (D-387; the owner approved the drawing on 25 Dec 2026): the services in their order, what each one's status is from what the server said, the
// figures, the words of the activity lines, the filters and the limits. No screen code and no reads, so every rule is tested without a browser (web/tests/integrationsPage.test.mjs).
// A read that failed is said ("unknown"), never shown as "not connected" and never counted (UX-1). No WhatsApp: messaging on Meta is left out of launch (D-39).
import { senderSummary } from "../../businessEmailSetup.js";
import { countWord, formatCount, formatDate, formatRelative } from "../../lib/format.js";

export const KINDS = ["All", "Calendar", "Email", "Leads", "Reviews", "Your data"];
export const CRM_LIMIT = 60, REQUEST_LIMIT = 500;
export const CRM_CHOICES = ["None", "HubSpot", "Square Appointments", "Vagaro", "Jobber", "Housecall Pro", "ServiceTitan", "Salesforce", "Another one"];
// the page each service's own steps are on (BusinessSettings.jsx keeps them; the calendar and mailbox sign ins come back to theirs)
export const PAGES = { calendar: "settings/calendar/connections", mail: "settings/messages/business-email", more: "settings/integrations/available", leads: "settings/leads", reviews: "reviews", export: "settings/crm/export" };

// key (the server's name for the service), name, kind, the app's icon and tint (Zella Voice's own features keep them; the others show their logo), one line, its page.
// fixed: a state that never changes. provider: the calendar's name on the server. team: the Zella Voice team sets it up.
const LIST = [
  { key: "google_calendar", name: "Google Calendar", kind: "Calendar", icon: "calendar_month", tint: "info", what: "Two way appointment sync", to: PAGES.calendar, logo: ["google-calendar"], provider: "google" },
  { key: "outlook_calendar", name: "Outlook Calendar", kind: "Calendar", icon: "event", tint: "info", what: "Two way appointment sync", to: PAGES.calendar, logo: ["outlook"], provider: "outlook" },
  { key: "gmail", name: "Gmail", kind: "Email", icon: "mail", tint: "brand", what: "Email from your own address", to: PAGES.mail, logo: ["gmail"] },
  { key: "outlook_mail", name: "Outlook", kind: "Email", icon: "forward_to_inbox", tint: "info", what: "Email from your own address", to: PAGES.mail, logo: ["outlook"] },
  { key: "own_domain", name: "Your own domain", kind: "Email", icon: "alternate_email", tint: "success", what: "Email from your own domain", to: PAGES.mail },
  { key: "google_ads", name: "Google Ads", kind: "Leads", icon: "ads_click", tint: "warning", what: "Leads from your lead forms", to: PAGES.more, logo: ["google-ads"] },
  { key: "website_form", name: "Website form", kind: "Leads", icon: "language", tint: "success", what: "Leads from the form on your website", to: PAGES.leads },
  { key: "website_chat", name: "Website chat", kind: "Leads", icon: "chat_bubble", tint: "info", what: "Leads from the chat box on your website", to: PAGES.leads },
  { key: "facebook_instagram", name: "Facebook and Instagram", kind: "Leads", icon: "campaign", tint: "brand", what: "Leads from your lead ads", to: PAGES.more, logo: ["facebook", "instagram"], team: true },
  { key: "google_business_profile", name: "Google Business Profile", kind: "Reviews", icon: "star", tint: "warning", what: "Reviews and your replies", to: PAGES.reviews, logo: ["google-business-profile"] },
  { key: "shopify", name: "Shopify", kind: "Your data", icon: "storefront", tint: "warning", what: "Order status for callers", to: PAGES.more, logo: ["shopify"], orders: true },
  { key: "export", name: "Export records", kind: "Your data", icon: "download", tint: "info", what: "Download your records as files", to: PAGES.export, fixed: "open" },
  { key: "import", name: "Import clients", kind: "Your data", icon: "upload_file", tint: "success", what: "Your client list from a file", fixed: "soon" },
  { key: "hubspot", name: "HubSpot", kind: "Other CRM", icon: "hub", tint: "brand", what: "Calls, leads and bookings", logo: ["hubspot"], fixed: "soon" },
];
const low = (s) => String(s ?? "").toLowerCase();
// orders: the business's industry takes orders (zella_capabilities). words: the business's own words { customer, customers, appointments } and its receptionist's name
export function servicesFor({ orders = false, words = {} } = {}) {
  const one = low(words.customer || "client"), many = low(words.customers || "clients");
  return LIST.filter((s) => !s.orders || orders).map((s) => (s.key === "import" ? { ...s, name: `Import ${many}`, what: `Your ${one} list from a file` } : s));
}
const NAME = Object.fromEntries(LIST.map((s) => [s.key, s.name]));
export const serviceName = (key) => NAME[key] ?? "A connected service";

/* ---------- Status ---------- */
const is = (state, more) => ({ state, ...more }), UNKNOWN = is("unknown");
const time = (v) => { const t = v ? new Date(v).getTime() : NaN; return Number.isFinite(t) ? t : null; };
const latest = (...all) => { const t = all.map(time).filter((x) => x !== null); return t.length ? new Date(Math.max(...t)).toISOString() : null; };
const whole = (n) => (n === null || n === undefined || n === "" || typeof n === "boolean" || !Number.isFinite(Number(n)) ? null : Number(n));

function calendar(rows, provider) {
  if (!Array.isArray(rows)) return UNKNOWN;
  const c = rows.find((x) => x.provider === provider && x.status !== "disconnected"); if (!c) return is("off");
  const ok = c.status === "active";
  // the provider's own error text is never shown: the sign in ended, or the last try didn't finish
  return is(ok ? "on" : "bad", { account: c.account_email, since: c.connected_at, syncedAt: latest(c.last_pushed_at, c.last_pulled_at), line: ok ? null : "Sign in again to keep syncing",
    problem: !ok ? "The sign in ended. Reconnect to keep syncing." : c.last_error ? "The last sync didn't finish." : null });
}
function mailbox(mail, provider, name) {
  if (!mail || typeof mail !== "object") return UNKNOWN;
  if (mail.route !== "mailbox" || mail.mailbox_provider !== provider) return is("off");
  const ok = mail.mailbox_status === "connected";
  return is(ok ? "on" : "bad", { account: mail.mailbox_account, since: mail.mailbox_connected_at, says: senderSummary(mail)?.text, line: ok ? null : "Sign in again to keep sending", problem: ok ? null : `${name} no longer lets Zella Voice send. Reconnect it.` });
}
function domain(mail) {
  if (!mail || typeof mail !== "object") return UNKNOWN;
  if (mail.route !== "domain") return is("off");
  const state = mail.domain_status === "verified" ? "on" : mail.domain_status === "failed" ? "bad" : "wait";
  return is(state, { account: mail.address, domain: mail.domain, since: mail.domain_verified_at, checkedAt: mail.domain_checked_at, says: senderSummary(mail)?.text,
    line: state === "bad" ? "Check your DNS records" : state === "wait" ? "Waiting for your DNS records" : null, problem: state === "bad" ? "The DNS records didn't check out. Check them and verify again." : null });
}
function ads(g) {
  if (!g || typeof g !== "object" || typeof g.has_key !== "boolean") return UNKNOWN;
  if (!g.has_key || !g.enabled) return is("off");
  return is("on", { since: g.created_at, lastLeadAt: g.last_lead_at, leads: whole(g.leads_30d), waiting: !(g.last_lead_at || g.test_received_at) });
}
function form(forms) {
  if (!Array.isArray(forms)) return UNKNOWN;
  if (!forms.length) return is("off");
  const on = forms.filter((f) => f.enabled), sites = [...new Set(on.flatMap((f) => f.allowed_origins ?? []).map((x) => String(x).replace(/^https?:\/\//, "")))];
  return is(on.length ? "on" : "paused", { forms: forms.length, active: on.length, sites, lastAt: latest(...forms.map((f) => f.last_submission_at)) });
}
// the chat box sends its leads with the website form's key, so it has no status of its own: leads that arrived say it works, and nothing else is claimed
const chat = (leads) => (whole(leads?.website_chat) > 0 ? is("on", { leads: whole(leads.website_chat) }) : is("none"));
function record(rows, mine) {
  if (!Array.isArray(rows)) return UNKNOWN;
  const x = rows.find((r) => r.status !== "disconnected" && mine(low(r.provider), r)); if (!x) return null;
  const state = x.status === "active" ? "on" : x.status === "inactive" ? "paused" : "bad";
  return is(state, { account: x.account_email, since: x.created_at, syncedAt: x.last_synced_at, checkedAt: x.last_checked_at, line: state === "bad" ? "Needs attention" : null,
    problem: state === "bad" ? "This connection stopped working." : x.last_error ? "The last check found a problem." : null });
}
// as the Reviews page reads it (googleProfile.js googleCard): linked and signed in, signed in without a profile, sign in refused, or a profile that was only typed
function profile(p) {
  if (!p || typeof p !== "object") return UNKNOWN;
  const status = p.status ?? "not_connected", signedIn = p.link?.verification === "google_sign_in", info = { account: p.google_email, profile: p.link?.title, since: p.connected_at };
  if (status === "connected" && signedIn) return is("on", info);
  if (status === "connected") return is("bad", { ...info, line: "Choose your profile", problem: "Choose which Google profile belongs to this business." });
  if (status === "needs_reconnect") return is("bad", { ...info, line: "Sign in again to keep reading reviews", problem: "Google stopped accepting the sign in. Connect Google again." });
  if (status !== "disconnected" && p.link && !signedIn) return is("bad", { ...info, line: "Confirm your profile", problem: "Your Google profile isn't confirmed. Connect Google to keep receiving reviews." });
  return is("off");
}

// src: what each read answered, or nothing for a read that failed: { calendars, mail, google, other, forms, profile, leads }. leads: { service: count } from the page's own figures
export function statusOf(service, src = {}) {
  if (service.fixed) return is(service.fixed);
  switch (service.key) {
    case "google_calendar": case "outlook_calendar": return calendar(src.calendars, service.provider);
    case "gmail": return mailbox(src.mail, "gmail", "Gmail");
    case "outlook_mail": return mailbox(src.mail, "outlook", "Outlook");
    case "own_domain": return domain(src.mail);
    case "google_ads": return ads(src.google);
    case "website_form": return form(src.forms);
    case "website_chat": return chat(src.leads);
    case "facebook_instagram": return record(src.other, (p) => /meta|facebook|instagram/.test(p) && !p.includes("whatsapp")) ?? is("ask");
    case "google_business_profile": return profile(src.profile);
    case "shopify": return record(src.other, (p, r) => r.integration_type === "store" || p.includes("shopify")) ?? is("off");
    default: return UNKNOWN;
  }
}

// state -> [the dot and pill color, the status in words, the card's button]. none: a service whose status can't be read with what exists; unknown: the read failed
const LOOK = { on: ["success", "Connected", "Manage"], bad: ["warning", "Action required", "Reconnect"], off: ["plain", "Not connected", "Connect"], ask: ["plain", "Not connected", "Request"], open: ["success", "Ready", "Open"],
  soon: ["plain", "Not available yet", null], wait: ["plain", "Waiting for DNS", "Manage"], paused: ["plain", "Turned off", "Manage"], none: ["plain", "Status not shown", "View"], unknown: ["plain", "Status didn't load", "Try again"] };
const ago = (at, now) => { const t = formatRelative(at, now); return /^(Just now|Yesterday)$/.test(t) ? t.toLowerCase() : t; };
const leadsIn = (n) => `${countWord(n, "lead")} in 30 days`;
// one card: the service, its status, and the one line under its name (what it does, or what it is doing now)
export function cardOf(service, status, { now = Date.now(), leads, words = {} } = {}) {
  const state = LOOK[status.state] ? status.state : "unknown", [t, said, button] = LOOK[state], got = whole(leads?.[service.key]), verb = state === "bad" ? fixVerb(service) : button;
  const note = state === "unknown" ? "Status didn't load" : state === "paused" ? "Turned off" : state === "open" ? `${words.customers || "Clients"}, calls, ${low(words.appointments || "appointments")}` : status.line ? status.line
    : state !== "on" ? null : status.waiting ? "Waiting for the first lead" : service.kind === "Leads" && (got ?? status.leads) != null ? leadsIn(got ?? status.leads)
      : status.syncedAt ? `Synced ${ago(status.syncedAt, now)}` : status.profile || status.account || null;
  return { ...service, ...status, state, t, said, verb, note, lit: ["on", "bad", "open"].includes(state), quiet: ["on", "open"].includes(state) };
}
export const cardsFor = (services, src, opts) => services.map((s) => cardOf(s, statusOf(s, src), opts));

/* ---------- Filters ---------- */
export function shown(cards, kind = "All", query = "") { const q = low(query).trim(); return cards.filter((c) => (kind === "All" || c.kind === kind) && (!q || low(c.name).includes(q))); }
// Add integration lists what isn't connected; a status that didn't load isn't known to be either
export const addable = (cards) => cards.filter((c) => !["on", "open", "unknown"].includes(c.state));
export const needAttention = (cards) => cards.filter((c) => c.state === "bad");

/* ---------- Figures ---------- */
// "n of m": m is what can be connected, so not what isn't available yet and not Export. With a status that didn't load nothing is counted (known: false)
export function figures(cards) {
  const can = cards.filter((c) => !["soon", "open"].includes(c.state)), on = can.filter((c) => c.state === "on").length, bad = needAttention(can), more = can.filter((c) => ["off", "ask", "none"].includes(c.state)).length;
  return { known: !can.some((c) => c.state === "unknown"), connected: on, of: can.length, percent: can.length ? Math.round((on / can.length) * 100) : 0, more, attention: bad.length,
    connectedNote: more ? `${more} more you can connect` : "Nothing more to connect", attentionNote: bad.length ? bad.map((c) => c.name).join(", ") : "Nothing needs attention" };
}
const SOURCE = { website: "Website form", website_form: "Website form", website_chat: "Website chat", chat: "Website chat", google: "Google Ads", google_ads: "Google Ads", meta: "Facebook and Instagram", facebook: "Facebook and Instagram", instagram: "Facebook and Instagram",
  facebook_instagram: "Facebook and Instagram", phone: "Phone calls", call: "Phone calls", referral: "Referrals", walk_in: "Walk ins" };
const SERVICE_OF = { website: "website_form", chat: "website_chat", google: "google_ads", meta: "facebook_instagram", facebook: "facebook_instagram", instagram: "facebook_instagram" };
// a name the server sent that this page has no words for reads as words, never as its key
const plainWords = (k) => { const t = String(k ?? "").replace(/[_-]+/g, " ").replace(/[^A-Za-z0-9 ]/g, "").trim().toLowerCase(); return t ? t[0].toUpperCase() + t.slice(1) : "Other"; };
export const sourceName = (k) => SOURCE[k] ?? NAME[k] ?? plainWords(k);
// the server's answer (zella_integrations_overview), read once: a number that isn't one is left out, never shown as 0. null: no answer to show
export function overviewOf(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const total = whole(raw.leads_30d?.total), by = (Array.isArray(raw.leads_30d?.by_source) ? raw.leads_30d.by_source : []).filter((r) => r && r.source && whole(r.count) != null).map((r) => [String(r.source), whole(r.count)]);
  const byService = {}; for (const [k, n] of by) { const s = NAME[k] ? k : SERVICE_OF[k]; if (s) byService[s] = (byService[s] ?? 0) + n; }
  const crm = typeof raw.other_crm === "string" ? raw.other_crm.trim() : "";
  return { leads: total == null ? null : { total, by, byService }, lastSync: raw.last_sync && time(raw.last_sync.at) !== null ? { at: raw.last_sync.at, service: raw.last_sync.service } : null,
    activity: (Array.isArray(raw.activity) ? raw.activity : []).filter((a) => a && time(a.at) !== null), otherCrm: crm || null };
}
export function leadsFigure(leads) {
  if (!leads) return null;
  const top = [...leads.by].filter(([, n]) => n > 0).sort((a, b) => b[1] - a[1]).slice(0, 3).map(([k, n]) => `${sourceName(k)} ${formatCount(n)}`);
  return { value: formatCount(leads.total), note: leads.total > 0 ? top.join(", ") || "From all sources" : "No leads yet" };
}
// "2 minutes" and "ago", "Just now", "Yesterday" or the date, by the app's own formatter. null: nothing has synced
export function lastSyncFigure(last, now = Date.now()) {
  if (!last) return null;
  const text = formatRelative(last.at, now), m = /^(.*) ago$/.exec(text);
  return { value: m ? m[1] : text, unit: m ? "ago" : "", note: serviceName(last.service) };
}

/* ---------- Activity ---------- */
const FROM = { website_form: "your website form", website_chat: "your website chat" };
// what the server may add to a lead or a review (a name, a service, the stars), shown only when it reads as words: never an id, a key, an address or a provider's error
const CODE = /[_{}=\x3c\x3e]|https?:|[0-9a-f]{8}\W[0-9a-f]{4}|\b[0-9a-f]{16,}\b/i;
const said = (d) => { const t = typeof d === "string" ? d.trim() : ""; return t && t.length <= 120 && !CODE.test(t) ? t : ""; };
// one activity line: its icon and tint (the service's), a title, a second line, and the short form the service's own panel shows
export function activityLine(a, { appointments = "appointments", appointment = "appointment" } = {}) {
  const s = LIST.find((x) => x.key === a?.service), name = serviceName(a?.service), where = s ? name : "a connected service", n = whole(a?.count) ?? 0, icon = s?.icon ?? "link", tint = s?.tint ?? "info", out = (title, sub = "", more = {}) => ({ icon, tint, title, sub, short: sub || title, ...more });
  switch (a?.kind) {
    case "calendar_synced": return out(`${name} synced`, n > 0 ? `${countWord(n, low(appointment), low(appointments))} added to your calendar` : "Your calendar is up to date");
    case "calendar_error": return out(`${name} stopped syncing`, "Reconnect it to continue.", { tint: "warning", short: "Stopped syncing" });
    case "lead": { const title = `${n > 1 ? `${formatCount(n)} new leads` : "New lead"} from ${FROM[a.service] ?? where}`; return out(title, said(a.detail), { short: said(a.detail) || title }); }
    case "review": { const title = n > 1 ? `${formatCount(n)} new Google reviews` : "New Google review"; return out(title, said(a.detail), { short: said(a.detail) || title }); }
    case "connected": return out(`${name} connected`);
    case "disconnected": return out(`${name} disconnected`);
    default: return out(`Activity on ${where}`);
  }
}
export const activityFor = (activity, key) => (activity ?? []).filter((a) => a.service === key);

/* ---------- The side panel ---------- */
// what it does, in three short lines: [icon, color, words]. name: the business's own name for its receptionist
const DOES = {
  calendar: (w) => [["check", "success", `Reads when you are busy, so ${w.name} never books over it`], ["check", "success", `Adds ${low(w.appointments)} booked in Zella Voice to your calendar`], ["block", "plain", "Never changes or deletes your own events"]],
  mailbox: () => [["check", "success", "Sends your customer emails from your own address"], ["check", "success", "Replies arrive in your own inbox"], ["block", "plain", "Never reads the email in your mailbox"]],
  own_domain: () => [["check", "success", "Sends your customer emails from an address on your domain"], ["check", "success", "You add its DNS records once"], ["info", "plain", "Until it is verified, emails come from Zella Voice's address"]],
  google_ads: () => [["check", "success", "Adds leads from your Google Ads lead forms to your leads"], ["check", "success", "Creates a callback task for your team"], ["block", "plain", "Never changes your ads or your budget"]],
  website_form: () => [["check", "success", "Adds inquiries from the form on your website to your leads"], ["check", "success", "Accepts submissions only from the websites you allow"], ["check", "success", "Checks every submission for spam"]],
  website_chat: () => [["check", "success", "Adds inquiries from the chat box on your website to your leads"], ["info", "plain", "Uses the same key and allowed websites as your website form"], ["check", "success", "Checks every submission for spam"]],
  facebook_instagram: () => [["check", "success", "Adds leads from your Facebook and Instagram lead ads to your leads"], ["info", "plain", "The Zella Voice team sets it up for you"], ["block", "plain", "Messages on Facebook and Instagram aren't included"]],
  google_business_profile: () => [["check", "success", "Brings your Google reviews into Reviews"], ["check", "success", "Posts the replies you approve on Google"], ["block", "plain", "Never posts a reply you haven't approved"]],
  shopify: (w) => [["check", "success", `${w.name} tells callers their order status and tracking`], ["info", "plain", "Only when they call from the number on the order or give its email"], ["block", "plain", "Never changes anything in your store"]],
  export: (w) => [["check", "success", `Downloads your ${low(w.customers)}, ${low(w.appointments)} and calls as CSV files`], ["check", "success", "Every time is in UTC and in your business's time zone"], ["info", "plain", "For owners and admins"]],
};
const groupOf = (service) => (service.provider ? "calendar" : ["gmail", "outlook_mail"].includes(service.key) ? "mailbox" : service.key);
export const doesFor = (service, words) => (DOES[groupOf(service)] ?? (() => []))({ name: "Your AI receptionist", customers: "clients", appointments: "appointments", ...words });

// the strip under the name: [tint, icon, words]
export function stripOf(card, now = Date.now()) {
  const s = card.state;
  if (s === "unknown") return ["warning", "error", "This status didn't load."];
  if (s === "bad") return ["warning", "sync_problem", card.problem ?? "This connection needs attention."];
  if (s === "on") return ["success", "check_circle", card.key === "website_chat" ? `Receiving leads. ${leadsIn(card.leads)}.` : card.says ? card.says : card.waiting ? "Set up. Waiting for the first lead from Google." : card.syncedAt ? `Connected and working. Synced ${ago(card.syncedAt, now)}.` : card.provider ? "Connected. No sync yet." : "Connected."];
  if (s === "wait") return ["info", "hourglass_top", card.says ?? "Waiting for your DNS records."];
  if (s === "paused") return ["info", "pause_circle", "Turned off."];
  if (s === "open") return ["success", "check_circle", "Ready to use."];
  if (s === "ask") return ["info", "support_agent", "Not connected. The Zella Voice team sets this up for you."];
  if (s === "none") return ["info", "info", "It uses your website form's key, so it has no status of its own here."];
  return ["info", "link_off", "Not connected."];
}
// the facts the server gave, by the business's clock: [label, value]. Nothing is filled in that wasn't read; an empty value shows as the small dash
const FACTS = {
  calendar: (c, f) => [["Account", c.account], ["Connected on", f.day(c.since)], ["Last sync", f.rel(c.syncedAt) || "No sync yet"]],
  mailbox: (c, f) => [["Account", c.account], ["Connected on", f.day(c.since)]],
  own_domain: (c, f) => [["Address", c.account], ["Domain", c.domain], c.since ? ["Verified on", f.day(c.since)] : ["Last checked", f.rel(c.checkedAt) || "Not checked yet"]],
  google_ads: (c, f) => [["Set up on", f.day(c.since)], ["Last lead", f.rel(c.lastLeadAt) || "No leads yet"]],
  website_form: (c, f) => [["Forms", `${c.active} of ${c.forms} on`], ["Websites", c.sites.join(", ") || "Any website"], ["Last submission", f.rel(c.lastAt) || "No submissions yet"]],
  facebook_instagram: (c, f) => [["Account", c.account], ["Added on", f.day(c.since)], ["Last sync", f.rel(c.syncedAt) || "No sync yet"]],
  google_business_profile: (c, f) => [["Profile", c.profile], ["Account", c.account], ["Connected on", f.day(c.since)]],
  shopify: (c, f) => [["Account", c.account], ["Added on", f.day(c.since)], ["Last checked", f.rel(c.checkedAt) || "Not checked yet"]],
};
export function factsOf(card, { zone, now = Date.now(), leads } = {}) {
  const f = { day: (v) => (v ? formatDate(v, zone) : ""), rel: (v) => (v ? formatRelative(v, now) : "") }, got = whole(leads?.[card.key]) ?? card.leads ?? null;
  const rows = ["on", "bad", "wait", "paused"].includes(card.state) ? FACTS[groupOf(card)]?.(card, f) ?? [] : [];
  if (card.kind === "Leads" && got != null && card.state !== "unknown") rows.push(["Leads in 30 days", formatCount(got)]);
  if (card.problem && card.state !== "bad") rows.push(["Last problem", card.problem]);   // a connection that stopped says why in its strip
  return rows;
}
// the button that puts a connection right: its own sign in again, or its page when the fix isn't a sign in
const fixVerb = (service) => (service.team || ["own_domain", "shopify"].includes(service.key) ? "Manage" : "Reconnect");
// what the panel's buttons do. start: the calendar's own sign in starts here; go: the service's page with its steps; ask: a request to the Zella Voice team
export function actionsOf(card) {
  const s = card.state;
  if (s === "soon") return {};
  if (s === "unknown") return { retry: true };
  if (card.provider) return { start: s === "off" ? "Connect" : s === "bad" ? "Reconnect" : null, stop: s !== "off" };
  if (s === "ask") return { ask: true };
  return { go: card.key === "export" ? "Open export" : s === "off" ? "Set up" : s === "bad" ? fixVerb(card) : "Manage" };
}
// why the calendar's sign in didn't start (calendar-connect's short names), as Settings, Calendar connections says them
export function connectProblem(code, provider) {
  const [name, company] = provider === "outlook" ? ["Outlook", "Microsoft"] : ["Google", "Google"];
  if (code === "provider_not_configured" || code === "not_configured") return `${name} calendars can't be connected yet: Zella Voice's connection with ${company} isn't set up. Contact Zella Voice support.`;
  return code === "not_allowed" ? "Only owners and admins can connect a calendar." : code === "rate_limited" ? "Too many attempts. Wait a minute and try again." : "The calendar sign in couldn't be started. Try again.";
}
// a business has one calendar: connecting this one disconnects the other. null when there is nothing to lose
export function replaces(card, cards) { const other = card.provider && card.state === "off" && cards.find((c) => c.provider && c.key !== card.key && ["on", "bad"].includes(c.state)); return other ? other.name : null; }

/* ---------- Using another CRM, and requests ---------- */
export const crmPick = (saved) => { const name = String(saved ?? "").trim(); return !name || name === "None" ? { choice: "None", other: "" } : CRM_CHOICES.includes(name) && name !== "Another one" ? { choice: name, other: "" } : { choice: "Another one", other: name }; };
// what is saved: no name for None, the name typed for Another one
export function crmName(choice, other = "") {
  if (choice === "None") return { name: null };
  if (choice !== "Another one") return CRM_CHOICES.includes(choice) ? { name: choice } : { problem: "Choose a CRM." };
  const name = other.trim();
  return !name ? { problem: "Enter the name of your CRM." } : name.length > CRM_LIMIT ? { problem: `Use ${CRM_LIMIT} characters or fewer.` } : { name };
}
export const requestProblem = (text) => { const t = String(text ?? "").trim(); return !t ? "Tell us which service you need." : t.length > REQUEST_LIMIT ? `Use ${REQUEST_LIMIT} characters or fewer.` : null; };
export const META_REQUEST = "Please set up Facebook and Instagram lead ads for this business.";
