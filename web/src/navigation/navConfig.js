// The CRM sidebar, as configuration. One shared list of modules for every industry; what a business sees is
// decided by three independent checks, all of which must pass:
//   1. industry availability  - the module is in industry_modules for the business's industry
//   2. business enablement    - the business has it switched on (business_modules, or an enabled record type)
//   3. user permission        - the person's role is allowed (business_members.role)
// The database enforces the same rules (zella_navigation.sql and each page's own role checks); hiding an item here
// is presentation only, never the protection.
//
// Item fields (an item is one row of the menu; its pages are where it leads)
//   id        stable identifier (never shown)
//   group     navigation group id (NAV_GROUPS); items keep the order of this list
//   label     text, or a function of the industry's words and the receptionist's name: (term) => term("customers")
//   icon      Material Symbols name (outline)
//   badge     live counter shown beside it ("urgent", "calls", "messages")
//   pages     the pages the item holds, its own first
//   ownTabs   its page draws them as its own tabs, so no row of links above it
// Page fields: id, label, icon, badge, and
//   page      the CRM page key it opens (routes: /app/<page>)
//   settings  instead of a page: a Settings address, "<category>/<page>"
//   module    module slug, or slugs, that must be available and switched on (industry_modules / business_modules)
//   capability a kind of work that must be on for this business (zella_capabilities: scheduling, checkins, waitlist,
//             dispatch, classes, orders, money, access_vault). Without capability data (older database) it shows,
//             unless capabilityRequired: then it's hidden until the database reports the capability.
//   roles     roles allowed to see it; omitted = every member
//
// Only pages that exist and work are listed. Not built yet, so not shown: Voicemails, AI agents (beyond the
// receptionist), Marketing campaigns. The Leads page holds the Pipeline view.

import { RECEPTIONIST } from "../receptionistName.js";
export const LEAD_ROLES = ["owner", "admin", "manager"];
export const MANAGE_ROLES = ["owner", "admin"];
export const WORK_ROLES = ["owner", "admin", "manager", "staff"];

// The six groups every business has (D-352, docs/ARCHITECTURE.md §18.4a.2). A null label shows no heading.
export const NAV_GROUPS = [
  { id: "home", label: null },
  { id: "customers", label: "Customers" },
  { id: "schedule", label: "Schedule" },
  { id: "operations", label: null }, // named by the industry configuration
  { id: "ai", label: (receptionist) => `${receptionist} and growth` },
  { id: "business", label: "Business" },
];

const AI = "ai-receptionist";
// Every page, once, in the item it belongs to. An item's own page is first in its `pages`; the others are the pages the
// item will hold as tabs. Until each tab is built they keep their own page, linked in a row at the top of the item's
// pages (PageFamily), so nothing is lost and every old address still works. Each page keeps its own gate.
export const NAV_ITEMS = [
  { id: "home", group: "home", label: "Home", icon: "home", badge: "urgent", pages: [
    { id: "today", label: "Home", icon: "home", page: "today" },
  ] },

  { id: "calls", group: "customers", label: "Calls", icon: "call", badge: "calls", ownTabs: true, pages: [
    { id: "calls", label: "All calls", icon: "call", page: "calls", module: "calls" },
    { id: "attention", label: "Needs attention", icon: "support_agent", page: "attention", badge: "attention" },
    { id: "callbacks", label: "Callbacks", icon: "phone_callback", page: "callbacks" },
    { id: "transcripts", label: "Transcripts", icon: "insights", page: "transcripts", module: [AI, "calls"], roles: WORK_ROLES },
  ] },
  { id: "messages", group: "customers", label: "Messages", icon: "chat", badge: "messages", ownTabs: true, pages: [
    { id: "inbox", label: "Inbox", icon: "inbox", page: "inbox" },
    { id: "messages", label: "Texts and emails", icon: "chat", page: "messages" },
    { id: "drafts", label: "Suggested messages", icon: "mark_email_unread", page: "drafts", roles: WORK_ROLES },
    { id: "failed", label: "Sending failed", icon: "error", page: "failed", roles: LEAD_ROLES },
  ] },
  { id: "customers", group: "customers", label: (term) => term("customers"), icon: "group", ownTabs: true, pages: [
    { id: "customers", label: (term) => term("customers"), icon: "group", page: "customers" },
    { id: "leads", label: "Leads", icon: "filter_alt", page: "leads" },
  ] },
  { id: "tasks", group: "customers", label: "Tasks", icon: "task_alt", ownTabs: true, pages: [
    { id: "tasks", label: "Tasks and follow ups", icon: "task_alt", page: "tasks" },
    // Release 3 (sql/zella_record_workflows.sql): approvals waiting, dates coming up and problems holding work up, on any record
    { id: "follow", label: "Follow through", icon: "fact_check", page: "follow" },
  ] },

  { id: "calendar", group: "schedule", label: "Calendar", icon: "calendar_today", pages: [
    { id: "calendar", label: "Calendar", icon: "calendar_today", page: "calendar", capability: "scheduling" },
    // Release 2 (sql/zella_scheduling.sql): the rooms/chairs/bays bookings use, and repeat work
    { id: "resources", label: "Resources", icon: "meeting_room", page: "resources", capability: "scheduling" },
    { id: "recurring", label: "Recurring visits", icon: "event_repeat", page: "recurring", capability: "scheduling" },
    { id: "checkins", label: "Check ins", icon: "how_to_reg", page: "checkins", capability: "checkins" },
    { id: "waitlist", label: "Waitlist", icon: "hourglass_top", page: "waitlist", module: "calendar", capability: "waitlist" },
  ] },

  // the industry's own work: its boards, then its record types (buildNavigation adds those)
  { id: "tables", group: "operations", label: "Tables", icon: "table_restaurant", pages: [
    { id: "tables", label: "Tables", icon: "table_restaurant", page: "tables", capability: "tables" },
  ] },
  { id: "dispatch", group: "operations", label: "Dispatch", icon: "local_shipping", pages: [
    { id: "dispatch", label: "Dispatch", icon: "local_shipping", page: "dispatch", capability: "dispatch", capabilityRequired: true },
  ] },

  { id: "ava", group: "ai", label: (term, receptionist) => receptionist, icon: "record_voice_over", ownTabs: true, pages: [
    { id: "receptionist", label: (term, receptionist) => receptionist, icon: "record_voice_over", page: "receptionist", module: AI, roles: LEAD_ROLES },
    { id: "knowledge", label: "Knowledge base", icon: "menu_book", page: "knowledge", module: AI },
  ] },
  { id: "automations", group: "ai", label: "Automations", icon: "bolt", pages: [
    { id: "automations", label: "Automations", icon: "bolt", page: "automations", module: "automations", roles: LEAD_ROLES },
  ] },
  { id: "reports", group: "ai", label: "Reports", icon: "monitoring", pages: [
    { id: "reports", label: "Reports and analytics", icon: "monitoring", page: "reports", roles: LEAD_ROLES },
    { id: "lead-sources", label: "Lead sources", icon: "hub", page: "lead-sources", roles: MANAGE_ROLES },
    { id: "reviews", label: "Reviews", icon: "rate_review", page: "reviews", roles: LEAD_ROLES },
    { id: "scorecards", label: "Scorecards", icon: "leaderboard", page: "scorecards" },
  ] },

  // one page (billing/crm/BillingHub, D-379): what the business pays Zella Voice, for its owner alone (TEN-9), and what its own customers pay, for whoever works with money.
  // Somebody with only the second sees the item under that page's name
  { id: "money", group: "business", label: "Billing", icon: "receipt_long", ownTabs: true, pages: [
    { id: "billing", label: "Billing", icon: "receipt_long", page: "billing", roles: ["owner"] },
    { id: "money", label: "Customer payments", icon: "payments", page: "money", capability: "money", capabilityRequired: true, roles: WORK_ROLES },
  ] },
  // one page (staff/StaffHub, D-383), named by the industry: people, schedule, time off and on call. A team member sees the schedule and their own time off.
  // The old Team access address opens the same page
  { id: "team", group: "business", label: "Team", icon: "badge", ownTabs: true, pages: [
    { id: "team", label: (term) => term("staff_plural"), icon: "groups", page: "team", roles: WORK_ROLES },
    { id: "access", label: "Team access", icon: "admin_panel_settings", page: "access", roles: MANAGE_ROLES },
  ] },
  // Settings has its own tabs (settings/crm/SettingsHub, D-385); Integrations, Approvals and Security log open the tab that has them, and Spam protection and Customize records are linked from it
  { id: "settings", group: "business", label: "Settings", icon: "settings", ownTabs: true, pages: [
    // below Admin it isn't in the menu, but the address works: everyone's own profile and sign in are there (BusinessApp)
    { id: "settings", label: "Settings", icon: "settings", page: "settings", roles: MANAGE_ROLES },
    { id: "integrations", label: "Integrations", icon: "extension", page: "integrations", roles: MANAGE_ROLES },
    { id: "notifications", label: "Notifications", icon: "notifications", settings: "notifications/history" },
    { id: "spam", label: "Spam protection", icon: "gpp_maybe", page: "spam", roles: LEAD_ROLES },
    // only with industry records to customize (buildNavigation)
    { id: "record-settings", label: "Customize records", icon: "tune", page: "record-settings", roles: LEAD_ROLES },
    { id: "approvals", label: "Approvals", icon: "verified_user", page: "approvals", roles: MANAGE_ROLES },
    { id: "security", label: "Security log", icon: "history", page: "security", roles: MANAGE_ROLES },
  ] },
];

// Turns the configuration into the sidebar for one business and one person.
//   access: { role, modules: Set of enabled module slugs, recordTypes: [...], operationsLabel, configured,
//             capabilities: zella_capabilities() result or undefined, receptionist: its name (the business's own) }
//   term:   the business's words (makeTerm)
// Returns the groups with something to show: [{ id, label, notice, items: [{ id, label, icon, badge, page | settings,
// pages: [{ id, label, icon, page | settings }] }] }]. An item opens the first of its pages this person may see; when that
// isn't its own first page (a plan without Calls keeps Callbacks), the item takes that page's name, so it never promises
// a page that isn't there.
export function buildNavigation(access, term) {
  const receptionist = access.receptionist || RECEPTIONIST;
  const allowed = (item) =>
    [item.module ?? []].flat().every((m) => access.modules.has(m)) && (!item.roles || item.roles.includes(access.role))
    && capabilityOn(access.capabilities, item.capability)
    // pages that only exist once the capabilities update is applied (Money's tables come with it)
    && (!item.capabilityRequired || Boolean(access.capabilities?.[item.capability]));
  const word = (label) => (typeof label === "function" ? label(term, receptionist) : label);

  // The industry's own work: this business's own industry records (crm_record_types), never another industry's.
  const records = (access.recordTypes ?? []).filter((t) => t.enabled && capabilityOn(access.capabilities, t.capability))
    .map((t) => ({ id: `rec:${t.key}`, group: "operations", label: t.plural, icon: t.icon || "folder", page: `rec:${t.key}` }));
  const items = NAV_ITEMS.map((item) => {
    const pages = item.pages.filter((p) => allowed(p) && (p.id !== "record-settings" || records.length || access.configured)).map((p) => ({ ...p, label: word(p.label) }));
    if (!pages.length) return null;
    const own = pages[0].id === item.pages[0].id;
    return { ...item, label: own ? word(item.label) : pages[0].label, icon: own ? item.icon : pages[0].icon, page: pages[0].page, settings: pages[0].settings, pages };
  }).filter(Boolean);

  const all = [...items, ...records.map((r) => ({ ...r, pages: [r] }))];

  return NAV_GROUPS.map((g) => ({
    ...g,
    label: g.id === "operations" ? access.operationsLabel || "Business operations" : typeof g.label === "function" ? g.label(receptionist) : g.label,
    items: all.filter((i) => i.group === g.id),
    notice: g.id === "operations" && !access.configured
      ? "Your industry settings aren't set up yet. The Zella Voice team configures them."
      : null,
  })).filter((g) => g.items.length || g.notice);
}

// Every page in the menu, once each, for "is this page allowed?", the search and the selected state.
export const flatten = (groups) => groups.flatMap((g) => g.items.flatMap((i) => i.pages));

// The menu item a page belongs to (Calls for Callbacks), or null.
export const itemOf = (groups, page) => groups.flatMap((g) => g.items).find((i) => i.pages.some((p) => p === page || (page && p.id === page.id))) ?? null;

// Is a kind of work on for this business? Unknown (no capability data yet) counts as on, so an older database keeps
// today's menu. The server refuses the work itself when it is off; this only decides what is shown.
export function capabilityOn(capabilities, key) {
  if (!key || !capabilities || !capabilities[key]) return true;
  return Boolean(capabilities[key].enabled);
}
