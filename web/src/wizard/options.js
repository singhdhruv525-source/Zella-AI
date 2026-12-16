// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { emptyAutomations } from "../industryAutomations";
import { CATALOG } from "../automationCatalog";
import { countryList } from "../formValidation";
import { RESUME_AT, WIZARD_STEPS } from "../wizardProgress";
import { wallClock } from "../lib/time.js";
// the AI receptionist's lists live in receptionistOptions.js (pure, so its summaries are tested without a browser)
export { CAPABILITIES, ESCALATION_TRIGGERS, LANGUAGES, PERSONALITIES, POLICIES, TRANSFER_TYPES } from "./receptionistOptions.js";

// The steps and where a saved draft reopens live in wizardProgress.js, so the Businesses list can name the same step.
export const STEPS = WIZARD_STEPS;

export const STEP = Object.fromEntries(STEPS.map((s, i) => [s.key, i]));

export const RESUME_STEP = Object.fromEntries(Object.entries(RESUME_AT).map(([status, key]) => [status, STEP[key]]));

export const COUNTRIES = countryList().map((c) => [c.iso, c.name]);

export const TERM_ROWS = [
  { singular: "customer", plural: "customers", label: "Customers", hint: "People the business serves" },
  { singular: "staff", plural: "staff_plural", label: "Staff", hint: "People who deliver the service" },
  { singular: "service", plural: "services", label: "Services", hint: "What the business offers" },
  { singular: "appointment", plural: "appointments", label: "Appointments", hint: "Booked time slots" },
  { singular: "job", plural: "jobs", label: "Jobs", hint: "Work performed" },
  { singular: "visit", plural: "visits", label: "Visits", hint: "Each time a customer comes in or is visited" },
];

export const TERM_FALLBACKS = {
  customer: "Customer", customers: "Customers", staff: "Staff member",
  staff_plural: "Staff", service: "Service", services: "Services",
  appointment: "Appointment", appointments: "Appointments", job: "Job",
  jobs: "Jobs", visit: "Visit", visits: "Visits",
};

export const MODULE_DEPENDENCIES = {
  "ai-receptionist": ["calls"],
  "ai-appointments": ["calendar"],
  "ai-follow-up": ["automations"],
  "ai-sales": ["calls"],
  "ai-support": ["calls"],
};







export const DAYS = [
  ["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"],
  ["thu", "Thursday"], ["fri", "Friday"], ["sat", "Saturday"], ["sun", "Sunday"],
];

export const emptyHours = () =>
  Object.fromEntries(DAYS.map(([day]) => [day, { closed: false, open: "", close: "", extra: [] }]));

export const DEFAULT_AUTOMATIONS = emptyAutomations();

// Spam protection starts on, with the platform's secure defaults; the business can tune it later in its CRM.
export const SPAM_DEFAULTS = {
  enabled: true, call_screening: "flag", ai_spam_handling: "end_politely", sms_monitoring: true, email_monitoring: true,
  booking_protection: true, booking_daily_limit: 3, auto_restrict: true, notify_high_risk: true,
  repeat_call_limit: 5, repeat_window_minutes: 60, sms_flood_limit: 10, email_flood_limit: 10,
};

export const SWITCHES = CATALOG;

export const DOC_STATUS = {
  pending_review: ["neutral", "Waiting for review"],
  verified: ["success", "Verified"],
  rejected: ["danger", "Rejected"],
};

// The daily report: sent once a day at the hour chosen here, in the business's own time zone. Nothing is preset; the
// server refuses to switch it on without an hour (sql/zella_report_schedules.sql).
export const REPORT_HOURS = Array.from({ length: 24 }, (_, h) => [h, wallClock(String(h))]);

export const REPORT_ROLES = [["owner", "Owners"], ["admin", "Admins"], ["manager", "Managers"]];

// Readiness from the server (zella_business_readiness): each rung only when everything below it passes.
export const RUNGS = [["saved", "Saved"], ["setup_complete", "Setup complete"], ["integrations_verified", "Connections verified"], ["ready", "Ready"], ["live", "Live"]];
