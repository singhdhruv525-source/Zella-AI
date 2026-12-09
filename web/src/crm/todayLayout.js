// Today, industry by industry (CRM redesign batch 1; docs/superpowers/specs/2026-12-09-crm-batch1-design.md).
// It only chooses the order and the words of what Today already reads: no figure, list or card here exists without
// a Zella Voice feature behind it (docs/superpowers/specs/crm-feature-map.md). Pages and figures follow the business's
// capabilities (zella_capabilities) and role, and every word comes from the business's own terms (makeTerm).
import { termSentence } from "../businessWorkspace.js";
import { todayConfig } from "../todayConfig.js";

// The family each of the 28 industries belongs to; anything else gets the general layout.
export const TODAY_FAMILY = {
  hvac: "field", plumbing: "field", electrical: "field", "home-services": "field", "cleaning-services": "field",
  "pest-control": "field", "landscaping-lawn-care": "field", "property-management": "field",
  dental: "health", healthcare: "health", "pet-care-veterinary": "health",
  restaurant: "hospitality", hospitality: "hospitality",
  "beauty-salon": "beauty", "spa-wellness": "beauty",
  fitness: "learning", education: "learning", childcare: "learning",
  legal: "advisory", "financial-services": "advisory", insurance: "advisory", "professional-services": "advisory",
  "real-estate": "advisory", travel: "advisory", "photography-events": "advisory",
  automotive: "auto",
  ecommerce: "commerce",
  other: "general",
};
export const todayFamily = (slug) => TODAY_FAMILY[slug] ?? "general";

// What each family leads with: the figures, then the cards, in order. Each entry is dropped where the business's
// capabilities or the person's role don't allow it (GATES below), then the figures are cut to six.
const FAMILIES = {
  field: {
    stats: ["jobs", "unassigned", "callbacks", "missed", "leads", "ai", "spam"],
    sections: ["list", "needsRecord", "callbacks", "activity", "work", "records", "tasks", "upcoming", "week"],
    actions: ["book", "lead"],
  },
  health: {
    stats: ["bookings", "arrived", "callbacks", "leads", "missed", "waitlist", "ai", "spam"],
    sections: ["list", "needsRecord", "callbacks", "tasks", "work", "records", "activity", "upcoming", "week"],
    actions: ["book", "lead"],
  },
  hospitality: {
    stats: ["bookings", "guests", "waitlist", "arrived", "missed", "ai", "leads", "spam"],
    sections: ["list", "tables", "activity", "top", "upcoming", "callbacks", "tasks", "records", "week"],
    actions: ["book", "walkin"],
  },
  beauty: {
    stats: ["bookings", "arrived", "leads", "waitlist", "missed", "ai", "spam"],
    sections: ["list", "top", "activity", "upcoming", "callbacks", "tasks", "work", "records", "week"],
    actions: ["book", "walkin"],
    staffFirst: true,
  },
  learning: {
    stats: ["bookings", "arrived", "leads", "callbacks", "missed", "ai", "spam"],
    sections: ["list", "upcoming", "activity", "callbacks", "tasks", "work", "records", "week"],
    actions: ["book", "lead"],
  },
  advisory: {
    stats: ["leads", "callbacks", "bookings", "work", "missed", "ai", "spam"],
    sections: ["callbacks", "work", "list", "records", "tasks", "activity", "upcoming", "week"],
    actions: ["lead", "book"],
  },
  auto: {
    stats: ["bookings", "arrived", "work", "callbacks", "missed", "leads", "ai"],
    sections: ["list", "needsRecord", "work", "records", "callbacks", "activity", "tasks", "week"],
    actions: ["book", "walkin"],
  },
  commerce: {
    stats: ["callbacks", "work", "leads", "missed", "ai", "spam"],
    sections: ["callbacks", "tasks", "work", "records", "activity", "week"],
    actions: ["lead", "callback"],
  },
  general: {
    stats: ["bookings", "arrived", "leads", "callbacks", "missed", "ai", "spam"],
    sections: ["list", "activity", "callbacks", "tasks", "work", "records", "upcoming", "top", "week"],
    actions: ["book", "lead"],
  },
};

const LEAD_ROLES = ["owner", "admin", "manager"];
const MAX_STATS = 6;

// Is a kind of work on? The same rule as the menu (navConfig.js): no capability data counts as on, except dispatch,
// which shows only once the database reports it (capabilityRequired).
function capOn(capabilities, key, required = false) {
  if (!capabilities || !capabilities[key]) return !required;
  return Boolean(capabilities[key].enabled);
}

function gates({ capabilities, role, industry }) {
  const scheduling = capOn(capabilities, "scheduling");
  const dispatch = scheduling && capOn(capabilities, "dispatch", true);
  const cfg = todayConfig(industry);
  return {
    scheduling, dispatch, cfg,
    checkins: scheduling && capOn(capabilities, "checkins"),
    waitlist: scheduling && capOn(capabilities, "waitlist"),
    tables: scheduling && capOn(capabilities, "tables"),
    guests: scheduling && cfg.guests,
    walkIn: scheduling && cfg.walkIn,
    spam: LEAD_ROLES.includes(role),
    canEdit: Boolean(role) && role !== "viewer",
  };
}

const STAT_OK = {
  jobs: (g) => g.dispatch, unassigned: (g) => g.dispatch, bookings: (g) => g.scheduling && !g.dispatch,
  arrived: (g) => g.checkins, guests: (g) => g.guests, waitlist: (g) => g.waitlist, spam: (g) => g.spam,
  callbacks: () => true, leads: () => true, missed: () => true, ai: () => true, work: () => true,
};
const SECTION_OK = {
  list: (g) => g.scheduling, tables: (g) => g.tables, top: (g) => g.scheduling, upcoming: (g) => g.scheduling,
  needsRecord: (g) => g.scheduling,
};
const ACTION_OK = { book: (g) => g.scheduling, walkin: (g) => g.walkIn, lead: () => true, callback: () => true };

const STAT_ICON = {
  jobs: "home_repair_service", unassigned: "person_alert", bookings: "event", arrived: "how_to_reg", guests: "groups",
  waitlist: "hourglass_top", callbacks: "phone_callback", leads: "person_add", missed: "phone_missed", ai: "smart_toy",
  work: "pending_actions", spam: "gpp_maybe",
};

function words(term, isToday) {
  const s = termSentence(term);
  const day = (w) => (isToday ? `${w} today` : w);
  const todays = (key) => (isToday ? `Today's ${s(key)}` : term(key));
  return { s, day, todays };
}

function statLabel(key, term, g, isToday) {
  const { s, day } = words(term, isToday);
  return {
    jobs: day(term("jobs")), unassigned: "Unassigned", bookings: day(term("bookings")), arrived: g.cfg.arrived,
    guests: `Total ${s("customers")}`, waitlist: "On the waitlist", callbacks: "Callbacks due", leads: day(term("leads")),
    missed: "Missed calls", ai: "AI answered calls", work: "Open work", spam: "Spam",
  }[key];
}

function sectionFor(key, term, g, isToday, list, canEdit) {
  const { s, todays } = words(term, isToday);
  if (key === "list") {
    const plural = list === "jobs" ? "jobs" : "bookings";
    return {
      key, title: todays(plural),
      empty: {
        title: `No ${s(plural)} ${isToday ? "today" : "this day"}`,
        body: canEdit ? `Book one with New ${s("booking")}.` : "They appear here once booked.",
      },
      action: list === "jobs" ? { label: `View ${s("jobs")}`, page: "dispatch" } : { label: "View calendar", page: "calendar" },
    };
  }
  const fixed = {
    callbacks: { title: "Callbacks due", empty: { title: "No callbacks due", body: "Callbacks your AI receptionist or your team set appear here when they are due." }, action: { label: "View callbacks", page: "callbacks" } },
    activity: { title: "AI receptionist activity" },
    week: { title: "Calls this week", action: { label: "View calls", page: "calls" } },
    work: { title: "Open work" },
    records: {},
    needsRecord: {},
    tables: { title: "Table layout", action: { label: "View full layout", page: "tables" } },
    top: { title: `Top ${s("customers")}`, action: { label: "View all", page: "customers" } },
    tasks: { title: "Follow ups", empty: { title: "Nothing to follow up", body: "Follow ups from calls, leads and your team appear here." }, action: { label: "View all", page: "tasks" } },
    upcoming: { title: `Upcoming ${s("bookings")}`, empty: { title: "Nothing in the next 7 days" }, action: { label: "View calendar", page: "calendar" } },
    connect: {},
  }[key];
  return { key, ...fixed };
}

function actionFor(key, term, industry) {
  const { s } = words(term, true);
  return {
    book: { key, label: `New ${s("booking")}`, icon: "add" },
    walkin: { key, label: industry === "restaurant" ? "Seat a walk in" : "Add a walk in", icon: "directions_walk" },
    lead: { key, label: `Add ${s("lead")}`, icon: "person_add" },
    callback: { key, label: "New callback", icon: "phone_callback" },
  }[key];
}

// The redesigned Today for this business and this person.
export function todayLayout({ industry, capabilities, role, term, isToday = true }) {
  const family = todayFamily(industry);
  const f = FAMILIES[family];
  const g = gates({ capabilities, role, industry });
  const list = g.dispatch ? "jobs" : g.scheduling ? "bookings" : null;
  const stats = f.stats.filter((k) => STAT_OK[k](g)).slice(0, MAX_STATS)
    .map((key) => ({ key, label: statLabel(key, term, g, isToday), icon: STAT_ICON[key] }));
  const sections = f.sections.filter((k) => (SECTION_OK[k] ?? (() => true))(g))
    .map((k) => sectionFor(k, term, g, isToday, list, g.canEdit))
    .map((sec) => (sec.key === "work" && !g.scheduling ? { ...sec, wide: true } : sec));
  let actions = g.canEdit ? f.actions.filter((k) => ACTION_OK[k](g)) : [];
  if (g.canEdit && !actions.length) actions = ["lead"];
  return {
    family, list, stats, sections, arrived: g.cfg.arrived, arrivedTab: g.checkins, staffFirst: Boolean(f.staffFirst),
    actions: actions.slice(0, 2).map((k, n) => ({ ...actionFor(k, term, industry), primary: n === 0 })),
  };
}

// Today as it is on the live menu, kept until the owner merges the redesign: the same cards in today's order.
export function legacyTodayLayout({ capabilities, tablesOn, term = (k) => k, isToday = true, role = "owner", industry }) {
  const g = gates({ capabilities, role, industry });
  const scheduling = g.scheduling;
  const keys = scheduling
    ? ["list", "activity", tablesOn && "tables", "week", "work", "needsRecord", "records", "top", "tasks", "upcoming", "connect"]
    : ["work", "activity", "week", "records", "tasks", "connect"];
  const list = scheduling ? "bookings" : null;
  return {
    family: "legacy", list, legacy: true, arrived: g.cfg.arrived, arrivedTab: true, staffFirst: false, actions: [],
    stats: [],
    sections: keys.filter(Boolean).map((k) => ({ ...sectionFor(k, term, g, isToday, list, g.canEdit), ...(k === "work" && !scheduling ? { wide: true } : {}) })),
  };
}
