// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { emptyTexting, textingFromServer, textingRow } from "./textingSteps.js";
import { documentState } from "./ownerDocs.js";
import { automationDefaultsFor } from "../industryAutomations";
import { DOCUMENT_KINDS, missingDetails, onboardingFor } from "../onboardingConfig";
import { voiceSummary } from "../settings/voiceChoices";
import { fallbackSaved } from "./fallback.js";
import { DAYS, DEFAULT_AUTOMATIONS, SPAM_DEFAULTS, TERM_FALLBACKS, emptyHours } from "./options";
import { dayFromRows } from "./hoursRanges.js";
import { detailsFromSaved, extraDetailsFromSaved, servicesFromSaved } from "./stepSaves.js";

export function emptySetup() {
  return {
    business: {
      name: "", legalName: "", industryId: "", email: "", phone: "",
      website: "", addressLine1: "", addressLine2: "", city: "", state: "",
      postalCode: "", country: "US", timezone: "",
    },
    texting: emptyTexting(),
    textingInfo: null,
    owner: { name: "", email: "", phone: "" },
    invitation: null,
    terminology: { industry: {}, overrides: {} },
    modules: [],
    operations: {
      hours: emptyHours(), about: "", services: [], details: {}, extraDetails: [],
      booking: { defaultMinutes: 30, bufferMinutes: 0, minNoticeHours: 2, maxDaysAhead: 60, arrivalWindowMinutes: 0 },
    },
    team: [],
    documents: [],
    documentsAvailable: true,
    spam: { ...SPAM_DEFAULTS },
    spamAvailable: true,
    receptionist: {
      name: "AI Receptionist",
      greeting: "",
      language: "en-US",
      voiceId: "",   // "" = Zella Voice's default voice (sql/zella_cartesia_voices.sql)
      personality: "professional",
      instructions: "",
      about: "",
      serviceArea: "",
      hours: emptyHours(),
      services: [],
      faqs: [],
      policies: {},
      capabilities: ["answer_questions", "answer_calls", "collect_customer_info", "take_messages"],
      escalation: {
        triggers: ["customer_requests_human", "unknown_answer", "upset_customer", "emergency"],
        transferTo: { type: "owner", name: "", phone: "" },
      },
      bookingNotes: "",
      restrictions: "",
    },
    integrations: {
      phone: { mode: "new_number", areaCode: "", existingNumber: "", forwardWhen: "always" },
      transferNumber: "",
      fallbackNumber: "",
      calendar: "none",
      email: "none",
      leadSources: { meta: false, website: false, google: false },
      textsCustomers: true,
    },
    automations: structuredClone(DEFAULT_AUTOMATIONS),
    dailyReport: { enabled: false, hour: "", roles: ["owner"], period: "yesterday" },
    industryRules: [],
    onboardingStatus: "started",
    savedSteps: {},
    savedStepsFrom: null,
    liveSyncPending: {},
  };
}

// Converts the server's saved data into the wizard's form state.
export function fromServer(data, industries = []) {
  const setup = emptySetup();
  const b = data.business;
  const setupData = b.setup_data || {};
  const kb = data.receptionist.knowledgeBase || {};
  const esc = data.receptionist.escalationRules || {};
  const voice = data.receptionist.voiceConfig || {};
  const integrations = setupData.integrations;

  setup.business = {
    name: b.name || "", legalName: b.legal_name || "", industryId: b.industry_id || "",
    email: b.email || "", phone: b.phone || "", website: b.website || "",
    addressLine1: b.address_line_1 || "", addressLine2: b.address_line_2 || "",
    city: b.city || "", state: b.state || "", postalCode: b.postal_code || "",
    country: b.country || "US", timezone: b.timezone || "",
  };

  setup.invitation = data.invitation;
  setup.owner = {
    name: data.invitation?.owner_name || "",
    email: data.invitation?.email || "",
    phone: setupData.owner?.phone || "",
  };

  setup.terminology = data.terminology;
  setup.modules = data.modules;

  const hours = emptyHours();
  for (const [day] of DAYS) {
    const saved = kb.hours?.[day];
    if (saved?.closed) hours[day] = { closed: true, open: "", close: "" };
    else if (saved?.open) hours[day] = { closed: false, open: saved.open, close: saved.close, extra: Array.isArray(saved.ranges) ? saved.ranges.slice(1) : [] };
  }

  const hasConfig = Boolean(data.receptionist.personality);

  setup.callerGreeting = typeof data.callerGreeting === "string" ? data.callerGreeting : null;
  // step 3's texting registration (D-303): null when the server has no texting tables yet
  setup.texting = textingFromServer(data.texting, String(data.business?.name ?? "").trim() || "The business");
  setup.textingInfo = data.texting && typeof data.texting === "object" ? data.texting : null;
  setup.receptionist = {
    ...setup.receptionist,
    name: data.receptionist.name || "AI Receptionist",
    greeting: voice.greeting || data.terminology.industry?.voice?.greeting || "",
    language: voice.language || "en-US",
    voiceId: typeof voice.voice_id === "string" ? voice.voice_id : "",
    personality: data.receptionist.personality || "professional",
    instructions: data.receptionist.tone || "",
    about: kb.about || "",
    serviceArea: kb.service_area || "",
    hours,
    services: kb.services || [],
    faqs: kb.faqs || [],
    policies: kb.policies || {},
    capabilities: hasConfig ? data.receptionist.capabilities || [] : setup.receptionist.capabilities,
    escalation: hasConfig
      ? {
          triggers: esc.triggers || [],
          transferTo: {
            type: esc.transfer_to?.type || "owner",
            name: esc.transfer_to?.name || "",
            phone: esc.transfer_to?.phone || "",
          },
        }
      : setup.receptionist.escalation,
    bookingNotes: data.receptionist.appointmentRules?.notes || "",
    restrictions: (kb.restrictions || []).join("\n"),
  };

  // "Will this business text its customers?" starts from the industry: yes when it offers texting (owner, 14 Dec 2026)
  const offersTexting = (data.modules ?? []).some((m) => m.slug === "sms");
  setup.integrations = { ...setup.integrations, textsCustomers: offersTexting };
  if (integrations) {
    setup.integrations = {
      phone: {
        mode: integrations.phone?.mode === "existing_number" ? "call_forwarding" : integrations.phone?.mode || "new_number",
        areaCode: integrations.phone?.area_code || "",
        existingNumber: integrations.phone?.forward_from || integrations.phone?.existing_number || "",
        forwardWhen: integrations.phone?.forward_when || "always",
      },
      transferNumber: integrations.transfer_number || "",
      fallbackNumber: integrations.fallback_number || "",
      calendar: integrations.calendar || "none",
      email: integrations.email || "none",
      leadSources: { ...setup.integrations.leadSources, ...integrations.lead_sources },
      textsCustomers: typeof integrations.texts_customers === "boolean" ? integrations.texts_customers : offersTexting,
    };
  }

  // The industry decides which automations start switched on. Anything the admin
  // already saved for this business wins over those defaults.
  const industryName = industries.find((i) => i.id === setup.business.industryId)?.name;
  setup.automations = automationDefaultsFor(industryName);
  setup.automationsFromIndustry = industryName || "";
  // running: on when the step loaded, so a save keeps it on even when the plan doesn't include it (CodeAnt on #846)
  setup.industryRules = (data.industryRules || []).map((r) => ({ ...r, running: r.enabled === true }));
  if (data.dailyReport) {
    setup.dailyReport = {
      enabled: data.dailyReport.enabled === true,
      hour: Number.isInteger(data.dailyReport.local_hour) ? String(data.dailyReport.local_hour) : "",
      roles: data.dailyReport.recipient_roles?.length ? data.dailyReport.recipient_roles : ["owner"],
      period: data.dailyReport.period || "yesterday",
    };
  }
  for (const row of data.automations || []) {
    if (setup.automations[row.trigger_type]) {
      setup.automations[row.trigger_type] = {
        enabled: row.status !== "disabled",
        running: row.status !== "disabled",
        settings: { ...setup.automations[row.trigger_type].settings, ...row.trigger_config },
      };
    }
  }

  // Hours and services: the hours table wins (the CRM and bookings read it); older drafts only have the AI's copy.
  const days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
  const opsHours = emptyHours();
  if (data.hours?.length) {
    for (const [day] of DAYS) {
      // every range of the day, a break kept (hoursRanges.js); never merged into first open to last close
      opsHours[day] = dayFromRows(data.hours.filter((r) => days[r.weekday] === day));
    }
  } else {
    Object.assign(opsHours, hours);
  }
  const saved = data.operations || {};
  const industrySlug = industries.find((i) => i.id === setup.business.industryId)?.slug;
  const cfg = onboardingFor(industrySlug);
  setup.operations = {
    hours: opsHours,
    about: b.description || kb.about || "",
    services: servicesFromSaved(kb.services),
    // a select answer is saved as its words and read back to its choice (stepSaves.js detailsFromSaved)
    details: detailsFromSaved(saved.details, cfg),
    // answers to questions the industry no longer asks, sent back as saved (stepSaves.js operationsBody)
    extraDetails: extraDetailsFromSaved(saved.details, cfg),
    booking: {
      defaultMinutes: saved.booking?.default_minutes ?? cfg.defaultLength,
      bufferMinutes: saved.booking?.buffer_minutes ?? 0,
      minNoticeHours: saved.booking?.min_notice_hours ?? 2,
      maxDaysAhead: saved.booking?.max_days_ahead ?? 60,
      arrivalWindowMinutes: saved.booking?.arrival_window_minutes ?? cfg.arrivalWindow ?? 0,
    },
  };
  if (!saved.details?.length && kb.service_area && cfg.details.some((d) => d.key === "service_area")) setup.operations.details.service_area = kb.service_area;
  setup.team = (data.team || []).map((m) => ({ id: m.id, name: m.name || "", title: m.title || "", phone: m.phone || "", email: m.email || "" }));
  // more active members than the setup read loads (KNOWN_LIMIT): the screen shows part of the team, so it saves nothing
  setup.teamMore = data.teamMore === true;
  setup.documents = data.documents || [];
  setup.documentsAvailable = data.documentsAvailable !== false;
  if (!hasConfig) setup.receptionist.capabilities = cfg.capabilities;
  setup.spamAvailable = data.spamAvailable !== false;
  setup.spam = data.spam
    ? Object.fromEntries(Object.keys(SPAM_DEFAULTS).map((k) => [k, data.spam[k] ?? SPAM_DEFAULTS[k]]))
    : { ...SPAM_DEFAULTS, booking_daily_limit: cfg.spamBookingLimit ?? SPAM_DEFAULTS.booking_daily_limit };

  setup.onboardingStatus = b.onboarding_status;
  // which steps the server recorded as saved, each by itself (owner-provision-business saved_steps.ts)
  setup.savedSteps = setupData.saved_steps && typeof setupData.saved_steps === "object" ? setupData.saved_steps : {};
  // the ladder before the first marker (an older draft keeps what it says was saved)
  setup.savedStepsFrom = typeof setupData.saved_steps_from === "string" ? setupData.saved_steps_from : null;
  // steps whose live receptionist update isn't confirmed yet (zella_setup_live_sync clears them once it reaches it)
  setup.liveSyncPending = setupData.live_sync_pending && typeof setupData.live_sync_pending === "object" ? setupData.live_sync_pending : {};
  return setup;
}

// A new team member's client key (#182 4794949531): the team save sends it, so a retry of that save is the same member
// on the server (setup_data.team_keys), never one matched by name and email.
export const newMemberKey = () => (typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID()
  : "xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx".replace(/x/g, () => Math.floor(Math.random() * 16).toString(16)));

export function termFor(terminology, key) {
  return (
    terminology.overrides?.[key] ||
    terminology.industry?.[key] ||
    TERM_FALLBACKS[key] ||
    key
  );
}

// ---------------------------------------------------------------------------
// Small building blocks
// ---------------------------------------------------------------------------

// One row per thing to set up, from the given (saved) setup. Used by the Review step and the step checkmarks.
export function reviewRows(setup, industries, config, docsReady, voice) {
  const r = setup.receptionist;
  const o = setup.operations;
  const enabledModules = setup.modules.filter((m) => m.enabled);
  const enabledAutomations = Object.values(setup.automations).filter((a) => a.enabled).length + setup.industryRules.filter((x) => x.enabled).length;
  const industry = industries.find((i) => i.id === setup.business.industryId);
  const leads = Object.entries(setup.integrations.leadSources).filter(([, on]) => on).map(([k]) => ({ meta: "Meta", website: "Website", google: "Google" })[k]);
  const openDays = DAYS.filter(([day]) => !o.hours[day].closed && o.hours[day].open).length;
  const missing = missingDetails(config, o.details);
  // the documents uploaded so far; none is needed to finish (D-296): the owner verifies their photo ID after the invitation
  const docs = DOCUMENT_KINDS.map((k) => ({ ...k, doc: setup.documents.find((d) => d.kind === k.kind && d.status !== "replaced") })).filter((d) => d.doc);
  const verified = docs.every((d) => d.doc.status === "verified");  // true with none uploaded: nothing waits for review
  const documents = documentState(docs);
  // a rejected document is never shown as done, though none is needed to finish (CodeAnt on #828)
  const rejected = docs.some((d) => d.doc?.status === "rejected");

  const rows = [
    { key: "business", title: "Business", ok: Boolean(setup.business.name && industry), required: true,
      detail: [setup.business.name, industry?.name, setup.business.city, setup.business.timezone].filter(Boolean).join(", ") },
    { key: "owner", title: "Owner", ok: Boolean(setup.owner.name && setup.owner.email), required: true,
      detail: setup.owner.email ? `${setup.owner.name}, ${setup.owner.email}` : "Not added" },
    { key: "owner", title: "Verification documents", ok: !rejected, required: false,
      failed: rejected,
      detail: !setup.documentsAvailable ? "Document storage isn't switched on yet"
        : !docs.length ? "None uploaded. The owner verifies their photo ID after the invitation"
        : docs.map((d) => `${d.label}: ${({ pending_review: "waiting for review", verified: "verified", rejected: "rejected" })[d.doc.status] ?? d.doc.status}`).join(", ") },
    { key: "operations", title: "Hours and services", ok: openDays > 0 && missing.length === 0, required: true,
      detail: `${openDays} open day${openDays === 1 ? "" : "s"}, ${o.services.length} ${termFor(setup.terminology, o.services.length === 1 ? "service" : "services").toLowerCase()}${missing.length ? `, missing ${missing.join(", ")}` : ""}` },
    { key: "team", title: termFor(setup.terminology, "staff_plural"), ok: setup.team.length > 0,
      detail: setup.team.length ? setup.team.map((m) => m.name).join(", ") : config.team === "recommended" ? "None yet (recommended)" : "None (optional)" },
    { key: "receptionist", title: "AI receptionist", ok: r.faqs.length > 0 || o.services.length > 0,
      detail: `${r.name}, voice ${voice?.state === "error" ? (r.voiceId ? "saved, list unavailable" : "not checked, list unavailable") : voice?.state === "ok" ? voiceSummary(r.voiceId, voice.data) : "checking…"}, ${r.faqs.length} FAQs, ${r.capabilities.length} abilities` },
    { key: "integrations", title: "Phone and integrations", ok: true,
      detail: `${setup.integrations.phone.mode === "new_number" ? "New Zella Voice number" : `Call forwarding from ${setup.integrations.phone.existingNumber || "number not set"}`}, ${({ google: "Google Calendar", outlook: "Outlook Calendar" })[setup.integrations.calendar] ?? "no calendar yet"}, leads ${leads.length ? leads.join(", ") : "none"}` },
    { key: "integrations", title: "Fallback number", ok: fallbackSaved(setup.integrations), required: true,
      detail: fallbackSaved(setup.integrations) ? setup.integrations.fallbackNumber
        : "Not saved. Where calls go when the AI receptionist can't take them (Phone and integrations)" },
    // step 3's Texting registration, when the business texts its customers and it is on this server
    ...(setup.integrations.textsCustomers === true && textingRow(setup.textingInfo, setup.business) ? [textingRow(setup.textingInfo, setup.business)] : []),
    { key: "integrations", title: "Spam protection", ok: true,
      detail: !setup.spamAvailable ? "Not set up on Zella Voice yet" : setup.spam.enabled ? `On, suspicious callers ${setup.spam.call_screening === "screen" ? "screened" : "flagged"}` : "Off (platform rules still apply)" },
    { key: "automations", title: "Automations", ok: true, detail: `${enabledAutomations} turned on (paused until go live)` },
    { key: "crm", title: "CRM setup", ok: enabledModules.length > 0,
      detail: `${enabledModules.length} modules, ${termFor(setup.terminology, "customers")}, ${termFor(setup.terminology, "appointments")}` },
    // REQ-BIL-57: the owner is invited only after a billing admin has reviewed and saved the plan (checked again by the server)
    { key: "plan", title: "Plan and pricing", ok: setup.planStatus?.state === "ok" && setup.planStatus.saved, required: true,
      failed: setup.planStatus?.state === "error",
      detail: !setup.planStatus || setup.planStatus.state === "loading" ? "Checking the saved plan…"
        : setup.planStatus.state === "error" ? "The saved plan couldn't be checked. Select Try again below."
        : setup.planStatus.saved ? `Version ${setup.planStatus.version} saved` : "Not saved yet: a billing admin reviews and saves it" },
  ];
  return { rows, verified, documents };
}
