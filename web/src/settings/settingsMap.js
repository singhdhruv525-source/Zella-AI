// The business Settings, as data (CRM redesign, settings batch 1; spec docs/superpowers/specs/2026-12-09-crm-settings-design.md).
// Twelve sections in four home groups, and My profile apart. Each page (or each tab of a merged page) names the pages
// of the old Settings it shows, as "<old section>/<old page>": BusinessSettings.jsx keeps every page component in its
// registry under that id, so a page is drawn exactly as before; only where it sits, its title and its tabs change.
// Pages that left Settings are in MOVED_OUT (their one home is a menu page), pages not built yet are in HIDDEN. Old
// addresses settings/<section>/<page> keep working through resolveSettings. Pure: tested in web/tests/settingsMap.test.mjs.

export const PERSONAL = "me";

const pg = (key, label, from = [`_/${key}`], extra = {}) => ({ key, label, from, ...extra });
const tab = (key, label, from, extra = {}) => ({ key, label, from, ...extra });
const tabbed = (key, label, tabs, extra = {}) => ({ key, label, from: [], tabs, ...extra });

// "_" in a default id stands for the section's own key (filled in below)
const RAW = [
  { key: "profile", label: "Business profile", icon: "storefront", blurb: "Name, address, hours and branding", pages: [
    pg("info", "Business information"), pg("address", "Address"), pg("hours", "Hours and holidays"),
    pg("locale", "Time zone and locale"), pg("branding", "Branding"),
  ] },
  { key: "industry", label: "Your industry", icon: "tune", blurb: "What you do, your words and your services", pages: [
    pg("profile", "Industry profile"),
    tabbed("capabilities", "What your business does", [
      tab("capabilities", "What you do", ["industry/capabilities"]), tab("modules", "Modules", ["industry/modules"]),
    ]),
    pg("terminology", "Words"),
    tabbed("services", "Services", [
      tab("catalog", "Service catalog", ["industry/services", "receptionist/services"]),
      tab("types", "Appointment types", ["calendar/types"], { term: (t) => `${t("appointment")} types` }),
    ]),
    pg("tables", "Tables and seating", undefined, { needs: "tables" }),
    pg("workflows", "Workflow rules"),
  ] },
  { key: "team", label: "Team and access", icon: "badge", blurb: "Who works here and what they can do", pages: [
    pg("members", "Team members", ["team/members", "team/invitations", "security/team"]),
    pg("roles", "Roles and permissions"), pg("availability", "Availability"),
    tabbed("assignment", "Assignment", [tab("work", "Work", ["team/assignment"]), tab("leads", "Leads", ["crm/assignment"])]),
  ] },
  { key: "receptionist", label: "AI receptionist", icon: "record_voice_over", blurb: "How your AI receptionist sounds and what it knows", pages: [
    pg("overview", "Overview"), pg("voice", "Voice and personality"), pg("languages", "Languages"),
    tabbed("knowledge", "Knowledge", [
      tab("business", "Business knowledge", ["receptionist/knowledge"]), tab("website", "Website sources", ["receptionist/website"]),
    ]),
    tabbed("calls", "Call handling", [
      tab("calls", "Call handling", ["receptionist/calls"]), tab("escalation", "Escalation and fallback", ["receptionist/escalation"]),
    ]),
    pg("booking", "Booking by phone"), pg("testing", "Testing"), pg("versions", "Version history"),
  ] },
  { key: "phone", label: "Phone", icon: "call", blurb: "Your number, forwarding and recording", pages: [
    pg("numbers", "Phone numbers"), pg("setup", "Phone setup"), pg("routing", "Call routing"),
    pg("recording", "Recording and privacy"), pg("troubleshooting", "Troubleshooting", ["phone/troubleshooting", "integrations/health"]),
  ] },
  { key: "messages", label: "Messages and email", icon: "forum", blurb: "Texts, email address and templates", pages: [
    pg("config", "Messaging setup"), pg("business-email", "Business email address"), pg("templates", "Templates"),
    pg("rules", "Communication rules"), pg("history", "Delivery history"),
  ] },
  { key: "calendar", label: "Calendar and booking", icon: "calendar_today", blurb: "How booking works and the reminders it sends", pages: [
    pg("settings", "Calendar settings"), pg("rules", "Scheduling rules"),
    pg("notifications", "Appointment notifications", undefined, { term: (t) => `${t("appointment")} notifications` }),
  ] },
  { key: "crm", label: "Customers and records", term: (t) => `${t("customers")} and records`, icon: "group", blurb: "Records, fields, leads and forms", pages: [
    tabbed("fields", "Record types and fields", [
      tab("records", "Customer records", ["crm/records"]), tab("fields", "Custom fields", ["crm/fields", "industry/fields"]),
    ]),
    tabbed("leads", "Leads", [tab("sources", "Lead sources", ["crm/leads"]), tab("questions", "Qualifying questions", ["crm/questions"])]),
    pg("pipeline", "Pipeline"), pg("forms", "Website forms"), pg("communication", "Customer communication"),
    pg("export", "Import and export", ["crm/export", "reports/export"]),
  ] },
  { key: "notifications", label: "Notifications", icon: "notifications", blurb: "Who hears about what", pages: [
    pg("team", "Team notification rules"), pg("usage", "Usage notifications"),
  ] },
  { key: "billing", label: "Billing and plan", icon: "credit_card", blurb: "Plan, usage, invoices and payments", pages: [
    pg("plan", "Current plan"),
    tabbed("usage", "Usage", [
      tab("charges", "Usage and charges", ["billing/usage", "phone/usage"]), tab("calling", "Calling usage", ["billing/calling"]),
      tab("protection", "AI usage protection", ["billing/protection"]),
    ]),
    pg("invoices", "Invoices and payments"), pg("balances", "Balances and packs"), pg("auto-reload", "Auto reload"),
    pg("offers", "Offers and promo codes"), pg("payment-methods", "Payment methods"), pg("changes", "Plan changes"),
    pg("cancellation", "Cancellation", undefined, { apart: true }),
  ] },
  { key: "security", label: "Security and privacy", icon: "shield", blurb: "Sign in, approvals, history and your data", pages: [
    pg("account", "Account security"), pg("approvals", "Approvals", [], { own: "security/approvals" }),
    pg("audit", "Audit history", ["security/audit", "team/security"]), pg("privacy", "Privacy"),
    pg("data", "Data management", undefined, { apart: true }),
  ] },
  { key: "help", label: "Help and support", icon: "help", blurb: "Support requests, status and feedback", pages: [
    pg("tickets", "Support requests"), pg("status", "System status"), pg("feedback", "Feedback"),
  ] },
  { key: PERSONAL, label: "My profile", icon: "person", blurb: "Your name, sign in and look", pages: [
    pg("profile", "Profile"), pg("security", "Sign in and security"), pg("appearance", "Appearance"), pg("logout", "Sign out"),
  ] },
];

// Each page's icon on its row (Material Symbols, as the menu uses)
const PAGE_ICONS = {
  "profile/info": "storefront", "profile/address": "location_on", "profile/hours": "schedule", "profile/locale": "public", "profile/branding": "palette",
  "industry/profile": "category", "industry/capabilities": "checklist", "industry/terminology": "translate", "industry/services": "sell",
  "industry/tables": "table_restaurant", "industry/workflows": "account_tree",
  "team/members": "group", "team/roles": "admin_panel_settings", "team/availability": "event_available", "team/assignment": "assignment_ind",
  "receptionist/overview": "record_voice_over", "receptionist/voice": "graphic_eq", "receptionist/languages": "language", "receptionist/knowledge": "menu_book",
  "receptionist/calls": "alt_route", "receptionist/booking": "event", "receptionist/testing": "fact_check", "receptionist/versions": "history",
  "phone/numbers": "dialpad", "phone/setup": "phone_forwarded", "phone/routing": "call_split", "phone/recording": "mic", "phone/troubleshooting": "build",
  "messages/config": "sms", "messages/business-email": "alternate_email", "messages/templates": "description", "messages/rules": "rule", "messages/history": "outbox",
  "calendar/settings": "calendar_month", "calendar/rules": "event_busy", "calendar/notifications": "notifications_active",
  "crm/fields": "view_list", "crm/leads": "filter_alt", "crm/pipeline": "view_kanban", "crm/forms": "web", "crm/communication": "mark_email_read", "crm/export": "import_export",
  "notifications/team": "groups", "notifications/usage": "data_usage",
  "billing/plan": "workspace_premium", "billing/usage": "data_usage", "billing/invoices": "receipt_long", "billing/balances": "account_balance_wallet",
  "billing/auto-reload": "autorenew", "billing/offers": "redeem", "billing/payment-methods": "credit_card", "billing/changes": "swap_vert", "billing/cancellation": "cancel",
  "security/account": "lock", "security/approvals": "verified_user", "security/audit": "history", "security/privacy": "privacy_tip", "security/data": "database",
  "help/tickets": "support_agent", "help/status": "monitor_heart", "help/feedback": "feedback",
  "me/profile": "person", "me/security": "password", "me/appearance": "contrast", "me/logout": "logout",
};

export const SECTIONS = RAW.map((s) => ({ ...s, pages: s.pages.map((p) => ({ ...p, icon: PAGE_ICONS[`${s.key}/${p.key}`], from: p.from.map((id) => id.replace(/^_\//, `${s.key}/`)) })) }));

export const HOME_GROUPS = [
  { key: "business", label: "Your business", sections: ["profile", "industry", "team"] },
  { key: "reach", label: "How customers reach you", sections: ["receptionist", "phone", "messages"] },
  { key: "work", label: "How your work runs", sections: ["calendar", "crm", "notifications"] },
  { key: "money", label: "Money and safety", sections: ["billing", "security", "help"] },
];

// Pages that left Settings for their one home, a menu page (the key the CRM's address uses).
const to = (page, notice) => (notice ? { page, notice } : { page });
export const MOVED_OUT = {
  "automations/library": to("automations"), "automations/events": to("automations"), "automations/history": to("automations"),
  "automations/suggestions": to("automations"), "automations/recovery": to("failed"),
  "integrations/available": to("integrations"), "integrations/calendar": to("integrations"), "calendar/connections": to("integrations"),
  "reports/reporting": to("reports"), "reports/performance": to("reports"),
  "messages/reviews": to("reviews"),
  "notifications/history": to("today", "Notification history is in the bell at the top of the page."),
};
// Whole old sections that left, for an address with no page
const MOVED_SECTIONS = { automations: "automations", integrations: "integrations", reports: "reports" };

// Not built yet, so not shown; an old address opens the settings home.
export const HIDDEN = ["reports/dashboard", "help/center"];

// A section's title in the industry's words where it has them ("Patients and records" for a dental clinic).
export const sectionLabel = (s, term = (k) => k) => (s.term ? s.term(term) : s.label);

export const settingsPath = (section, page, tabKey) => ["settings", section, page, tabKey].filter(Boolean).join("/");

export function sectionsFor({ tables = false } = {}) {
  return SECTIONS.map((s) => ({ ...s, pages: s.pages.filter((p) => p.needs !== "tables" || tables) }));
}

// Where an old page id is shown now: { section, page, tab } or null.
function homeOf(id, sections) {
  for (const s of sections) for (const p of s.pages) {
    if (p.tabs) { const t = p.tabs.find((x) => x.from.includes(id)); if (t) return { section: s.key, page: p.key, tab: t.key }; }
    else if (p.from.includes(id)) return { section: s.key, page: p.key, tab: null };
  }
  return null;
}

/**
 * What the address settings/<section>/<page>/<tab> shows.
 * Returns { kind: "home" }, { kind: "section", section }, { kind: "page", section, page, tab } (tab null for a page
 * without tabs), with wrong: true when the address asked for something that isn't there, or
 * { kind: "redirect", to, notice? } where `to` is a settings address or a menu page key.
 */
export function resolveSettings(section, page, tabKey, { tables = false } = {}) {
  if (!section) return { kind: "home" };
  const sections = sectionsFor({ tables });
  const s = sections.find((x) => x.key === section);
  const id = page ? `${section}/${page}` : null;
  const p = s && page ? s.pages.find((x) => x.key === page) : null;
  if (p) {
    if (!p.tabs) return { kind: "page", section, page, tab: null };
    const asked = tabKey ? p.tabs.find((t) => t.key === tabKey) : p.tabs.find((t) => t.from.includes(id));
    const out = { kind: "page", section, page, tab: (asked ?? p.tabs[0]).key };
    return tabKey && !asked ? { ...out, wrong: true } : out;
  }
  if (id) {
    const home = homeOf(id, sections);
    if (home) return { kind: "redirect", to: settingsPath(home.section, home.page, home.tab) };
    if (Object.hasOwn(MOVED_OUT, id)) {
      const m = MOVED_OUT[id];
      return m.notice ? { kind: "redirect", to: m.page, notice: m.notice } : { kind: "redirect", to: m.page };
    }
    if (HIDDEN.includes(id)) return { kind: "redirect", to: "settings" };
  }
  if (Object.hasOwn(MOVED_SECTIONS, section)) return { kind: "redirect", to: MOVED_SECTIONS[section] };
  if (!s) return { kind: "home", wrong: true };
  return page ? { kind: "section", section, wrong: true } : { kind: "section", section };
}

// While the business's tables setting is still loading (null or not passed), an address to a page that needs it
// resolves as if it were on, but the page list leaves it out: show the wait, not another page (CodeAnt on #748).
export function waitingForTables(r, tables) {
  if (tables != null || r?.kind !== "page") return false;
  const p = SECTIONS.find((s) => s.key === r.section)?.pages.find((x) => x.key === r.page);
  return p?.needs === "tables";
}

const plain = (x) => String(x ?? "").toLowerCase().replace(/-/g, " ").replace(/\s+/g, " ");

/**
 * Settings search: every page and every tab, by its title, its section and the keywords of the old pages it shows.
 * term (optional) gives the industry's words for titles that use them.
 * Returns [{ path, title, where }] in the order of the settings.
 */
export function searchSettings(query, sections, keywordsOf, term = (k) => k) {
  const words = plain(query).trim().split(" ").filter(Boolean);
  if (!words.length) return [];
  const hit = (text) => { const hay = plain(text); return words.every((w) => hay.includes(w)); };
  const out = [];
  for (const s of sections) for (const p of s.pages) {
    const title = p.term ? p.term(term) : p.label;
    const where = sectionLabel(s, term);
    const items = p.tabs
      ? p.tabs.map((t) => ({ path: settingsPath(s.key, p.key, t.key), title: t.term ? t.term(term) : t.label, where: `${where}, ${title}`, text: `${s.label} ${where} ${title} ${t.label} ${t.from.map(keywordsOf).join(" ")}` }))
      : [{ path: settingsPath(s.key, p.key), title, where, text: `${s.label} ${where} ${title} ${[...p.from, p.own].filter(Boolean).map(keywordsOf).join(" ")}` }];
    for (const i of items) if (hit(i.text)) out.push({ path: i.path, title: i.title, where: i.where });
  }
  return out;
}
