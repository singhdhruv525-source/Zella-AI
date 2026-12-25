import { callerGreeting } from "./greeting.ts";
import { integrationsPart, textsCustomers } from "./setup_parts.ts";
import { cleanTexting, loadTexting, withTaxIdChoice } from "./texting.ts";
import { latestOwnerInvitation, moveOwnerInvitation } from "./ownerInvitation.ts";
import { APP_URL_MISSING, EMAIL_SWITCH_UNKNOWN, FinishError, appUrlUsable, askEmailGate, finishSetupWith } from "./owner_invite.ts";
import { VOICE_REASONS, sameLine, toE164, voiceFitsLanguage, wizardVoice, voiceConfigOf } from "./setup_sync.ts";
import { withCors } from "../_shared/cors.ts";
import { errorTag } from "../_shared/error_tag.ts";
import { readJsonLimited } from "../_shared/body.ts";
import { clientIp } from "../_shared/client_ip.ts";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { fetchWithTimeout } from "../_shared/timeout_fetch.ts";
import { PERMISSIONS, RESTRICTED_ROLES, settingsHandlers } from "./settings.ts";
import { resolveUsers } from "./users.ts";
import { codeEnteredAt, FRESH_CODE_MAX_AGE_SECONDS, freshCodeGate, mfaGate, tokenAal } from "./mfa_gate.ts";
import { ONBOARDING_PERMISSIONS, cleanSpam, documentsReady, loadOnboarding, onboardingHandlers } from "./onboarding.ts";
import { PLATFORM_PERMISSIONS, platformHandlers, APPROVER_ACTIONS } from "./platform.ts";
import { PROVIDER_PERMISSIONS, providerHandlers } from "./providers.ts";
import { RETENTION_PERMISSIONS, retentionHandlers } from "./retention.ts";
import { approverMayAct, SAFETY_PERMISSIONS, safetyHandlers } from "./safety.ts";
import { AIPHONE_PERMISSIONS, aiphoneHandlers } from "./aiphone.ts";
import { CLOSURE_PERMISSIONS, closureHandlers } from "./closures.ts";
import { FINISH_CHECK_PERMISSIONS, finishCheck } from "./finish_check.ts";
import { AUTOMATION_PLAN_PERMISSIONS, automationPlanHandlers } from "./automation_plan.ts";
import { OPS_PERMISSIONS, opsHandlers, serverConfiguration } from "./ops.ts";
import { PROVIDER_HEALTH_PERMISSIONS, providerHealthHandlers } from "./provider_health.ts";
import { PROVIDER_MORE_PERMISSIONS, providerMoreHandlers } from "./provider_more.ts";
import { INDUSTRY_CONTROL_PERMISSIONS, industryControlHandlers, industryExtras } from "./industry_controls.ts";
import {
  DETAIL_PERMISSIONS, RESEND_COOLDOWN_MINUTES, adminPermissions, beforeOf, businessDetail, detailHandlers, lifecycleOf,
  resendAllowedAt, withBefore,
} from "./detail.ts";
import { MODULE_DEPENDENCIES, businessModuleProblems } from "./module_deps.ts";
import { reminderHours } from "./reminder_times.ts";
import { mask, maskText } from "./mask.ts";
import { START_ON_SAVE_SWITCH, startOnSave } from "./live.ts";
import { BOOKING_MODELS, CONFIG_PERMISSIONS, allRows, cleanAutomationDefaults, missingColumn, configHandlers, connectionCounts, connectionsFor, deliveriesFor, moduleUsage, switchOffCheck, switchOffMessage } from "./config.ts";
import { supportHours, ticketTiming } from "./access.ts";
import { ACCESS_PERMISSIONS, AUDIT_COLUMNS, AUDIT_EXPORT_ROLES, AUDIT_PAGE, SELF_ACTIONS, accessChangesReady, actorName, accessHandlers, applyAuditFilters, auditCursor, auditFilters, endSessionsAfterChange, inviteSaveFailed, nextAuditCursor, recordRefusal } from "./access.ts";
import { businessesList } from "./businesses.ts";
import { US_NUMBER_WORDS, usDestinationProblem } from "./us_number.ts";
import { LIFECYCLE_PERMISSIONS, draftAges, lifecycleHandlers, trackSetup } from "./lifecycle.ts";
import { approverStatus, withApprover } from "./approvers.ts";
import { liveSync, setupSave } from "./setup_saves.ts";
import { loadAiTexting, saveAiTexting } from "./ai_texting.ts";
import { accessRole, platformOwner } from "./owner_flag.ts";
import { TICKET_WORDS_PERMISSION, ticketAlertFor, ticketAuditFor } from "./ticket_words.ts";
import { assigneeName, ticketCategory } from "./tickets.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respond(data: unknown, status = 200) {
  return Response.json(data, {
    status,
    headers: corsHeaders,
  });
}

// ---------------------------------------------------------------------------
// Input helpers: everything from the browser is cleaned before it is stored.
// ---------------------------------------------------------------------------

type Json = Record<string, unknown>;

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PHONE_RE = /^[0-9+()\-.\s]{7,30}$/;

function text(value: unknown, max = 500): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

function bool(value: unknown, fallback = false): boolean {
  return typeof value === "boolean" ? value : fallback;
}

function obj(value: unknown): Json {
  return value && typeof value === "object" && !Array.isArray(value)
    ? (value as Json)
    : {};
}

function list(value: unknown, max: number): unknown[] {
  return Array.isArray(value) ? value.slice(0, max) : [];
}

function oneOf<T extends string>(value: unknown, allowed: readonly T[], fallback: T): T {
  return allowed.includes(value as T) ? (value as T) : fallback;
}

function numberIn(value: unknown, allowed: readonly number[], fallback: number): number {
  return allowed.includes(Number(value)) ? Number(value) : fallback;
}

function validTimezone(timezone: string): boolean {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: timezone });
    return true;
  } catch {
    return false;
  }
}

class InputError extends Error {
  status: number;
  constructor(message: string, status = 400) {
    super(message);
    this.status = status;
  }
}

function requireId(value: unknown, label = "business"): string {
  const id = text(value, 64);
  if (!UUID_RE.test(id)) throw new InputError(`A valid ${label} is required`);
  return id;
}

// Transfer and fallback numbers: US only at launch (D3). The database refuses the rest too (sql/zella_transfer_numbers_us.sql).
function usOnly(value: string, label: string): string {
  const problem = value ? usDestinationProblem(value) : null;
  if (problem) throw new InputError(`${label} ${US_NUMBER_WORDS[problem]}`);
  return value;
}

function optionalPhone(value: unknown, label: string): string {
  const phone = text(value, 30);
  if (phone && !PHONE_RE.test(phone)) {
    throw new InputError(`Enter a valid ${label}`);
  }
  return phone;
}

// ---------------------------------------------------------------------------
// Setup definitions
// ---------------------------------------------------------------------------

const TERMINOLOGY_KEYS = [
  "customer", "customers", "staff", "staff_plural", "service", "services",
  "appointment", "appointments", "job", "jobs", "visit", "visits",
] as const;

const PERSONALITIES = ["professional", "friendly", "warm", "casual", "premium"] as const;
const LANGUAGES = ["en-US", "es-US", "en-US+es-US"] as const;

const CAPABILITIES = [
  "answer_questions", "answer_calls", "handle_sms", "send_emails",
  "book_appointments", "reschedule_appointments", "cancel_appointments",
  "collect_customer_info", "follow_up_leads", "take_messages",
] as const;

const ESCALATION_TRIGGERS = [
  "customer_requests_human", "unknown_answer", "upset_customer",
  "emergency", "sensitive_issue", "complex_request", "billing_question",
] as const;

const TRANSFER_TYPES = ["owner", "manager", "team_member", "phone_number"] as const;
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"] as const;
const TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;


// Automations managed by the setup wizard. n8n runs them once they are active.
// exported for call_attempts_test.ts
export const AUTOMATIONS = {
  appointment_reminder: {
    name: "Appointment reminders",
    description: "Reminds customers before their appointment.",
    actions: [{ type: "send_reminder" }],
    settings: (s: Json) => ({
      hours_before: reminderHours(s.hours_before, (m) => new InputError(m)),   // at most 3 (reminder_times.ts)
      // by text: AI reminder calls aren't built (a call was never sent; sql/zella_message_settings_fix.sql)
      channel: "sms" as const,
    }),
  },
  appointment_confirmation: {
    name: "Appointment confirmation",
    description: "Asks customers to confirm or check in for their appointment.",
    actions: [{ type: "request_confirmation" }],
    settings: (s: Json) => ({
      hours_before: numberIn(s.hours_before, [24, 48, 72], 24),
      channel: "sms" as const,   // by text (see appointment_reminder)
    }),
  },
  no_show_follow_up: {
    name: "No show follow up",
    description: "Contacts customers who missed their appointment to rebook.",
    actions: [{ type: "no_show_outreach" }],
    settings: (s: Json) => ({
      minutes_after: numberIn(s.minutes_after, [10, 15, 30, 60], 15),
      channel: oneOf(s.channel, ["sms", "call"] as const, "call"),
    }),
  },
  missed_call_follow_up: {
    name: "Missed call recovery",
    description: "Calls back customers whose call was missed.",
    actions: [{ type: "ai_callback" }],
    settings: (s: Json) => ({
      minutes_after: numberIn(s.minutes_after, [0, 5, 15, 30], 5),
      max_attempts: numberIn(s.max_attempts, [1, 2], 2),   // COM-4, D-103: at most 2 call attempts
      fallback_sms: bool(s.fallback_sms, true),
    }),
  },
  new_lead_callback: {
    name: "New lead callback",
    description: "Calls new leads from Meta, the website and other lead sources.",
    actions: [{ type: "ai_callback" }],
    settings: (s: Json) => ({
      minutes_after: numberIn(s.minutes_after, [0, 5, 15, 60], 5),
      max_attempts: numberIn(s.max_attempts, [1, 2], 2),   // COM-4, D-103: at most 2 call attempts
      contact_within_minutes: numberIn(s.contact_within_minutes, [5, 15, 30, 60], 15),
      escalate_after_minutes: numberIn(s.escalate_after_minutes, [30, 60, 120, 240], 60),
      retry_after_hours: numberIn(s.retry_after_hours, [1, 4, 24], 24),
      fallback_sms: bool(s.fallback_sms, true),
    }),
  },
  post_appointment_follow_up: {
    name: "Follow up after the appointment",
    description: "Thanks customers and asks for feedback after their appointment.",
    actions: [{ type: "post_visit_message" }],
    settings: (s: Json) => ({
      hours_after: numberIn(s.hours_after, [2, 24, 72], 24),
      channel: oneOf(s.channel, ["sms", "email"] as const, "sms"),
    }),
  },
  quote_follow_up: {
    name: "Quote follow up",
    description: "Follows up on open quotes until they are accepted, declined or expire.",
    actions: [{ type: "quote_outreach" }],
    settings: (s: Json) => ({
      hours_after: numberIn(s.hours_after, [24, 48, 72], 48),
      max_attempts: numberIn(s.max_attempts, [1, 2, 3], 2),
      channel: oneOf(s.channel, ["sms", "email"] as const, "sms"),
    }),
  },
  lead_reactivation: {
    name: "Lead reactivation",
    description: "Reaches out to leads that have gone quiet.",
    actions: [{ type: "reactivation_outreach" }],
    settings: (s: Json) => ({
      days_inactive: numberIn(s.days_inactive, [14, 30, 60, 90], 30),
      channel: oneOf(s.channel, ["sms", "email"] as const, "sms"),
    }),
  },
  waitlist_offer: {
    name: "Waitlist offers",
    description: "Offers a newly free time to people on the waitlist.",
    actions: [{ type: "waitlist_offer" }],
    settings: (s: Json) => ({
      offers: numberIn(s.offers, [1, 2, 3, 5], 3),
      offer_minutes: numberIn(s.offer_minutes, [15, 30, 60], 30),
      // offered by text: the only channel built for waitlist offers (the wizard says so; it used to offer email, which
      // this saved as text without saying)
      channel: "sms" as const,
    }),
  },
  staff_unavailable: {
    name: "Staff unavailable",
    description: "Helps customers rebook when their staff member becomes unavailable.",
    actions: [{ type: "staff_unavailable_outreach" }],
    settings: (s: Json) => ({
      // text or AI call, as zella_handle_staff_unavailable queues it. Anything else (the wizard used to offer "email",
      // which was saved as text without saying) is refused rather than changed.
      channel: s.channel === undefined ? "sms" as const : staffChannel(s.channel),
    }),
  },
} as const;

function staffChannel(value: unknown): "sms" | "call" {
  if (value !== "sms" && value !== "call") throw new InputError("Team member unavailable: choose text or AI call.");
  return value;
}

type AutomationType = keyof typeof AUTOMATIONS;
const AUTOMATION_TYPES = Object.keys(AUTOMATIONS) as AutomationType[];

// Business owners land on the owner app's welcome page to set their password.
// (Platform admins are still sent to the admin sign-in.)
function ownerWelcomeUrl(appUrl: string) {
  return `${appUrl.replace(/\/+$/, "")}/welcome`;
}

// Sends the owner's email for an invitation: a new person gets Supabase's invitation (they choose a password); a person
// who already has a Zella Voice account gets a sign in link to the same address instead, because Supabase refuses to
// invite an existing account. Either way the caller links the account to the invitation and adds the owner as an
// invited member, so signing in through the link accepts it (zella_accept_my_invitations needs a session proved by
// an email link). Callers check the app address first; no address or provider text is logged (PRV-7).
async function sendOwnerEmail(admin: SupabaseClient, email: string, name: string | null, businessId: string, appUrl: string):
  Promise<{ userId: string; existingAccount?: boolean } | { error: string }> {
  const { data, error } = await admin.auth.admin.inviteUserByEmail(email, {
    data: { full_name: name, business_id: businessId },
    redirectTo: ownerWelcomeUrl(appUrl),
  });
  if (!error && data?.user) return { userId: data.user.id };
  if (!/already|registered|exists/i.test(error?.message ?? "")) {
    console.error("Owner invitation failed", error?.name ?? "unknown", error?.status ?? "");
    return { error: "The invitation email wasn't sent. Check the owner's email address and try again. If it still fails, check Platform operations." };
  }
  const existing = await findUserByEmail(admin, email.toLowerCase());
  if (!existing) return { error: "This email has a Zella Voice account, but the account couldn't be looked up. Try again." };
  const publicClient = createClient(Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? "", { auth: { persistSession: false }, global: { fetch: fetchWithTimeout() } });
  const { error: linkError } = await publicClient.auth.signInWithOtp({ email, options: { shouldCreateUser: false, emailRedirectTo: ownerWelcomeUrl(appUrl) } });
  if (linkError) {
    console.error("Owner sign in link failed", linkError.name ?? "unknown", linkError.status ?? "");
    return { error: "This email has a Zella Voice account, and the sign in link to it couldn't be sent. Try again." };
  }
  return { userId: existing.id, existingAccount: true };
}

// ---------------------------------------------------------------------------
// Setup actions
// ---------------------------------------------------------------------------

async function getBusiness(admin: SupabaseClient, businessId: string) {
  const { data, error } = await admin
    .from("businesses")
    .select("*")
    .eq("id", businessId)
    .maybeSingle();

  if (error) throw error;
  if (!data) throw new InputError("Business not found", 404);
  return data;
}

// The business's receptionist and its settings, or nulls when it has none (a business made outside the setup flow):
// reading the business must still work then, so the admin can open it.
async function findReceptionist(admin: SupabaseClient, businessId: string) {
  const { data: agent, error } = await admin
    .from("ai_agents")
    .select("id, name, status")
    .eq("business_id", businessId)
    .eq("agent_type", "receptionist")
    .order("is_default", { ascending: false })
    .order("created_at", { ascending: true })
    .limit(1)
    .maybeSingle();

  if (error) throw error;
  if (!agent) return { agent: null, config: null };

  const { data: config, error: configError } = await admin
    .from("ai_agent_configs")
    .select("*")
    .eq("agent_id", agent.id)
    .maybeSingle();

  if (configError) throw configError;
  return { agent, config };
}

// D-228: the fallback number calls are routed to, or null: missing, not E.164, the business line that forwards to
// Zella Voice, or a Zella Voice number of any business (D-273). The database's own rule (zella_fallback_number) decides; only before
// sql/zella_fallback_number_required.sql is applied are the receptionist's saved rules checked here alone.
export const FALLBACK_REQUIRED = "This business needs a valid fallback number: the owner can't be invited and the business can't go live without one, and a live business's number can be replaced but not removed. Nothing was saved.";
export const FALLBACK_AT_SEND_RESEND = "The fallback number stopped being valid while the invitation was being sent (for example it is now a Zella Voice number), so nothing was emailed. Save a valid fallback number, then send it again.";
export const FALLBACK_CHECK_FAILED_RESEND = "Zella Voice couldn't check the fallback number just before emailing the owner, so nothing was emailed. Try again in a moment.";
async function savedFallbackNumber(admin: SupabaseClient, business: { id: string; setup_data?: unknown }) {
  const { data, error } = await admin.rpc("zella_fallback_number", { p_business: business.id });
  if (!error) return typeof data === "string" && data ? data : null;
  const notInstalled = (error as { code?: string }).code === "PGRST202" || /Could not find the function|does not exist/.test(String(error.message ?? ""));
  if (!notInstalled) throw error;
  const { config } = await findReceptionist(admin, business.id);
  const n = toE164(obj(config?.escalation_rules).fallback_number);
  const forwardFrom = obj(obj(obj(business.setup_data).integrations).phone).forward_from;
  return n && !sameLine(n, forwardFrom) ? n : null;
}

// The same for anything that changes the receptionist: no receptionist is a clear refusal.
async function getReceptionist(admin: SupabaseClient, businessId: string) {
  const { agent, config } = await findReceptionist(admin, businessId);
  if (!agent) throw new InputError("This business has no AI receptionist", 409);
  return { agent, config };
}

async function advance(admin: SupabaseClient, businessId: string, status: string) {
  const { error } = await admin.rpc("zella_advance_onboarding", {
    p_business_id: businessId,
    p_status: status,
  });
  if (error) throw error;
}

// Every rule a business can have: made for its industry (on by default) plus a few general ones.
async function industryRuleList(admin: SupabaseClient, businessId: string) {
  const { data: key, error: keyError } = await admin.rpc("zella_industry_key_for", { p_business_id: businessId });
  if (keyError) throw keyError;
  // An industry with no rules of its own ("Other") gets every rule to choose from.
  const isOther = String(key ?? "other") === "other";
  const presetQuery = admin.from("industry_automation_presets")
    .select("name, description, checklist_no, trigger_type, industry_key");
  const [presets, mine] = await Promise.all([
    isOther ? presetQuery : presetQuery.in("industry_key", [String(key), "general"]),
    admin.from("automations").select("name, status, trigger_config").eq("business_id", businessId),
  ]);
  if (presets.error) throw presets.error;
  if (mine.error) throw mine.error;
  const have = new Map((mine.data ?? []).map((row) => [row.name, row]));
  const seen = new Set<string>();
  return (presets.data ?? [])
    .filter((p) => (seen.has(p.name) ? false : (seen.add(p.name), true)))
    .map((p) => {
      const row = have.get(p.name);
      return {
        name: p.name,
        description: p.description ?? "",
        checklistNo: p.checklist_no,
        triggerType: p.trigger_type,
        preferred: !isOther && p.industry_key !== "general",
        enabled: row ? row.status !== "disabled" : false,
        notifyVia: oneOf(obj(row?.trigger_config).notify_via, ["sms", "email", "both"] as const, "both"),
      };
    })
    .sort((a, b) =>
      Number(!a.preferred) - Number(!b.preferred) ||
      (a.checklistNo ?? 9999) - (b.checklistNo ?? 9999) ||
      a.name.localeCompare(b.name)
    );
}

async function loadSetup(admin: SupabaseClient, businessId: string) {
  const business = await getBusiness(admin, businessId);

  const [configResult, modulesResult, enabledResult, invitationResult, automationsResult] =
    await Promise.all([
      admin
        .from("industry_configurations")
        .select("terminology")
        .eq("industry_id", business.industry_id)
        .maybeSingle(),
      admin
        .from("industry_modules")
        .select("id, name, slug, description")
        .eq("industry_id", business.industry_id)
        .eq("is_active", true)
        .order("name"),
      admin
        .from("business_modules")
        .select("module_id, enabled")
        .eq("business_id", businessId),
      admin
        .from("business_invitations")
        .select("id, email, owner_name, status, invited_at, accepted_at, last_error")
        .eq("business_id", businessId)
        .eq("role", "owner")
        .neq("status", "revoked")
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle(),
      admin
        .from("automations")
        .select("id, trigger_type, name, description, status, trigger_config")
        .eq("business_id", businessId)
        .order("name"),
    ]);

  const queryError = configResult.error ?? modulesResult.error ??
    enabledResult.error ?? invitationResult.error ?? automationsResult.error;
  if (queryError) throw queryError;

  // the daily report's schedule, chosen during setup (sql/zella_report_schedules.sql; absent before that file)
  const reportResult = await admin.from("business_report_schedules")
    .select("enabled, local_hour, recipient_roles, period").eq("business_id", businessId).eq("kind", "daily_summary").maybeSingle();
  const dailyReport = reportResult.error ? null : reportResult.data ?? null;

  const { agent, config } = await findReceptionist(admin, businessId);
  const enabled = new Set(
    (enabledResult.data ?? []).filter((row) => row.enabled).map((row) => row.module_id),
  );

  return {
    business,
    invitation: invitationResult.data ?? null,
    terminology: {
      industry: obj(configResult.data?.terminology),
      overrides: obj(business.terminology_overrides),
    },
    modules: (modulesResult.data ?? []).map((module) => ({
      ...module,
      enabled: enabled.has(module.id),
      requires: MODULE_DEPENDENCIES[module.slug] ?? [],   // slugs it needs (module_deps.ts); not offered when absent here
    })),
    receptionist: {
      agentId: agent?.id ?? null,
      name: agent?.name ?? "",
      status: agent?.status ?? "missing",
      personality: config?.personality ?? "",
      tone: config?.tone ?? "",
      capabilities: config?.capabilities ?? [],
      knowledgeBase: obj(config?.knowledge_base),
      escalationRules: obj(config?.escalation_rules),
      appointmentRules: obj(config?.appointment_rules),
      voiceConfig: obj(config?.voice_config),
    },
    automations: automationsResult.data ?? [],
    // the greeting callers hear now, built by the call path itself (greeting.ts); null when it can't be read
    callerGreeting: await callerGreeting(admin, businessId, typeof config?.voice_config?.greeting === "string" ? config.voice_config.greeting : ""),
    texting: await loadTexting(admin, businessId),
    dailyReport,
    industryRules: await industryRuleList(admin, businessId),
    ...(await loadOnboarding(admin, businessId, obj(business.setup_data))),
  };
}

function cleanBusinessFields(fields: Json) {
  const values = {
    name: text(fields.name, 200),
    legal_name: text(fields.legalName, 200),
    industry_id: text(fields.industryId, 64),
    email: text(fields.email, 254).toLowerCase(),
    phone: optionalPhone(fields.phone, "business phone number"),
    website: text(fields.website, 300),
    address_line_1: text(fields.addressLine1, 200),
    address_line_2: text(fields.addressLine2, 200),
    city: text(fields.city, 120),
    state: text(fields.state, 120),
    postal_code: text(fields.postalCode, 20),
    country: text(fields.country, 2).toUpperCase() || "US",
    timezone: text(fields.timezone, 64) || "America/New_York",
  };

  if (!values.name) throw new InputError("Business name is required");
  if (!UUID_RE.test(values.industry_id)) throw new InputError("Select an industry");
  if (values.email && !EMAIL_RE.test(values.email)) {
    throw new InputError("Enter a valid business email");
  }
  if (!validTimezone(values.timezone)) throw new InputError("Select a valid timezone");

  return values;
}

// A setup save: the step's database function, as the admin, in one transaction (setup_saves.ts, sql/zella_setup_saves.sql)
type Save = (action: string, args: Json) => Promise<Json>;

async function saveBusiness(fields: Json, save: Save) {
  const values = cleanBusinessFields(obj(fields.business));
  const existingId = text(fields.businessId, 64);
  // BIZ-14: one creation key per wizard session, so a retry after a timeout gets the same business back
  const creationKey = existingId ? "" : text(fields.creationKey, 64);
  if (creationKey && !UUID_RE.test(creationKey)) throw new InputError("The creation key is not valid");
  return await save("setup_save_business", { p_business_id: existingId ? requireId(existingId) : null, p_values: values, p_creation_key: creationKey || null });
}

async function saveOwner(admin: SupabaseClient, fields: Json, save: Save) {
  const businessId = requireId(fields.businessId);
  const owner = obj(fields.owner);
  const ownerName = text(owner.name, 200);
  const ownerEmail = text(owner.email, 254).toLowerCase();
  const ownerPhone = optionalPhone(owner.phone, "owner phone number");

  if (!ownerName || !ownerEmail) {
    throw new InputError("Owner name and email are required");
  }
  if (!EMAIL_RE.test(ownerEmail)) {
    throw new InputError("Enter a valid owner email address");
  }

  const result = await save("setup_save_owner", { p_business_id: businessId, p_input: { name: ownerName, email: ownerEmail, phone: ownerPhone } });
  // after the save committed: its transfer number may be the one calls use (D4); a sync problem is the saved step's warning
  return { ...result, ...(await liveSync(admin, businessId)) };
}

async function saveTerminology(fields: Json, save: Save) {
  const businessId = requireId(fields.businessId);
  const input = obj(fields.overrides);
  const overrides: Record<string, string> = {};

  for (const key of TERMINOLOGY_KEYS) {
    const value = text(input[key], 60);
    if (value) overrides[key] = value;
  }

  return await save("setup_save_terminology", { p_business_id: businessId, p_input: { overrides, requested: input } });
}

async function saveModules(admin: SupabaseClient, fields: Json) {
  const businessId = requireId(fields.businessId);
  const requested = list(fields.enabledModuleIds, 100)
    .map((id) => text(id, 64))
    .filter((id) => UUID_RE.test(id));

  const business = await getBusiness(admin, businessId);

  const { data: modules, error: modulesError } = await admin
    .from("industry_modules")
    .select("id, slug, name")
    .eq("industry_id", business.industry_id)
    .eq("is_active", true);
  if (modulesError) throw modulesError;

  // Enforce dependencies on the server, not only in the UI (module_deps.ts, CFG-02): a dependency the industry
  // doesn't offer refuses too, instead of being skipped.
  const enabled = new Set(requested);
  const problems = businessModuleProblems(modules ?? [], enabled);
  if (problems.length) throw new InputError(`${problems.join("; ")}.`);

  // the state before, read before anything changes: a failed read stops the save instead of recording an empty list
  const { data: priorRows, error: priorError } = await admin.from("business_modules").select("module_id").eq("business_id", businessId).eq("enabled", true);
  if (priorError) throw priorError;
  const priorIds = (priorRows ?? []).map((r: { module_id: string }) => r.module_id).sort();
  const { data: count, error } = await admin.rpc("zella_set_business_modules", {
    p_business_id: businessId,
    p_enabled: [...enabled],
  });

  if (error) {
    if (error.message.includes("MODULE_NOT_AVAILABLE")) {
      throw new InputError("One of the selected modules isn't available for this industry");
    }
    throw error;
  }

  // Changing modules from a business's details page (advance: false) must not move its setup progress.
  if (fields.advance !== false) await advance(admin, businessId, "industry_setup");
  return withBefore({ businessId, enabledModules: count }, { enabled_module_ids: priorIds });
}

async function saveReceptionist(admin: SupabaseClient, fields: Json, save: Save) {
  const businessId = requireId(fields.businessId);
  const input = obj(fields.receptionist);
  const { config } = await getReceptionist(admin, businessId);

  const services = list(input.services, 100)
    .map((item) => {
      const s = obj(item);
      return {
        name: text(s.name, 120),
        description: text(s.description, 600),
        price: text(s.price, 60),
        duration: text(s.duration, 60),
      };
    })
    .filter((s) => s.name);

  const faqs = list(input.faqs, 200)
    .map((item) => {
      const f = obj(item);
      return { question: text(f.question, 300), answer: text(f.answer, 2000) };
    })
    .filter((f) => f.question && f.answer);

  const policiesInput = obj(input.policies);
  const policies = Object.fromEntries(
    ["cancellation", "refund", "payment", "emergency", "appointment", "other"]
      .map((key) => [key, text(policiesInput[key], 2000)])
      .filter(([, value]) => value),
  );

  const hoursInput = obj(input.hours);
  const hours = Object.fromEntries(
    DAYS.map((day) => {
      const h = obj(hoursInput[day]);
      const open = text(h.open, 5);
      const close = text(h.close, 5);
      const closed = bool(h.closed, false);
      if (closed) return [day, { closed: true }];
      // Missing hours are stored as "not set", never guessed as open or closed.
      if (!TIME_RE.test(open) || !TIME_RE.test(close)) {
        return [day, { not_set: true }];
      }
      return [day, { closed: false, open, close }];
    }),
  );

  const escalationInput = obj(input.escalation);
  const transferInput = obj(escalationInput.transferTo);
  const transferPhone = optionalPhone(transferInput.phone, "transfer phone number");

  const capabilities = list(input.capabilities, 20)
    .filter((c): c is string => CAPABILITIES.includes(c as typeof CAPABILITIES[number]));

  const triggers = list(escalationInput.triggers, 20)
    .filter((t): t is string =>
      ESCALATION_TRIGGERS.includes(t as typeof ESCALATION_TRIGGERS[number])
    );

  const restrictions = list(input.restrictions, 50)
    .map((r) => text(r, 300))
    .filter(Boolean);

  const personality = oneOf(input.personality, PERSONALITIES, "professional");

  // the voice chosen in the wizard becomes the business's voice (sql/zella_cartesia_voices.sql), checked against the
  // approved list by the database; only when it changed, so an owner's later choice in Settings stays
  const voice = wizardVoice(obj(config?.voice_config).voice_id, input);
  if ("error" in voice) throw new InputError(voice.error);
  // the languages first (sql/zella_admin_languages.sql): the business's plan decides, and a voice is accepted only in
  // the languages the receptionist speaks, so a Spanish voice can be chosen in the same save as Spanish. Other refusals
  // (greeting) stay warnings of the live sync after the save, as before.
  const wizardLanguage = oneOf(input.language, LANGUAGES, "en-US");
  if (voice.changed && voice.voiceId) {
    // a voice in a language this save doesn't choose is refused before anything is saved (the database checks again)
    const { data: choices, error } = await admin.rpc("zella_voice_choices");
    const choice = !error && Array.isArray(choices) ? (choices as Json[]).find((c) => c.id === voice.voiceId) : null;
    if (choice && !voiceFitsLanguage(choice, wizardLanguage)) throw new InputError(VOICE_REASONS.VOICE_LANGUAGE);
  }
  const saveInput = {
    // passed whole (capped far above the rule) so the database refuses a name over 80 instead of it being cut short
    // (RECEPTIONIST_NAME_INVALID; CodeAnt on #837)
    agent_name: text(input.name, 500) || "AI Receptionist",
    personality,
    tone: text(input.instructions, 2000),
    capabilities,
    // Hours, services and business facts are saved on the Hours & services step; they are only replaced
    // here when this request carries them (older drafts), so saving the receptionist never wipes them.
    knowledge: {
      ...("about" in input ? { about: text(input.about, 3000) } : {}),
      ...("serviceArea" in input ? { service_area: text(input.serviceArea, 500) } : {}),
      ...("hours" in input ? { hours } : {}),
      ...("services" in input ? { services } : {}),
      faqs,
      policies,
      restrictions,
    },
    // other keys (transfer_number, fallback, transfer_enabled, emergency keywords) belong to admin call routing: kept
    escalation: {
      triggers,
      transfer_to: {
        type: oneOf(transferInput.type, TRANSFER_TYPES, "owner"),
        name: text(transferInput.name, 120),
        phone: transferPhone,
      },
    },
    appointment: {
      can_book: capabilities.includes("book_appointments"),
      can_reschedule: capabilities.includes("reschedule_appointments"),
      can_cancel: capabilities.includes("cancel_appointments"),
      notes: text(input.bookingNotes, 2000),
    },
    // the voice only when it changed: the database merges voice_config, so an unchanged save keeps the stored voice
    voice_config: voiceConfigOf(text(input.greeting, 500), wizardLanguage, voice),
    // the languages first (the plan decides), then the voice; a refusal of either rolls the whole save back
    language: typeof input.language === "string" ? wizardLanguage : null,
    greeting: text(input.greeting, 500) || null,
    voice: { changed: voice.changed, voice_id: voice.voiceId || null },
    audit: { personality: text(input.personality, 40) },
  };
  const result = await save("setup_save_receptionist", { p_business_id: businessId, p_input: saveInput });
  // COM-04 option B: edits apply to the next call; the audit row shows which configuration calls got before and after
  return { ...result, ...(await liveSync(admin, businessId)) };
}

// D-273 (owner, 9 Dec 2026, "Same number cant use"): a fallback number is never a Zella Voice number of any business,
// whatever that business's state (suspended or frozen for deletion too) or the number's (paused too). The database
// refuses it on the receptionist (FALLBACK_LOOPS, sql/zella_fallback_number_required.sql); the Phone step saves the
// number to the setup first and reaches the receptionist only after, so it asks the numbers table here and says why.
export const FALLBACK_IS_ZELLA_VOICE = "That number is a Zella Voice number, so it can't be the fallback number: calls sent there would come straight back. Use a phone a person answers, like the owner's mobile or the front desk. Nothing was saved.";
export async function refuseZellaVoiceFallback(admin: SupabaseClient, e164: string) {
  if (!e164) return;
  const { data, error } = await admin.from("business_phone_numbers").select("id").eq("e164", e164).limit(1);
  if (error) throw error;
  if (data?.length) throw new InputError(FALLBACK_IS_ZELLA_VOICE, 409);
}

async function saveIntegrations(admin: SupabaseClient, fields: Json, save: Save) {
  const businessId = requireId(fields.businessId);
  const input = obj(fields.integrations);
  const phone = obj(input.phone);
  const leads = obj(input.leadSources);
  // Older drafts saved "existing_number"; that is now call forwarding.
  const savedMode = phone.mode === "existing_number" ? "call_forwarding" : phone.mode;
  const mode = oneOf(savedMode, ["new_number", "call_forwarding"] as const, "new_number");

  // Both options use a Zella Voice (Telnyx) number: either customers call it
  // directly, or the business forwards its own number to it.
  const areaCode = text(phone.areaCode, 5);
  if (areaCode && !/^\d{3}$/.test(areaCode)) {
    throw new InputError("Area code must be 3 digits");
  }

  const forwardFrom = optionalPhone(phone.existingNumber, "business phone number");
  if (mode === "call_forwarding" && !forwardFrom) {
    throw new InputError("Enter the business number that will be forwarded to Zella Voice");
  }

  // These are the client's setup choices. Real connections are stored in
  // the integrations table only after they are verified.
  const choices = {
    phone: {
      mode,
      area_code: areaCode,
      forward_from: mode === "call_forwarding" ? forwardFrom : "",
      forward_when: mode === "call_forwarding"
        ? oneOf(phone.forwardWhen, ["always", "no_answer", "busy_or_no_answer", "after_hours"] as const, "always")
        : "",
    },
    transfer_number: usOnly(optionalPhone(input.transferNumber, "transfer phone number"), "The transfer number"),
    // REQ-BIL-34: required to finish setup (owner_invite.ts); saved as typed only when it is a real number
    fallback_number: (() => {
      const v = text(input.fallbackNumber, 30);
      if (v && !toE164(v)) throw new InputError("Enter a valid fallback number");
      usOnly(v, "The fallback number");
      if (v && sameLine(v, forwardFrom)) throw new InputError("The fallback number must be a different line from the business number that forwards to Zella Voice, or calls would loop");
      return v ? toE164(v)! : "";
    })(),
    ...textsCustomers(input, (m) => new InputError(m)),
    calendar: oneOf(input.calendar, ["google", "outlook", "none"] as const, "none"),
    email: oneOf(input.email, ["gmail", "outlook", "none"] as const, "none"),
    lead_sources: {
      meta: bool(leads.meta),
      website: bool(leads.website),
      google: bool(leads.google),
    },
  };

  await refuseZellaVoiceFallback(admin, choices.fallback_number);
  // which part of the step this is (D-302): the Phone number part sends no spam settings; Connections sends them
  const part = integrationsPart(fields, (m) => new InputError(m));
  const result = await save("setup_save_integrations", { p_business_id: businessId, p_input: {
    choices,
    ...(part ? { part } : {}),
    // its spam settings in the same transaction (Connections, or a save with no part: owner decision, 4 Dec 2026)
    ...(part !== "phone" && fields.spam && typeof fields.spam === "object" && !Array.isArray(fields.spam) ? { spam: cleanSpam(obj(fields.spam), bool) } : {}),
    audit: { phone_mode: text(phone.mode, 40), calendar: text(input.calendar, 20), email: text(input.email, 20), lead_sources: leads },
  } });
  // after the save committed: its transfer and fallback numbers reach the receptionist; a problem is the step's warning
  return { ...result, ...(await liveSync(admin, businessId)) };
}

// A refusal from the plan rule names the automation by its stored name; a standard one is named by its kind instead, the
// wizard's row (its title there differs: "Lead reactivation" is "Win back quiet customers"), so the step marks the right
// row (CodeAnt on #846). An industry rule's name is its row's own.
export function namedByKind(error: unknown) {
  const named = (error as { automation?: unknown })?.automation;
  if (typeof named !== "string") return error;
  const kind = AUTOMATION_TYPES.find((type) => AUTOMATIONS[type].name === named);
  return kind ? Object.assign(error as object, { automation: kind }) : error;
}

// The standard automations as the setup save sends them, from the wizard's choices ({ type: { enabled, settings } }).
// Self sign-up's setting up sends the same rows for the industry's defaults (sql/zella_signup_provision.sql holds them,
// checked against this by signup_automation_defaults_test.ts, D-351).
export function automationStandard(input: Json) {
  return AUTOMATION_TYPES.map((type) => {
    const definition = AUTOMATIONS[type];
    const item = obj(input[type]);
    return {
      trigger_type: type,
      enabled: bool(item.enabled, false),
      name: definition.name,
      description: definition.description,
      // How the owner hears about what this automation did: text, email or both.
      trigger_config: {
        ...definition.settings(obj(item.settings)),
        notify_via: oneOf(obj(item.settings).notify_via, ["sms", "email", "both"] as const, "both"),
      },
      actions: definition.actions,
    };
  });
}

// The standard automations are built here from their definitions; the database function gives each its status
// (zella_setup_automation_status, BIZ-07) with the switch passed in, checks the rows and writes them with the
// industry's rules and the daily report, in one transaction.
async function saveAutomations(fields: Json, save: Save) {
  const businessId = requireId(fields.businessId);
  const input = obj(fields.automations);
  const standard = automationStandard(input);
  const rules = Array.isArray(fields.industryRules)
    ? fields.industryRules.map((raw) => {
      const item = obj(raw);
      return { name: text(item.name, 100), enabled: bool(item.enabled, false), notify_via: oneOf(item.notifyVia, ["sms", "email", "both"] as const, "both") };
    })
    : null;
  // a plan refusal names a standard automation by its kind, the wizard's row
  return await save("setup_save_automations", { p_business_id: businessId, p_input: {
    standard,
    rules,
    ...(input.daily_report === undefined ? {} : { daily_report: dailyReport(input.daily_report) }),
    // The early on/off step passes early: true, so it doesn't move setup progress forward.
    early: fields.early === true,
    // BIZ-07 (live.ts): with the switch on, an enabled automation of a live business starts at once
    start_on_save: startOnSave(Deno.env.get(START_ON_SAVE_SWITCH)),
    audit: { enabled: AUTOMATION_TYPES.filter((type) => bool(obj(input[type]).enabled)) },
  } }).catch((error) => { throw namedByKind(error); });
}

// The daily report: sent at the hour chosen here (business time), never at an assumed one. Saved only when the request
// carries the choice (older wizards don't); "off" switches an existing schedule off.
export function dailyReport(raw: unknown) {
  const r = obj(raw);
  const enabled = bool(r.enabled, false);
  // an hour must be chosen: a missing or empty one is never taken for midnight (Number(null) and Number("") are 0)
  const given = typeof r.hour === "number" || (typeof r.hour === "string" && /^\d{1,2}$/.test(r.hour.trim()));
  const hour = given ? Number(r.hour) : NaN;
  const roles = list(r.roles, 3).filter((x): x is string => ["owner", "admin", "manager"].includes(String(x)));
  if (enabled && (!Number.isInteger(hour) || hour < 0 || hour > 23)) throw new InputError("Choose the hour the daily report is sent.");
  return enabled
    ? { enabled: true, hour, roles, period: oneOf(r.period, ["yesterday", "last_24_hours"] as const, "yesterday") }
    : { enabled: false };
}

// #169 rebuild R6 (D-113, D-145): the live switch auth_invite_emails_live, asked for one owner invitation as the person
// acting. zella_invite_email_gate (server only) answers { live } and records the dry run on the invitation's business
// while the switch is off. Zella Voice's own admin invitations never ask it (D-146).
async function inviteEmailGate(admin: SupabaseClient, invitationId: string, actorId: string): Promise<unknown> {
  const { data, error } = await admin.rpc("zella_invite_email_gate", { p_invitation: invitationId, p_actor: actorId });
  if (error) throw new Error("zella_invite_email_gate failed");
  return data;
}

// Finishing setup: decisions and order in owner_invite.ts (finishSetupWith), tested with fakes. Wired here to the
// owner-only lookups of ownerInvitation.ts. Order: required setup from saved data -> the owner's invitation decides ->
// an open invitation is claimed (open -> sent) BEFORE the email, so a second click or window can't send another ->
// the workspace becomes active only once the email went out (or the invitation was already sent / accepted).
async function finishSetup(admin: SupabaseClient, fields: Json, actorId: string) {
  const businessId = requireId(fields.businessId);
  const business = await getBusiness(admin, businessId);
  const iso = () => new Date().toISOString();
  try {
    // the database's list first (sql/zella_setup_finish_check.sql): anything on it stops the finish before the owner's
    // invitation is touched; until it is installed the checks below decide, as before. A cancelled or suspended business
    // isn't asked (the database refuses it, NOT_ALLOWED): the finish's own 409 below says what to do (CodeAnt on #856)
    if (!business.cancelled_at && !business.suspended_at) {
      let check;
      try { check = await finishCheck(admin, businessId); } catch (e) {
        console.error("Finish check failed", e instanceof Error ? e.message : String(e));
        throw new FinishError("What blocks finishing couldn't be checked, so nothing was changed. Try again.", 503);
      }
      if (check.available && !check.ready) throw new FinishError(`Before finishing: ${check.problems.map((p) => p.text).join(" ")}`, 400);
    }
    const result = await finishSetupWith({
      business: () => Promise.resolve(business),
      async ownerInvitation() {
        const { data, error } = await latestOwnerInvitation(admin, businessId, "id, email, owner_name, status, expires_at, auth_user_id, last_error, updated_at");
        if (error) throw error;
        return data;
      },
      documents: () => documentsReady(admin, businessId),
      async openDays() {
        const { data, error } = await admin.from("business_hours").select("weekday").eq("business_id", businessId);
        if (error) throw error;
        return new Set((data ?? []).map((h) => h.weekday)).size;
      },
      async fallbackNumber() {
        // only the number calls are actually routed to counts: the receptionist's rules (copied there when Phone &
        // integrations is saved, or set by an admin in call routing). An answer saved only in setup does not.
        const { config } = await getReceptionist(admin, businessId);
        const live = obj(config?.escalation_rules).fallback_number;
        const forwardFrom = obj(obj(obj(business.setup_data).integrations).phone).forward_from;
        const n = toE164(typeof live === "string" ? live : null);
        return n && !sameLine(n, forwardFrom) ? n : null;
      },
      async planSaved() {
        // fails closed: no answer (for example the billing tables are not there yet) stops the finish
        const { data, error } = await admin.from("business_plans").select("id").eq("business_id", businessId).limit(1);
        if (error) throw new FinishError("The plan could not be checked. Make sure billing is set up, then try again.", 503);
        return (data ?? []).length > 0;
      },
      appUrlSet: () => appUrlUsable(Deno.env.get("ZELLA_APP_URL")) !== null,
      fallbackAtSend: () => savedFallbackNumber(admin, business),
      claim: (id) => moveOwnerInvitation(admin, id, { status: "sent", last_error: null, updated_at: iso() }),
      sendInvite: (email, name) => sendOwnerEmail(admin, email, name, businessId, appUrlUsable(Deno.env.get("ZELLA_APP_URL")) as string),
      async release(id, reason) {
        // only our own claim (still 'sent', no account yet) goes back to 'failed', so Retry can send it
        await admin.from("business_invitations").update({ status: "failed", last_error: reason, updated_at: iso() })
          .eq("id", id).eq("role", "owner").eq("status", "sent").is("auth_user_id", null);
      },
      async unclaim(id, before) {
        // CodeAnt on #704: only our own claim (still 'sent', no account yet) goes back exactly as it was (status,
        // last_error, updated_at), when the switch went off between the first check and the email
        await admin.from("business_invitations").update(before)
          .eq("id", id).eq("role", "owner").eq("status", "sent").is("auth_user_id", null);
      },
      async recordSent(id, userId) {
        const { data: rows, error: sentError } = await admin.from("business_invitations").update({
          auth_user_id: userId, invited_at: iso(), expires_at: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
          last_error: null, updated_at: iso(),
        }).eq("id", id).eq("role", "owner").eq("status", "sent").select("id");
        if (!sentError && !rows?.length) return "closed";   // cancelled while the email was going out
        const { data: member, error: lookupError } = await admin.from("business_members")
          .select("id").eq("business_id", businessId).eq("user_id", userId).maybeSingle();
        const { error: memberError } = lookupError ? { error: lookupError } : member ? { error: null }
          : await admin.from("business_members").insert({ business_id: businessId, user_id: userId, role: "owner", status: "invited" });
        const problem = sentError ?? memberError;
        if (!problem) return null;
        console.error("Invitation bookkeeping failed", problem);
        await admin.from("business_invitations").update({ last_error: "The owner couldn't be linked to the business.", updated_at: iso() }).eq("id", id);
        return "The owner couldn't be linked to the business.";
      },
      async activate() {
        // the AI receptionist stays disabled until the phone number and voice agent are connected and tested.
        // Never while suspended (BIZ-06): a suspension that lands during the finish wins, and the finish says so.
        const { data: rows, error } = await admin.from("businesses").update({ is_active: true, updated_at: iso() })
          .eq("id", businessId).is("suspended_at", null).is("cancelled_at", null).select("id");
        if (error) throw error;
        if (!rows?.length) return false;
        await advance(admin, businessId, "testing");
        return true;
      },
      emailGate: (id) => inviteEmailGate(admin, id, actorId),
      now: () => new Date(),
    });
    return withBefore({ businessId, businessName: business.name, ...result, after: lifecycleOf(await getBusiness(admin, businessId)) }, lifecycleOf(business));
  } catch (e) {
    if (e instanceof FinishError) throw new InputError(e.message, e.status);
    throw e;
  }
}

// ---------------------------------------------------------------------------
// Audit log
// ---------------------------------------------------------------------------

type AuditEntry = {
  action: string;
  business_id?: string | null;
  entity_type?: string | null;
  entity_id?: string | null;
  old_data?: Json | null;
  new_data?: Json | null;
};

type AuditContext = { userId: string; ip: string | null; userAgent: string | null };

// The permission one action needs, from every module's table (the dispatcher's one lookup; tests use it too).
export function permissionFor(action: string): string | undefined {
  return PERMISSIONS[action] ?? ONBOARDING_PERMISSIONS[action] ?? PLATFORM_PERMISSIONS[action] ?? CONFIG_PERMISSIONS[action] ??
    DETAIL_PERMISSIONS[action] ?? ACCESS_PERMISSIONS[action] ?? LIFECYCLE_PERMISSIONS[action] ?? OPS_PERMISSIONS[action] ??
    PROVIDER_PERMISSIONS[action] ?? RETENTION_PERMISSIONS[action] ?? SAFETY_PERMISSIONS[action] ?? AIPHONE_PERMISSIONS[action] ??
    CLOSURE_PERMISSIONS[action] ?? AUTOMATION_PLAN_PERMISSIONS[action] ?? PROVIDER_HEALTH_PERMISSIONS[action] ?? PROVIDER_MORE_PERMISSIONS[action] ??
    FINISH_CHECK_PERMISSIONS[action] ?? INDUSTRY_CONTROL_PERMISSIONS[action];
}

// One helper for every audit row; returns whether the row was written, and callers act on a failed write (an audit
// log export, a new authenticator and a sensitivity change fail closed; see the dispatcher). A failed write also raises
// an urgent audit_write_failed platform alert, and an action that stands carries auditWarning so the admin knows
// (BIZ-17). Suspensions and cancellations are also recorded by the database's own trigger (zella_audit_privileged).
export const AUDIT_WARNING = "Saved, but it could not be recorded in the activity log. The Zella Voice team has been alerted.";
export async function writeAudit(admin: SupabaseClient, ctx: AuditContext, entry: AuditEntry): Promise<boolean> {
  const { error } = await admin.from("audit_logs").insert({
    ...entry,
    user_id: ctx.userId,
    ip_address: ctx.ip,
    user_agent: ctx.userAgent,
  });
  if (!error) return true;
  console.error("Audit log write failed", errorTag(error));
  const { error: alertError } = await admin.rpc("zella_platform_alert", {
    p_kind: "audit_write_failed", p_title: "An admin action was not recorded in the audit log",
    p_detail: `${entry.action} by admin ${ctx.userId}`, p_severity: "urgent", p_business_id: entry.business_id ?? null,
    p_dedupe_key: entry.action, p_meta: { audit_action: entry.action, entity_type: entry.entity_type ?? null },
  });
  if (alertError) console.error("Audit failure alert failed", errorTag(alertError));
  return false;
}

function requestContext(req: Request, userId: string): AuditContext {
  const ip = clientIp(req.headers);   // never the caller-written first X-Forwarded-For value (M10)
  return { userId, ip, userAgent: req.headers.get("user-agent")?.slice(0, 300) ?? null };
}

// What each setup action records. Large content (FAQs, policies) is
// summarised as counts so the log stays readable.
// deno-lint-ignore no-explicit-any
export const AUDITED: Record<string, (fields: Json, result: any) => AuditEntry> = {
  // a sender setting is recorded by the database itself, with the reason (senderSettingSave): no second row
  platform_setting_save: (_fields, r) => (r?.audited === true ? (null as unknown as AuditEntry) : {
    action: "platform.setting_updated",
    entity_type: "platform_setting",
    old_data: { key: r.key, value: r.previous },
    new_data: { key: r.key, value: r.value },
  }),
  // The nine setup saves write their own audit rows in their database transaction (sql/zella_setup_saves.sql).
  setup_save_modules: (fields, r) => ({
    action: "modules.updated",
    business_id: r.businessId,
    entity_type: "business_modules",
    old_data: beforeOf(r),
    new_data: {
      enabled_modules: r.enabledModules,
      enabled_module_ids: list(fields.enabledModuleIds, 100).map((id) => text(id, 64)).filter((id) => UUID_RE.test(id)).sort(),
    },
  }),
  industry_save: (_fields, r) => ({
    action: "industry.updated",
    entity_type: "industry",
    entity_id: r.industryId,
    old_data: { name: r.name, terminology: r.previousTerminology },
    new_data: {
      name: r.name,
      terminology: r.terminology,
      modules_added: r.modulesCreated,
      modules_updated: r.modulesUpdated,
      modules_switched_off: r.modulesSwitchedOff,
      booking_model: r.bookingModel,
      automation_defaults_changed: r.automationDefaultsChanged || undefined,
      switched_off_without_confirmation: r.confirmedWithoutCount || undefined,
      reason: r.reason ?? undefined,
    },
  }),
  industry_create: (_fields, r) => ({
    action: "industry.created",
    entity_type: "industry",
    entity_id: r.industryId,
    new_data: { name: r.name, copied_from: r.copiedFrom, modules: r.modules },
  }),
  admin_invite: (_fields, r) => ({
    action: r.reactivated ? "admin.reactivated" : "admin.added",
    entity_type: "platform_admin",
    entity_id: r.targetUserId,
    new_data: { email: r.email, role: r.role, invitation_sent: r.invited, can_approve: r.canApprove || undefined, reason: r.reason ?? undefined },
  }),
  admin_sessions_end: (_fields, r) => ({
    action: "admin.sessions_ended",
    entity_type: "platform_admin",
    entity_id: r.targetUserId,
    new_data: { sessions_ended: r.sessionsEnded },
  }),
  admin_update: (_fields, r) => ({
    action: "admin.updated",
    entity_type: "platform_admin",
    entity_id: r.targetUserId,
    old_data: r.before,
    new_data: { ...r.after, sessions_ended: r.sessionsEnded, reason: r.reason ?? undefined },
  }),
  ticket_create: (_fields, r) => ({
    action: "ticket.created",
    business_id: r.businessId,
    entity_type: "support_ticket",
    entity_id: r.ticketId,
    new_data: { subject: r.subject },
  }),
  ticket_update: (_fields, r) => ({
    action: "ticket.updated",
    business_id: r.businessId,
    entity_type: "support_ticket",
    entity_id: r.ticketId,
    new_data: r.changes,
  }),
  plan_save: (_fields, r) => ({
    action: r.created ? "plan.created" : "plan.updated",
    entity_type: "plan",
    entity_id: r.planId,
    old_data: r.before,
    new_data: r.after,
  }),
  business_suspend: (_fields, r) => ({
    action: "business.suspended",
    business_id: r.businessId,
    entity_type: "business",
    entity_id: r.businessId,
    old_data: beforeOf(r),
    new_data: { ...(r.after ?? {}), reason: r.reason || null },
  }),
  business_reactivate: (_fields, r) => ({
    action: "business.reactivated",
    business_id: r.businessId,
    entity_type: "business",
    entity_id: r.businessId,
    old_data: beforeOf(r),
    new_data: r.after ?? null,
  }),
  business_cancel: (_fields, r) => ({
    action: "business.cancellation_scheduled",
    business_id: r.businessId,
    entity_type: "business",
    entity_id: r.businessId,
    old_data: beforeOf(r),
    new_data: {
      cancel_at: r.cancelAt,
      reason: r.reason || null,
      continue_email: r.emailSent ? "sent to n8n" : `not sent: ${r.emailError}`,
    },
  }),
  business_undo_cancel: (_fields, r) => ({
    action: "business.cancellation_undone",
    business_id: r.businessId,
    entity_type: "business",
    entity_id: r.businessId,
    old_data: beforeOf(r) ?? { cancel_at: r.previousCancelAt },
    new_data: { cancel_at: null, cancellation_reason: null },
  }),
  invitation_resend: (_fields, r) => ({
    // D-145: while invitation emails are switched off a resend is held, never recorded as resent or failed
    action: r.emailsOff ? "invitation.resend_held" : r.invitationStatus === "sent" ? "invitation.resent" : "invitation.failed",
    business_id: r.businessId,
    entity_type: "business_invitation",
    old_data: beforeOf(r),
    new_data: { email: mask(r.email), status: r.invitationStatus, ...(r.emailsOff ? { emails_off: true } : {}),
      ...(r.invitationError ? { error: maskText(r.invitationError) } : {}) },
  }),
  setup_finish: (_fields, r) => ({
    // emails off: nothing was sent this time, whatever an earlier attempt left (CodeAnt on #704)
    action: r.emailsOff
      ? "setup.finished"
      : r.invitationStatus === "sent"
      ? "invitation.sent"
      : r.invitationStatus === "failed"
      ? "invitation.failed"
      : "setup.finished",
    business_id: r.businessId,
    entity_type: "business",
    entity_id: r.businessId,
    old_data: beforeOf(r),
    new_data: {
      ...(r.after ?? {}),
      invitation_status: r.invitationStatus,
      ...(r.emailsOff ? { emails_off: true } : {}),
      ...(r.invitationError ? { error: maskText(r.invitationError) } : {}),
    },
  }),
};

// Every row of a query, read in pages of 1000 (the API's row cap) by an unchanging key: each page starts after the
// last key read (page(null) is the first), so a row renamed or added meanwhile can't be read twice or skipped.
// deno-lint-ignore no-explicit-any
async function everyRow(key: string, page: (after: string | null) => PromiseLike<{ data: any[] | null; error: unknown }>) {
  // deno-lint-ignore no-explicit-any
  const out: any[] = [];
  let after: string | null = null;
  for (;;) {
    const { data, error } = await page(after);
    if (error) throw error;
    const rows = data ?? [];
    out.push(...rows);
    if (rows.length < 1000) return out;
    after = String(rows[rows.length - 1][key]);
  }
}


async function businessNames(admin: SupabaseClient, ids: (string | null)[]) {
  const unique = [...new Set(ids.filter((id): id is string => Boolean(id)))];
  if (!unique.length) return {} as Record<string, string>;
  const { data, error } = await admin.from("businesses").select("id, name").in("id", unique);
  if (error) throw error;
  return Object.fromEntries((data ?? []).map((b) => [b.id, b.name])) as Record<string, string>;
}

// ---------------------------------------------------------------------------
// Admin pages: overview, business details, audit logs
// ---------------------------------------------------------------------------

const DRAFT_STATUSES = [
  "started", "business_info", "owner_setup", "industry_setup", "ai_setup",
  "communications_setup", "automation_setup",
];

async function overviewData(admin: SupabaseClient) {
  await processCancellations(admin);
  const since = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000).toISOString();
  const now = Date.now();

  const [
    businessesResult, industriesResult, invitationsResult, agentsResult,
    callsResult, aiCallsResult, ticketsResult, integrationsResult, logsResult,
  ] = await Promise.all([
    admin.from("businesses")
      .select("id, name, industry_id, onboarding_status, is_active, created_at, updated_at, suspended_at, cancel_at, cancelled_at")
      .order("updated_at", { ascending: false }),
    admin.from("industries").select("id, name"),
    admin.from("business_invitations")
      .select("id, business_id, email, status, expires_at, last_error, created_at"),
    admin.from("ai_agents").select("business_id, status").eq("agent_type", "receptionist"),
    admin.from("calls").select("id", { count: "exact", head: true }).gte("created_at", since),
    admin.from("calls").select("id", { count: "exact", head: true })
      .gte("created_at", since).eq("ai_handled", true),
    admin.from("support_tickets").select("id", { count: "exact", head: true })
      .in("status", ["open", "in_progress"]),
    admin.from("integrations")
      .select("id, business_id, provider, integration_type, status, error_message, updated_at")
      .in("status", ["error", "disconnected"]),
    // "Recent activity" is what admins did: the database's own system records (no person) stay in the audit log
    admin.from("audit_logs")
      .select("id, action, business_id, user_id, entity_type, created_at, actor_key:new_data->>actor")
      .not("user_id", "is", null)
      .order("created_at", { ascending: false })
      .limit(12),
  ]);

  const queryError = businessesResult.error ?? industriesResult.error ??
    invitationsResult.error ?? agentsResult.error ?? callsResult.error ??
    aiCallsResult.error ?? ticketsResult.error ?? integrationsResult.error ??
    logsResult.error;
  if (queryError) throw queryError;

  const businesses = businessesResult.data ?? [];
  const invitations = invitationsResult.data ?? [];
  const industryName = new Map((industriesResult.data ?? []).map((i) => [i.id, i.name]));
  const nameById = new Map(businesses.map((b) => [b.id, b.name]));

  // Suspended and cancelled businesses are counted separately, never as live or in setup.
  const running = businesses.filter((b) => !b.suspended_at && !b.cancelled_at);
  const count = (statuses: string[]) =>
    running.filter((b) => statuses.includes(b.onboarding_status)).length;
  const suspended = businesses.filter((b) => b.suspended_at && !b.cancelled_at);
  const cancelled = businesses.filter((b) => b.cancelled_at);
  const cancelling = businesses
    .filter((b) => b.cancel_at && !b.cancelled_at)
    .sort((a, b) => a.cancel_at.localeCompare(b.cancel_at));

  const expired = invitations.filter((i) =>
    i.status === "expired" ||
    (i.status === "sent" && i.expires_at && new Date(i.expires_at).getTime() < now)
  );

  const attention = [
    ...invitations.filter((i) => i.status === "failed").map((i) => ({
      kind: "invitation_failed",
      businessId: i.business_id,
      businessName: nameById.get(i.business_id) ?? "Unknown business",
      detail: i.last_error || `Invitation to ${i.email} failed`,
    })),
    ...expired.map((i) => ({
      kind: "invitation_expired",
      businessId: i.business_id,
      businessName: nameById.get(i.business_id) ?? "Unknown business",
      detail: `Invitation to ${i.email} expired`,
    })),
    ...(integrationsResult.data ?? []).map((i) => ({
      kind: "integration_error",
      businessId: i.business_id,
      businessName: nameById.get(i.business_id) ?? "Unknown business",
      detail: `${i.provider} ${i.status}${i.error_message ? `: ${i.error_message}` : ""}`,
    })),
    ...businesses.filter((b) => b.onboarding_status === "failed").map((b) => ({
      kind: "setup_failed",
      businessId: b.id,
      businessName: b.name,
      detail: "Setup marked as failed",
    })),
  ];

  const logs = logsResult.data ?? [];
  const [actors, connectionTotals] = await Promise.all([resolveUsers(admin, logs.map((l) => l.user_id)), connectionCounts(admin)]);

  return {
    stats: {
      totalBusinesses: businesses.length,
      setupsInProgress: count(DRAFT_STATUSES),
      setupComplete: count(["testing", "ready"]),
      live: count(["active"]),
      pendingInvitations: invitations.filter((i) => ["pending", "sent"].includes(i.status)).length - expired.filter((i) => i.status === "sent").length,
      acceptedInvitations: invitations.filter((i) => i.status === "accepted").length,
      // Live and answering from the shared definition (zella_connection_counts); null when it isn't applied yet.
      receptionistsLive: connectionTotals?.live ?? null,
      receptionistsAnswering: connectionTotals?.answering ?? null,
      receptionistsSwitchedOn: (agentsResult.data ?? []).filter((a) => a.status === "active").length,
      callsLast30Days: callsResult.count ?? 0,
      aiCallsLast30Days: aiCallsResult.count ?? 0,
      openTickets: ticketsResult.count ?? 0,
      suspended: suspended.length,
      cancelling: cancelling.length,
      cancelled: cancelled.length,
    },
    funnel: [
      { label: "Draft", count: count(DRAFT_STATUSES) },
      { label: "Setup complete", count: count(["testing", "ready"]) },
      { label: "Live", count: count(["active"]) },
      { label: "Suspended", count: suspended.length },
      { label: "Canceled", count: cancelled.length },
    ],
    upcomingCancellations: cancelling.slice(0, 8).map((b) => ({
      id: b.id,
      name: b.name,
      cancelAt: b.cancel_at,
    })),
    inProgress: running
      .filter((b) => DRAFT_STATUSES.includes(b.onboarding_status))
      .slice(0, 8)
      .map((b) => ({
        id: b.id,
        name: b.name,
        industry: industryName.get(b.industry_id) ?? "Unassigned",
        status: b.onboarding_status,
        updatedAt: b.updated_at,
      })),
    recentBusinesses: [...businesses]
      .sort((a, b) => b.created_at.localeCompare(a.created_at))
      .slice(0, 5)
      .map((b) => ({
        id: b.id,
        name: b.name,
        industry: industryName.get(b.industry_id) ?? "Unassigned",
        status: b.cancelled_at ? "cancelled" : b.suspended_at ? "suspended" : b.onboarding_status,
        createdAt: b.created_at,
      })),
    attention,
    activity: logs.map(({ actor_key, ...l }) => ({
      ...l,
      actor: actorName({ new_data: { actor: actor_key } }, actors[l.user_id]),
      business_name: l.business_id ? nameById.get(l.business_id) ?? null : null,
    })),
  };
}

// ticketWords: this admin has support.manage. Without it an entry about a support ticket leaves out what the ticket says (ticket_words.ts), and the answer
// says so (ticketWordsShown false, ticket_words_hidden on each such entry): the audit record itself is never changed. Left out unless said (fails closed).
export async function auditLogList(admin: SupabaseClient, fields: Json, role: string | null = null, ticketWords = false) {
  // ACC-12: person, dates, action and record filters; a (created_at, id) cursor, so entries with the same time are
  // never skipped (access.ts).
  const limit = AUDIT_PAGE;
  const filters = auditFilters(fields, InputError);
  const before = typeof fields.before === "string" ? fields.before : "";
  const cursor = auditCursor(before);
  if (before && !cursor) throw new InputError("The page marker is not valid");
  const { data, error } = await applyAuditFilters(admin.from("audit_logs").select(AUDIT_COLUMNS), filters, cursor, role).limit(limit + 1);
  if (error) throw error;

  type AuditRow = { id: string; created_at: string; user_id: string | null; business_id: string | null } & Json;
  const rows = (data ?? []) as AuditRow[];
  const page = rows.slice(0, limit);
  const [actors, names] = await Promise.all([
    resolveUsers(admin, page.map((r) => r.user_id)),
    businessNames(admin, page.map((r) => r.business_id)),
  ]);

  // the first page also carries the lists the filters choose from
  let businesses: { id: string; name: string }[] | undefined;
  let people: { id: string; email: string | null }[] | undefined;
  if (!cursor) {
    // every business and every admin, read 1000 at a time by id, so the pickers are never cut off; sorted by name after
    // (a fresh query for each page: a builder keeps every filter added to it)
    const businessRows = () => admin.from("businesses").select("id, name"), adminRows = () => admin.from("platform_admins").select("user_id");
    const [list, admins] = await Promise.all([
      everyRow("id", (after) => (after ? businessRows().gt("id", after) : businessRows()).order("id").limit(1000)),
      everyRow("user_id", (after) => (after ? adminRows().gt("user_id", after) : adminRows()).order("user_id").limit(1000)),
    ]);
    businesses = (list as { id: string; name: string }[])
      .sort((a, b) => String(a.name ?? "").localeCompare(String(b.name ?? "")) || a.id.localeCompare(b.id));
    // every admin, resolved 100 at a time (resolveUsers reads at most 100), so nobody is left out of the person filter
    const ids = [...new Set((admins ?? []).map((a) => a.user_id))];
    const emails: Record<string, string | null> = {};
    for (let i = 0; i < ids.length; i += 100) Object.assign(emails, await resolveUsers(admin, ids.slice(i, i + 100)));
    people = ids.map((id) => ({ id, email: emails[id] ?? null })).sort((a, b) => String(a.email).localeCompare(String(b.email)));
  }

  return {
    logs: page.map((r) => ({
      ...ticketAuditFor(r, ticketWords),
      actor: actorName(r, r.user_id ? actors[r.user_id] : null),
      business_name: r.business_id ? names[r.business_id] ?? null : null,
    })),
    nextCursor: rows.length > limit ? nextAuditCursor(page[page.length - 1]) : null,
    businesses,
    people,
    canExport: Boolean(role && AUDIT_EXPORT_ROLES.includes(role)),
    ticketWordsShown: ticketWords,
  };
}

// ---------------------------------------------------------------------------
// Industry configuration
// ---------------------------------------------------------------------------

const VOICE_KEYS = [
  "greeting", "caller_role", "staff_role", "booking_action", "primary_service",
] as const;

function slugify(value: string) {
  return value
    .toLowerCase()
    .replace(/&/g, " and ")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 60) || "item";
}

function uniqueSlug(base: string, used: Set<string>) {
  let slug = base;
  let n = 2;
  while (used.has(slug)) slug = `${base}-${n++}`;
  used.add(slug);
  return slug;
}

async function industriesList(admin: SupabaseClient) {
  // Businesses are read in pages: a single read stops at PostgREST's max_rows (1000) and undercounts.
  const [industriesResult, configsResult, modulesResult, businessRows] = await Promise.all([
    admin.from("industries").select("id, name, slug, description, is_active, created_at, identity").order("name"),
    admin.from("industry_configurations").select("industry_id, terminology, updated_at"),
    admin.from("industry_modules")
      .select("id, industry_id, name, slug, description, is_active")
      .order("name"),
    allRows<{ industry_id: string | null }>((from, to) => admin.from("businesses").select("industry_id").order("id").range(from, to)),
  ]);

  const queryError = industriesResult.error ?? configsResult.error ?? modulesResult.error;
  if (queryError) throw queryError;

  const counts = new Map<string, number>();
  for (const b of businessRows) {
    if (b.industry_id) counts.set(b.industry_id, (counts.get(b.industry_id) ?? 0) + 1);
  }

  const configByIndustry = new Map((configsResult.data ?? []).map((c) => [c.industry_id, c]));
  const modules = modulesResult.data ?? [];

  // CFG-05: industry data (sql/zella_industry_data.sql). Left out, with industryData false, until it is applied.
  const [dataResult, defaultsResult] = await Promise.all([
    admin.from("industries").select("id, sensitive, booking_model"),
    admin.from("industry_configurations").select("industry_id, automation_defaults"),
  ]);
  const industryData = !missingColumn(dataResult.error) && !missingColumn(defaultsResult.error);
  if (industryData && (dataResult.error ?? defaultsResult.error)) throw dataResult.error ?? defaultsResult.error;
  const dataById = new Map(industryData ? (dataResult.data ?? []).map((d: Json) => [d.id, d]) : []);
  // launch status, regulated and safety lines (owner, 20 Dec 2026: the Industries page; industry_controls.ts)
  const extras = await industryExtras(admin);
  const defaultsById = new Map(industryData ? (defaultsResult.data ?? []).map((d: Json) => [d.industry_id, d.automation_defaults]) : []);

  return {
    industryData,
    bookingModels: BOOKING_MODELS,
    industries: (industriesResult.data ?? []).map((industry) => ({
      ...industry,
      sensitive: industryData ? Boolean(obj(dataById.get(industry.id)).sensitive) : null,
      bookingModel: industryData ? (obj(dataById.get(industry.id)).booking_model ?? null) : null,
      automationDefaults: industryData ? (defaultsById.get(industry.id) ?? null) : null,
      terminology: obj(configByIndustry.get(industry.id)?.terminology),
      configUpdatedAt: configByIndustry.get(industry.id)?.updated_at ?? null,
      modules: modules.filter((m) => m.industry_id === industry.id),
      businessCount: counts.get(industry.id) ?? 0,
      launchState: extras.get(industry.id)?.launchState ?? null,
      regulated: extras.get(industry.id)?.regulated ?? null,
      safetyLineCount: extras.get(industry.id)?.safetyLineCount ?? 0,
      crmDashboard: extras.get(industry.id)?.crmDashboard ?? null,
    })),
  };
}

async function industrySave(admin: SupabaseClient, fields: Json) {
  const industryId = requireId(fields.industryId, "industry");

  const { data: industry, error: industryError } = await admin
    .from("industries").select("id, name").eq("id", industryId).maybeSingle();
  if (industryError) throw industryError;
  if (!industry) throw new InputError("Industry not found", 404);

  // CFG-01: switching a module off removes it at once from every business in the industry (zella_module_on needs
  // industry_modules.is_active), so a module that businesses use now is only switched off when the admin confirmed it
  // after seeing "N businesses lose X". Checked before anything is written.
  const { data: current, error: currentError } = await admin
    .from("industry_modules").select("id, slug, name, is_active").eq("industry_id", industryId);
  if (currentError) throw currentError;
  const requested = list(fields.modules, 60).map(obj)
    .map((m) => ({ id: text(m.id, 64), isActive: bool(m.isActive, true) })).filter((m) => m.id);
  const turningOff = requested.filter((r) => (current ?? []).some((m) => m.id === r.id && m.is_active && !r.isActive));
  const usage = await moduleUsage(admin, industryId, turningOff.map((m) => m.id));
  const offCheck = switchOffCheck(current ?? [], requested, usage, fields.confirmOff);
  if (offCheck.unconfirmed.length) throw new InputError(switchOffMessage(offCheck.unconfirmed), 409);
  // a confirmed switch off of a module businesses use needs a reason for the audit log (only an older app that sends
  // no confirmation at all is let through without one, LEGACY_SWITCH_OFF_ALLOWED)
  if (!offCheck.legacy && offCheck.switchedOff.some((m) => m.businesses > 0) && text(fields.reason, 300).length < 3) {
    throw new InputError("Give a short reason for switching these modules off (it goes in the audit log)");
  }

  const { data: config, error: configError } = await admin
    .from("industry_configurations")
    .select("id, terminology")
    .eq("industry_id", industryId)
    .maybeSingle();
  if (configError) throw configError;

  // Merge onto the existing terminology so keys this page doesn't manage are kept.
  const previous = obj(config?.terminology);
  const input = obj(fields.terminology);
  const next: Json = { ...previous };

  for (const key of TERMINOLOGY_KEYS) {
    const value = text(input[key], 60);
    if (value) next[key] = value;
    else delete next[key];
  }

  const voiceInput = obj(input.voice);
  const voice: Json = { ...obj(previous.voice) };
  for (const key of VOICE_KEYS) {
    const value = text(voiceInput[key], key === "greeting" ? 500 : 60);
    if (value) voice[key] = value;
    else delete voice[key];
  }
  next.voice = voice;

  const now = new Date().toISOString();

  // CFG-05: the booking model and default automations, only when the page sends them (an older page doesn't).
  const industryUpdate: Json = { description: text(fields.description, 500) || null };
  if ("bookingModel" in fields) {
    const model = fields.bookingModel === null || fields.bookingModel === "" ? null : text(fields.bookingModel, 40);
    if (model !== null && !(BOOKING_MODELS as readonly string[]).includes(model)) throw new InputError("Choose a booking model from the list");
    industryUpdate.booking_model = model;
  }
  const defaults = "automationDefaults" in fields ? cleanAutomationDefaults(fields.automationDefaults, InputError) : undefined;
  const { error: describeError } = await admin
    .from("industries")
    .update(industryUpdate)
    .eq("id", industryId);
  if (missingColumn(describeError)) throw new InputError("Industry data isn't switched on yet. Reload the page.", 409);
  if (describeError) throw describeError;

  const configValues: Json = { terminology: next };
  if (defaults !== undefined) configValues.automation_defaults = defaults;
  const { error: termsError } = config
    ? await admin.from("industry_configurations")
      .update({ ...configValues, updated_at: now })
      .eq("id", config.id)
    : await admin.from("industry_configurations")
      .insert({ industry_id: industryId, ...configValues });
  if (missingColumn(termsError)) throw new InputError("Industry data isn't switched on yet. Reload the page.", 409);
  if (termsError) throw termsError;

  // Modules are added, renamed or switched off. Never deleted: deleting would
  // silently remove the module from every business that already uses it.
  const known = new Set<string>((current ?? []).map((m: { id: string }) => m.id));
  const usedSlugs = new Set<string>((current ?? []).map((m: { slug: string }) => m.slug));
  let created = 0;
  let changed = 0;

  for (const item of list(fields.modules, 60).map(obj)) {
    const name = text(item.name, 80);
    if (!name) throw new InputError("Every module needs a name");

    const values = {
      name,
      description: text(item.description, 300) || null,
      is_active: bool(item.isActive, true),
    };
    const id = text(item.id, 64);

    if (id) {
      if (!known.has(id)) throw new InputError("One of the modules no longer exists. Reload and try again.");
      const { error } = await admin.from("industry_modules")
        .update(values).eq("id", id).eq("industry_id", industryId);
      if (error) throw error;
      changed++;
    } else {
      const { error } = await admin.from("industry_modules").insert({
        ...values,
        industry_id: industryId,
        slug: uniqueSlug(slugify(name), usedSlugs),
      });
      if (error) throw error;
      created++;
    }
  }

  return {
    industryId,
    name: industry.name,
    modulesCreated: created,
    modulesUpdated: changed,
    previousTerminology: previous,
    terminology: next,
    bookingModel: "booking_model" in industryUpdate ? industryUpdate.booking_model : undefined,
    automationDefaultsChanged: defaults !== undefined,
    modulesSwitchedOff: offCheck.switchedOff,
    confirmedWithoutCount: offCheck.legacy && offCheck.switchedOff.some((m) => m.businesses > 0),
    reason: text(fields.reason, 300) || null,
  };
}

async function industryCreate(admin: SupabaseClient, fields: Json) {
  const name = text(fields.name, 80);
  if (!name) throw new InputError("Enter an industry name");

  const { data: all, error: allError } = await admin.from("industries").select("name, slug");
  if (allError) throw allError;

  if ((all ?? []).some((i) => i.name.trim().toLowerCase() === name.toLowerCase())) {
    throw new InputError("An industry with this name already exists", 409);
  }

  let terminology: Json = {};
  let modules: { name: string; slug: string; description: string | null }[] = [];
  const copyFromId = text(fields.copyFromId, 64);

  if (copyFromId) {
    requireId(copyFromId, "industry to copy from");
    const [configResult, modulesResult] = await Promise.all([
      admin.from("industry_configurations").select("terminology").eq("industry_id", copyFromId).maybeSingle(),
      admin.from("industry_modules").select("name, slug, description")
        .eq("industry_id", copyFromId).eq("is_active", true),
    ]);
    const copyError = configResult.error ?? modulesResult.error;
    if (copyError) throw copyError;
    terminology = obj(configResult.data?.terminology);
    modules = modulesResult.data ?? [];
  }

  const slug = uniqueSlug(
    slugify(name),
    new Set<string>((all ?? []).map((i: { slug: string }) => i.slug)),
  );

  const { data: industry, error: createError } = await admin
    .from("industries")
    .insert({ name, slug, description: text(fields.description, 500) || null, is_active: true })
    .select("id")
    .single();
  if (createError) throw createError;

  // If anything after this fails, remove the half-created industry.
  try {
    const { error: configError } = await admin
      .from("industry_configurations")
      .insert({ industry_id: industry.id, terminology });
    if (configError) throw configError;

    if (modules.length) {
      const { error: modulesError } = await admin.from("industry_modules").insert(
        modules.map((m) => ({
          industry_id: industry.id,
          name: m.name,
          slug: m.slug,
          description: m.description,
          is_active: true,
        })),
      );
      if (modulesError) throw modulesError;
    }

    // CFG-05: a copy also takes the booking model, default automations and safety lines. A new industry always starts
    // sensitive (the column's default) until a Zella Voice owner turns that off. Skipped before the migration.
    if (copyFromId) {
      const [src, srcConfig] = await Promise.all([
        admin.from("industries").select("booking_model").eq("id", copyFromId).maybeSingle(),
        admin.from("industry_configurations").select("automation_defaults, safety_rules").eq("industry_id", copyFromId).maybeSingle(),
      ]);
      if (!missingColumn(src.error) && !missingColumn(srcConfig.error)) {
        if (src.error ?? srcConfig.error) throw src.error ?? srcConfig.error;
        const [a, b] = await Promise.all([
          admin.from("industries").update({ booking_model: obj(src.data).booking_model ?? null }).eq("id", industry.id),
          admin.from("industry_configurations").update({
            automation_defaults: obj(srcConfig.data).automation_defaults ?? null, safety_rules: obj(srcConfig.data).safety_rules ?? null,
          }).eq("industry_id", industry.id),
        ]);
        if (a.error ?? b.error) throw a.error ?? b.error;
      }
      // and its CRM: the parts and the dashboard (D-366). Without the column (before the migration) only the parts.
      const { data: parts, error: partsError } = await admin.from("industry_configurations").select("features").eq("industry_id", copyFromId).maybeSingle();
      if (partsError) throw partsError;
      const { data: dash, error: dashError } = await admin.from("industry_configurations").select("crm_dashboard").eq("industry_id", copyFromId).maybeSingle();
      if (dashError && !missingColumn(dashError)) throw dashError;
      const capabilities = obj(parts?.features).capabilities, dashboard = dashError ? null : obj(dash).crm_dashboard;
      const crm: Json = { ...(capabilities ? { features: { capabilities } } : {}), ...(dashboard ? { crm_dashboard: dashboard } : {}) };
      if (Object.keys(crm).length) {
        const { error } = await admin.from("industry_configurations").update(crm).eq("industry_id", industry.id);
        if (error) throw error;
      }
    }
  } catch (error) {
    await admin.from("industry_modules").delete().eq("industry_id", industry.id);
    await admin.from("industry_configurations").delete().eq("industry_id", industry.id);
    await admin.from("industries").delete().eq("id", industry.id);
    throw error;
  }

  return { industryId: industry.id, name, copiedFrom: copyFromId || null, modules: modules.length };
}

// ---------------------------------------------------------------------------
// AI agents across all businesses
// ---------------------------------------------------------------------------

async function agentsList(admin: SupabaseClient) {
  const since = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000).toISOString();

  const [agentsResult, configsResult, businessesResult, industriesResult, callsResult] =
    await Promise.all([
      admin.from("ai_agents")
        .select("id, business_id, name, status, updated_at")
        .eq("agent_type", "receptionist"),
      admin.from("ai_agent_configs").select("agent_id, personality, knowledge_base, voice_config, updated_at"),
      admin.from("businesses").select("id, name, industry_id, onboarding_status, is_active"),
      admin.from("industries").select("id, name"),
      admin.from("calls")
        .select("business_id, created_at, ai_handled")
        .gte("created_at", since)
        .order("created_at", { ascending: false })
        .limit(10000),
    ]);

  const queryError = agentsResult.error ?? configsResult.error ?? businessesResult.error ??
    industriesResult.error ?? callsResult.error;
  if (queryError) throw queryError;

  // Phone, Vapi link, answering and live come from the one shared definition (zella_business_connections).
  const agentBusinesses = (agentsResult.data ?? []).map((a) => a.business_id);
  const [connections, deliveries] = await Promise.all([connectionsFor(admin, agentBusinesses), deliveriesFor(admin, agentBusinesses)]);

  const configByAgent = new Map((configsResult.data ?? []).map((c) => [c.agent_id, c]));
  const businessById = new Map((businessesResult.data ?? []).map((b) => [b.id, b]));
  const industryName = new Map((industriesResult.data ?? []).map((i) => [i.id, i.name]));

  const callStats = new Map<string, { aiCalls: number; lastCallAt: string | null }>();
  for (const call of callsResult.data ?? []) {
    const stat = callStats.get(call.business_id) ?? { aiCalls: 0, lastCallAt: null };
    if (call.ai_handled) stat.aiCalls++;
    if (!stat.lastCallAt) stat.lastCallAt = call.created_at;
    callStats.set(call.business_id, stat);
  }

  const agents = (agentsResult.data ?? [])
    .filter((agent) => businessById.has(agent.business_id))
    .map((agent) => {
      const business = businessById.get(agent.business_id)!;
      const config = configByAgent.get(agent.id);
      const kb = obj(config?.knowledge_base);
      const hours = obj(kb.hours);
      const services = Array.isArray(kb.services) ? kb.services.length : 0;
      const faqs = Array.isArray(kb.faqs) ? kb.faqs.length : 0;
      const greeting = text(obj(config?.voice_config).greeting, 500);
      const stat = callStats.get(agent.business_id);
      const link = connections?.get(agent.business_id) ?? null;
      const served = deliveries?.get(agent.business_id) ?? null;

      const checks = {
        knowledge: services + faqs > 0,
        hours: Object.values(hours).some((h) => obj(h).closed === true || Boolean(obj(h).open)),
        greeting: Boolean(greeting),
        phone: link?.phone ?? false,
        voice: link?.vapi_linked ?? false,
      };

      return {
        agentId: agent.id,
        businessId: agent.business_id,
        businessName: business.name,
        industry: industryName.get(business.industry_id) ?? "Unassigned",
        stage: business.onboarding_status,
        name: agent.name,
        status: agent.status,
        personality: config?.personality ?? "",
        services,
        faqs,
        checks,
        ready: Object.values(checks).filter(Boolean).length,
        live: link?.live ?? false,
        answering: link?.answering ?? false,
        lastServedAt: link?.last_served_at ?? null,
        businessState: link?.business_state ?? null,
        // COM-03: what calls actually got (null when sql/zella_agent_delivery_admin.sql isn't applied)
        delivery: served && {
          lastOutcome: served.last_outcome, lastAt: served.last_at, served7d: served.served_7d, notReady7d: served.not_ready_7d,
          unknownNumber7d: served.unknown_number_7d, forwardedUsage7d: served.forwarded_usage_7d,
          // sql/zella_delivery_summary_outcomes.sql (CodeAnt round 3 on #679): undefined until it is applied
          closedUsage7d: served.closed_usage_7d, overCallLimit7d: served.over_call_limit_7d,
          forwardedPayment7d: served.forwarded_payment_7d, closedPayment7d: served.closed_payment_7d,
          lastProblems: served.last_problems, lastProblemAt: served.last_problem_at, servedVersion: served.served_version,
          publishedVersion: served.published_version, syncStatus: served.published_sync_status, syncError: served.published_sync_error,
        },
        aiCallsLast30Days: stat?.aiCalls ?? 0,
        lastCallAt: stat?.lastCallAt ?? null,
        updatedAt: config?.updated_at ?? agent.updated_at,
      };
    })
    .sort((a, b) => a.businessName.localeCompare(b.businessName));

  return {
    agents,
    connectionsAvailable: connections !== null,
    deliveriesAvailable: deliveries !== null,
    stats: {
      total: agents.length,
      live: agents.filter((a) => a.live).length,
      answering: agents.filter((a) => a.answering).length,
      notReady7d: deliveries ? agents.filter((a) => (a.delivery?.notReady7d ?? 0) > 0).length : null,
      readyToConnect: agents.filter((a) => a.checks.knowledge && a.checks.hours && a.checks.greeting && !a.checks.voice).length,
      missingKnowledge: agents.filter((a) => !a.checks.knowledge).length,
    },
  };
}

// ---------------------------------------------------------------------------
// Platform admins (Users & Access)
// ---------------------------------------------------------------------------

// The restricted roles need sql/zella_settings_system.sql (role check and permission matrix).
const ADMIN_ROLES = ["super_admin", "zella_owner", "platform_operations", "billing_admin", "support_admin", "security_admin", "read_only_admin"] as const;

async function callerRole(admin: SupabaseClient, userId: string) {
  const { data, error } = await admin
    .from("platform_admins")
    .select("role, is_active")
    .eq("user_id", userId)
    .maybeSingle();
  if (error) throw error;
  return data?.is_active ? (data.role as string) : null;
}

// Either Zella Voice owner (the owner role or the partner, D-80), as the database says (owner_flag.ts); fails closed.
async function isOwner(admin: SupabaseClient, userId: string) {
  return platformOwner(admin, userId, await callerRole(admin, userId));
}

async function requireOwner(admin: SupabaseClient, userId: string) {
  if (!(await isOwner(admin, userId))) {
    throw new InputError("Only a Zella Voice owner can manage platform admins", 403);
  }
}

async function findUserByEmail(admin: SupabaseClient, email: string) {
  for (let page = 1; ; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw error;
    const users = data?.users ?? [];
    const match = users.find((u: { email?: string }) => u.email?.toLowerCase() === email);
    if (match) return match;
    if (users.length < 1000) return null;
  }
}

async function adminsList(admin: SupabaseClient, userId: string) {
  // can_approve (an approving admin, R1) arrives with sql/zella_admin_access_safety.sql; before it, the list reads without it
  let { data, error } = await admin
    .from("platform_admins")
    .select("user_id, role, is_active, can_approve, created_by, created_at")
    .order("created_at", { ascending: true });
  if (error && /can_approve/.test(error.message ?? "")) {
    const older = await admin.from("platform_admins").select("user_id, role, is_active, created_by, created_at").order("created_at", { ascending: true });
    data = (older.data ?? []).map((r) => ({ ...r, can_approve: false }));
    error = older.error;
  }
  if (error) throw error;

  const rows = data ?? [];
  const emails = await resolveUsers(admin, rows.flatMap((r) => [r.user_id, r.created_by]));

  const lastSignIn: Record<string, string | null> = {};
  await Promise.all(rows.map(async (r) => {
    const { data: u } = await admin.auth.admin.getUserById(r.user_id);
    lastSignIn[r.user_id] = u?.user?.last_sign_in_at ?? null;
  }));
  // each admin's approver status from the database's own rule; unknown (undefined) when it can't be read
  const approvers = await approverStatus(admin);

  // each admin's owner flag from the database's rule (owner_flag.ts): the owner role or the partner; fails closed
  const owners: Record<string, boolean> = {};
  await Promise.all(rows.map(async (r) => { owners[r.user_id] = r.is_active ? await platformOwner(admin, r.user_id, r.role) : false; }));
  const myRole = await callerRole(admin, userId);
  return {
    me: { userId, role: myRole, platform_owner: await platformOwner(admin, userId, myRole) },
    admins: withApprover(rows, approvers).map((r) => ({
      ...r,
      platform_owner: owners[r.user_id] === true,
      email: emails[r.user_id] ?? null,
      added_by: r.created_by ? emails[r.created_by] ?? null : null,
      last_sign_in_at: lastSignIn[r.user_id],
      isYou: r.user_id === userId,
    })),
  };
}

export async function adminInvite(admin: SupabaseClient, fields: Json, userId: string) {
  await requireOwner(admin, userId);

  const email = text(fields.email, 254).toLowerCase();
  if (!EMAIL_RE.test(email)) throw new InputError("Enter a valid email address");
  // C2: a new admin starts read only. Super admin needs a typed reason (recorded in the audit); the owner role is never
  // given by an invitation: invite them, then ask for it, and a second person approves (R1, safety.ts).
  const role = oneOf(fields.role, ADMIN_ROLES, "read_only_admin");
  if (role === "zella_owner") throw new InputError(ACCESS_REFUSALS.SECOND_PERSON_REQUIRED[0], 409);
  const reason = text(fields.reason, 300);
  if (role === "super_admin" && reason.length < 3) throw new InputError(ACCESS_REFUSALS.REASON_REQUIRED[0]);
  const canApprove = fields.canApprove === true;

  // Without the app's public address the email would point at the wrong place
  // (Supabase falls back to its Site URL, often localhost) and be useless.
  const appUrl = (Deno.env.get("ZELLA_APP_URL") ?? "").trim();
  if (!appUrl) {
    throw new InputError(
      "The app address is not set, so the invitation link would not open for the invited person. Add the ZELLA_APP_URL secret (the public address of the Zella Voice app) and try again.",
      503,
    );
  }

  // the database change for admin access first: no invitation goes out while access can't be saved (fails closed)
  if (!(await accessChangesReady(admin, userId))) {
    throw new InputError("Admin access changes need a database update that isn't applied yet. No invitation was sent and nothing was changed.", 503);
  }

  let target = await findUserByEmail(admin, email);
  let invited = false;

  // Someone invited earlier who has not accepted yet: send a fresh link.
  // (Email links work once and expire, so a resend is often needed.)
  const neverAccepted = Boolean(target && !target.last_sign_in_at);
  // Admin access goes straight to an existing account, so that account must have proved it owns the address.
  // Signing in alone is not proof: with email confirmation off, anyone can register an address and sign in.
  if (target && !neverAccepted && !target.email_confirmed_at) {
    throw new InputError(
      "An account with this email exists but its address was never confirmed, so it can't be made an admin. Ask the person to confirm their email (or reset their password from the sign in page), then invite them again.",
      409,
    );
  }

  if (!target || neverAccepted) {
    const { data, error } = await admin.auth.admin.inviteUserByEmail(email, {
      data: { platform_admin: true },
      // Same page as business owners: it sets the password, then sends admins to the dashboard.
      redirectTo: ownerWelcomeUrl(appUrl),
    });
    if (error || !data?.user) {
      if (!target) throw new InputError(error?.message ?? "The invitation email could not be sent", 502);
      throw new InputError(error?.message ?? "The invitation email could not be resent", 502);
    }
    target = data.user;
    invited = true;
  }

  const { data: existing, error: existingError } = await admin
    .from("platform_admins")
    .select("user_id, role, is_active")
    .eq("user_id", target.id)
    .maybeSingle();
  if (existingError) throw existingError;

  if (existing?.is_active) {
    // Already an admin. If they never accepted, the resend above is the whole job.
    if (invited) return { targetUserId: target.id, email, role: existing ? role : role, invited: true, reactivated: false, resent: true };
    throw new InputError("This person is already a platform admin", 409);
  }

  // the database decides and writes (sql/zella_admin_access_safety.sql): owner only, read only by default, a reason for
  // Super admin, never the owner role
  let saved: Json;
  try {
    saved = await accessSet(admin, { p_actor: userId, p_target: target.id, p_role: role, p_active: true, p_reason: reason || null,
      p_can_approve: canApprove, p_expect_role: existing ? existing.role : null, p_expect_active: existing ? existing.is_active : null });
  } catch (e) {
    // the invitation already went out: say so, never "nothing was changed"
    if (invited) throw new InputError(inviteSaveFailed(invited, e instanceof Error ? e.message : String(e)), e instanceof InputError ? e.status : 502);
    throw e;
  }

  return { targetUserId: target.id, email, role, invited, reactivated: Boolean(existing), canApprove, reason: saved.reason ?? null };
}

// What the database says when it refuses an admin access change (sql/zella_admin_access_safety.sql), in words.
export const ACCESS_REFUSALS: Record<string, [string, number]> = {
  SECOND_PERSON_REQUIRED: ["Making someone a Zella Voice owner needs a second person. Add them with another role, then use Ask to make owner.", 409],
  REASON_REQUIRED: ["Give a reason for Super admin. It goes in the audit log and is reviewed every quarter.", 400],
  STALE: ["Their access was changed by someone else just now. Reload and try again.", 409],
  LAST_OWNER: ["Zella Voice must keep at least one active owner", 409],
  OWN_ACCESS: ["You can't change your own access. Ask another Zella Voice owner.", 409],
  OWNER_CHANGE_NEEDS_REQUEST: ["Removing or changing a Zella Voice owner needs both owners. Use Ask to remove or change: the other owner confirms it. Nothing was changed.", 409],
  OWNER_REQUIRED: ["Only a Zella Voice owner can change admin access.", 403],
  INVALID_ADMIN_ROLE: ["Choose one of the listed roles.", 400],
  NOT_FOUND: ["Admin not found", 404],
};

async function accessSet(admin: SupabaseClient, args: Json): Promise<Json> {
  const { data, error } = await admin.rpc("zella_admin_access_set", args);
  if (error) {
    const message = String(error.message ?? "");
    const code = Object.keys(ACCESS_REFUSALS).find((c) => new RegExp(`(^|\\W)${c}(\\W|$)`).test(message));
    if (code) throw new InputError(ACCESS_REFUSALS[code][0], ACCESS_REFUSALS[code][1]);
    // fails closed until sql/zella_admin_access_safety.sql is applied (docs/admin/DEPLOY_ORDER.md)
    if (error.code === "PGRST202") throw new InputError("Admin access changes need a database update that isn't applied yet. Nothing was changed.", 503);
    throw error;
  }
  return (data ?? {}) as Json;
}

async function adminUpdate(admin: SupabaseClient, fields: Json, userId: string) {
  await requireOwner(admin, userId);

  const targetId = requireId(fields.userId, "admin");
  if (targetId.toLowerCase() === userId.toLowerCase()) {
    throw new InputError("You can't change your own access. Ask another Zella Voice owner.", 409);
  }

  const { data: current, error: currentError } = await admin
    .from("platform_admins")
    .select("role, is_active, can_approve")
    .eq("user_id", targetId)
    .maybeSingle();
  if (currentError) throw currentError;
  if (!current) throw new InputError("Admin not found", 404);
  const reason = text(fields.reason, 300);
  const canApprove = typeof fields.canApprove === "boolean" ? fields.canApprove : null;

  const role = fields.role === undefined ? current.role : oneOf(fields.role, ADMIN_ROLES, current.role);
  const isActive = typeof fields.isActive === "boolean" ? fields.isActive : current.is_active;

  // Removing or demoting either owner is a request the other owner confirms (OWNER_CHANGE_NEEDS_REQUEST), and Zella Voice
  // always keeps an owner (LAST_OWNER): both are the database's rules (sql/zella_partner_equal_owner.sql), not this file's.

  // Only from the state read above: if another owner changed this admin meanwhile, nothing is saved, so the sessions
  // below are ended for the change that actually committed, never for one that didn't.
  // The database writes it (sql/zella_admin_access_safety.sql): owner only, a reason for Super admin, never the owner
  // role (that is a request a second person approves), and STALE if another owner changed this admin meanwhile, so the
  // sessions below are ended for the change that actually committed, never for one that didn't. The last owner rule is
  // the database's too (sql/zella_admin_sessions.sql), also when two owners remove each other at once.
  const saved = await accessSet(admin, { p_actor: userId, p_target: targetId, p_role: role, p_active: isActive, p_reason: reason || null,
    p_can_approve: canApprove, p_expect_role: current.role, p_expect_active: current.is_active });

  // ACC-18: a removed admin, or one given another role, is signed out on every device.
  const sessions = await endSessionsAfterChange(admin, targetId, current, { role, is_active: isActive });

  return {
    targetUserId: targetId,
    before: { role: current.role, is_active: current.is_active, can_approve: current.can_approve ?? false },
    after: { role, is_active: isActive, can_approve: Boolean((saved.after as Json | undefined)?.can_approve) },
    reason: saved.reason ?? null,
    ...sessions,
  };
}

// ACC-18: signs an admin out on every device again, for when ending their sessions failed after an access change was
// saved (admin_update's sessionsWarning). Owners only, never their own account; audited.
async function adminEndSessions(admin: SupabaseClient, fields: Json, userId: string) {
  await requireOwner(admin, userId);
  const targetId = requireId(fields.userId, "admin");
  if (targetId.toLowerCase() === userId.toLowerCase()) throw new InputError("Use Sign out other devices in your own account security instead.", 409);
  const { data: target, error } = await admin.from("platform_admins").select("user_id").eq("user_id", targetId).maybeSingle();
  if (error) throw error;
  if (!target) throw new InputError("Admin not found", 404);
  const { data, error: endError } = await admin.rpc("zella_end_user_sessions", { p_user_id: targetId });
  if (endError || typeof data !== "number") {
    console.error("Ending an admin's sessions failed", endError?.message ?? data);
    throw new InputError("Their devices could not be signed out. Try again in a moment.", 503);
  }
  return { targetUserId: targetId, sessionsEnded: data };
}

// ---------------------------------------------------------------------------
// Integrations across businesses
// ---------------------------------------------------------------------------

async function integrationsOverview(admin: SupabaseClient) {
  const [integrationsResult, businessesResult] = await Promise.all([
    admin.from("integrations")
      .select("id, business_id, provider, integration_type, status, account_email, error_message, last_synced_at, updated_at")
      .order("updated_at", { ascending: false }),
    admin.from("businesses").select("id, name, onboarding_status, setup_data").order("name"),
  ]);
  const queryError = integrationsResult.error ?? businessesResult.error;
  if (queryError) throw queryError;

  const integrations = integrationsResult.data ?? [];
  const businesses = businessesResult.data ?? [];
  const nameById = new Map(businesses.map((b) => [b.id, b.name]));
  // Connected means the shared definition (zella_business_connections): numbers, Vapi link, calendars, lead sources.
  const [connections, counts] = await Promise.all([connectionsFor(admin, businesses.map((b) => b.id)), connectionCounts(admin)]);

  // Compare what each client asked for in setup with what's actually connected.
  const requests = businesses.map((b) => {
    const choices = obj(obj(b.setup_data).integrations);
    const phone = obj(choices.phone);
    const leads = obj(choices.lead_sources);
    const link = connections?.get(b.id) ?? null;
    return {
      businessId: b.id,
      businessName: b.name,
      stage: b.onboarding_status,
      setupDone: Boolean(choices.phone),
      phone: { wanted: phone.mode ? String(phone.mode) : null, connected: link?.phone ?? false },
      voice: { wanted: Boolean(choices.phone), connected: link?.vapi_linked ?? false, answering: link?.answering ?? false },
      calendar: {
        wanted: choices.calendar && choices.calendar !== "none" ? String(choices.calendar) : null,
        connected: link?.calendar ?? false,
      },
      // There is no mailbox connection table, so email is never called connected or not connected.
      email: {
        wanted: choices.email && choices.email !== "none" ? String(choices.email) : null,
        connected: null,
        tracked: false,
      },
      leads: {
        wanted: Object.entries(leads).filter(([, on]) => on === true).map(([k]) => k),
        connected: link?.lead_sources ?? [],
      },
      live: link?.live ?? false,
      problems: link?.problems ?? 0,
    };
  });

  const byProvider = new Map<string, { provider: string; active: number; problems: number }>();
  for (const i of integrations) {
    const key = i.provider?.toLowerCase() || "unknown";
    const row = byProvider.get(key) ?? { provider: i.provider || "Unknown", active: 0, problems: 0 };
    if (i.status === "active") row.active++;
    if (i.status === "error" || i.status === "disconnected") row.problems++;
    byProvider.set(key, row);
  }

  return {
    connections: integrations.map((i) => ({ ...i, business_name: nameById.get(i.business_id) ?? "Unknown business" })),
    providers: [...byProvider.values()],
    requests,
    connectionsAvailable: connections !== null,
    counts,
  };
}

// ---------------------------------------------------------------------------
// Support tickets
// ---------------------------------------------------------------------------

const TICKET_STATUSES = ["open", "in_progress", "resolved", "closed"] as const;
const TICKET_PRIORITIES = ["low", "normal", "high", "urgent"] as const;

// tickets_list's filters, checked: status, one business, and one ticket (the business page's ticket panel reads only its
// own ticket, never all of a business's; CodeAnt on #816)
export function ticketListFilters(fields: Json): [string, string][] {
  const out: [string, string][] = [];
  const status = text(fields.status, 20);
  if (status) out.push(["status", oneOf(status, TICKET_STATUSES, "open")]);
  const businessId = text(fields.businessId, 64);
  if (businessId) out.push(["business_id", requireId(businessId, "business")]);
  const ticketId = text(fields.ticketId, 64);
  if (ticketId) out.push(["id", requireId(ticketId, "ticket")]);
  return out;
}

async function ticketsList(admin: SupabaseClient, fields: Json = {}) {
  const filters = ticketListFilters(fields);
  // OPS-27: filtered on the server (status, business); OPS-25: first_response_at once sql/zella_support_replies.sql is
  // applied (before that the column is missing and the list reads as before).
  const cols = "id, business_id, subject, description, category, priority, status, assigned_to, created_by, metadata, created_at, updated_at, resolved_at";
  const listQuery = (withFirst: boolean) => {
    let q = admin.from("support_tickets").select(withFirst ? `${cols}, first_response_at` : cols).order("created_at", { ascending: false }).limit(500);
    for (const [column, value] of filters) q = q.eq(column, value);
    return q;
  };
  let ticketsResult = await listQuery(true);
  let withFirstResponse = true;
  if (ticketsResult.error && /first_response_at/.test(ticketsResult.error.message ?? "")) { ticketsResult = await listQuery(false); withFirstResponse = false; }
  const [businessesResult, adminsResult, hoursResult, grantsResult] = await Promise.all([
    admin.from("businesses").select("id, name").order("name"),
    admin.from("platform_admins").select("user_id, role").eq("is_active", true),
    admin.from("platform_settings").select("value").eq("key", "support_business_hours").maybeSingle(),
    admin.from("platform_role_permissions").select("role").eq("permission", "support.manage"),
  ]);
  // a failed read of the hours or of the role grants is an error, never "the default hours" or "nobody can be assigned"
  const queryError = ticketsResult.error ?? businessesResult.error ?? adminsResult.error ?? hoursResult.error ?? grantsResult.error;
  if (queryError) throw queryError;

  const hours = supportHours(hoursResult.data?.value);
  // one moment for every ticket's age: the overdue scan and the ages returned agree, however long the reads take
  const nowIso = new Date().toISOString();
  // deno-lint-ignore no-explicit-any
  let tickets = (ticketsResult.data ?? []) as any[];
  let overdueMessages: (Map<string, TicketMessage[]> & { available: boolean }) | null = null;
  // Overdue: the tickets still waiting for a first reply are read 1000 at a time, newest first, and judged from their
  // times alone as each page arrives; only overdue ones are kept, and reading stops at the newest 500 of them (a ticket
  // that isn't overdue never hides an older one that is). Only those 500 have their conversations read.
  if (fields.overdue === true && withFirstResponse) {
    // A ticket answered between the ticket read and the replies read is no longer waiting: it is dropped and the scan
    // goes on from the last ticket read, until 500 still qualify or there are no more.
    const picked: typeof tickets = [];
    const found = Object.assign(new Map<string, TicketMessage[]>(), { available: true });
    let cursor: { created_at: string; id: string } | null = null;
    do {
      const batch = await waitingTickets(admin, fields, `${cols}, first_response_at`, (t) => ticketTiming(t, hours, nowIso).overdue === true, 500 - picked.length, cursor);
      const replies = await ticketMessages(admin, batch.rows.map((t) => t.id));
      if (!replies.available) found.available = false;
      for (const t of batch.rows) {
        const list = replies.get(t.id) ?? [];
        if (list.some((m) => m.author_side === "zella")) continue;
        picked.push(t);
        if (list.length) found.set(t.id, list);
      }
      cursor = batch.next;
    } while (picked.length < 500 && cursor);
    tickets = picked;
    overdueMessages = found;
  }
  const messages = overdueMessages ?? await ticketMessages(admin, tickets.map((t) => t.id));
  // The time of the first reply comes from the replies read above when the ticket row was read just before one was
  // added, so a ticket never shows a reply next to "No reply yet".
  for (const t of tickets) {
    if (t.first_response_at || !withFirstResponse) continue;
    const firstZella = (messages.get(t.id) ?? []).find((m) => m.author_side === "zella");
    if (firstZella) t.first_response_at = firstZella.created_at;
  }
  // without first_response_at (sql/zella_support_replies.sql not applied) a ticket's first reply and lateness are
  // unknown: null, never "no reply" or "overdue"
  // the overdue list keeps the moment it was chosen at; any other list takes its ages now, after the replies were
  // read, so an age is never shorter than a first reply time read with it
  const ageAt = fields.overdue === true ? nowIso : new Date().toISOString();
  const timing = new Map(tickets.map((t) => [t.id, withFirstResponse ? ticketTiming(t, hours, ageAt) : { ...ticketTiming(t, hours, ageAt), firstResponseHours: null, overdue: null }]));
  if (fields.overdue === true) tickets = tickets.filter((t) => timing.get(t.id)?.overdue === true);
  // only people who may work tickets can be assigned one (OPS-27)
  const supportRoles = new Set(["zella_owner", "super_admin", ...(grantsResult.data ?? []).map((g) => g.role)]);
  // either Zella Voice owner may work tickets, the partner too whatever their role (D-80, owner_flag.ts)
  const adminRows = (adminsResult.data ?? []) as { user_id: string; role: string }[];
  const ownerRows = await Promise.all(adminRows.map((a) => supportRoles.has(a.role) ? Promise.resolve(false) : platformOwner(admin, a.user_id, a.role)));
  const adminIds = adminRows.filter((a, i) => supportRoles.has(a.role) || ownerRows[i]).map((a) => a.user_id);
  // Internal notes live in support_ticket_notes, which only the server can read (OPS-06). Before that table exists
  // (sql/zella_support_notes.sql not applied yet) they are still read from metadata, as before.
  const notesByTicket = await ticketNotes(admin, tickets);
  const noteAuthors = [...notesByTicket.values()].flat().map((n) => n.author_id ?? "");
  const emails = await resolveUsers(admin, [
    ...adminIds,
    ...tickets.flatMap((t) => [t.assigned_to, t.created_by]),
    ...noteAuthors,
    ...[...messages.values()].flat().map((m) => m.author_id ?? ""),
  ]);
  const nameById = new Map((businessesResult.data ?? []).map((b) => [b.id, b.name]));

  return {
    tickets: tickets.map((t) => ({
      ...t,
      business_name: nameById.get(t.business_id) ?? "Unknown business",
      assignee: t.assigned_to ? emails[t.assigned_to] ?? null : null,
      creator: t.created_by ? emails[t.created_by] ?? null : null,
      metadata: (() => { const m = { ...obj(t.metadata) }; delete m.notes; return m; })(),
      notes: (notesByTicket.get(t.id) ?? []).map((n) => ({
        text: n.body,
        created_at: n.created_at,
        author: n.author_id ? emails[n.author_id] ?? null : null,
      })),
      // what the business sees (OPS-25), never the internal notes above
      messages: (messages.get(t.id) ?? []).map((m) => ({
        text: m.body, created_at: m.created_at, side: m.author_side,
        author: m.author_side === "zella" ? (m.author_id ? emails[m.author_id] ?? "Zella Voice" : "Zella Voice") : null,
      })),
      ...timing.get(t.id),
    })),
    supportHours: hours,
    // false before sql/zella_support_replies.sql: the page says conversations aren't available instead of "No replies yet"
    conversations: messages.available,
    businesses: businessesResult.data ?? [],
    // an email or plain words, never a user id on screen
    assignees: adminIds.map((id) => ({ id, email: emails[id] ?? null, name: assigneeName(emails[id]) })),
  };
}

// The tickets still waiting for their first reply (not resolved or closed) that `keep` accepts, with the list's status
// and business filters, newest first, read 1000 at a time after a (created_at, id) cursor (from `start`), up to `max`
// of them. `next` is the cursor after the last ticket read, or null when there are no more.
// deno-lint-ignore no-explicit-any
async function waitingTickets(admin: SupabaseClient, fields: Json, columns: string, keep: (t: any) => boolean, max: number,
  start: { created_at: string; id: string } | null = null) {
  // deno-lint-ignore no-explicit-any
  const rows: any[] = [];
  let after = start;
  for (;;) {
    let q = admin.from("support_tickets").select(columns).is("first_response_at", null).not("status", "in", "(resolved,closed)")
      .order("created_at", { ascending: false }).order("id", { ascending: false }).limit(1000);
    const status = text(fields.status, 20);
    if (status) q = q.eq("status", oneOf(status, TICKET_STATUSES, "open"));
    const businessId = text(fields.businessId, 64);
    if (businessId) q = q.eq("business_id", requireId(businessId, "business"));
    if (after) q = q.or(`created_at.lt."${after.created_at}",and(created_at.eq."${after.created_at}",id.lt.${after.id})`);
    const { data, error } = await q;
    if (error) throw error;
    // deno-lint-ignore no-explicit-any
    const page = (data ?? []) as any[];
    for (const [n, t] of page.entries()) {
      if (keep(t)) rows.push(t);
      if (rows.length >= max) return { rows, next: n < page.length - 1 || page.length === 1000 ? { created_at: t.created_at, id: t.id } : null };
    }
    if (page.length < 1000) return { rows, next: null };
    after = { created_at: page[page.length - 1].created_at, id: page[page.length - 1].id };
  }
}

type TicketNote = { body: string; author_id: string | null; created_at: string };
type TicketMessage = { body: string; author_id: string | null; author_side: string; created_at: string };

// Replies the business sees (support_ticket_messages, sql/zella_support_replies.sql); none before it is applied.
// Every message, read 1000 at a time after a (created_at, id) cursor, so no conversation is cut off.
async function ticketMessages(admin: SupabaseClient, ids: string[]) {
  const out = Object.assign(new Map<string, TicketMessage[]>(), { available: true });
  for (let i = 0; i < ids.length; i += 200) {
    let after: { created_at: string; id: string } | null = null;
    for (;;) {
      let q = admin.from("support_ticket_messages").select("id, ticket_id, body, author_id, author_side, created_at")
        .in("ticket_id", ids.slice(i, i + 200)).order("created_at", { ascending: true }).order("id", { ascending: true }).limit(1000);
      if (after) q = q.or(`created_at.gt."${after.created_at}",and(created_at.eq."${after.created_at}",id.gt.${after.id})`);
      const { data, error } = await q;
      if (error) { if (missingTable(error)) { out.available = false; return out; } throw error; }
      const page = data ?? [];
      for (const m of page) {
        const list = out.get(m.ticket_id);
        if (list) list.push(m); else out.set(m.ticket_id, [m]);
      }
      if (page.length < 1000) break;
      after = { created_at: page[page.length - 1].created_at, id: page[page.length - 1].id };
    }
  }
  return out;
}
const missingTable = (e: { code?: string } | null) => e?.code === "42P01" || e?.code === "PGRST205";

async function ticketNotes(admin: SupabaseClient, tickets: { id: string; metadata: unknown }[]) {
  const out = new Map<string, TicketNote[]>();
  const ids = tickets.map((t) => t.id);
  if (!ids.length) return out;
  // read in pages of 1000 after a (created_at, id) cursor, so the API's row cap can't cut notes off and a note saved
  // while reading can't make a page repeat or skip one; 200 tickets at a time, so the request address stays short
  const pageSize = 1000;
  for (let i = 0; i < ids.length; i += 200) {
    const chunk = ids.slice(i, i + 200);
    let after: { created_at: string; id: string } | null = null;
    for (;;) {
      let query = admin.from("support_ticket_notes").select("id, ticket_id, body, author_id, created_at").in("ticket_id", chunk);
      if (after) query = query.or(`created_at.gt.${after.created_at},and(created_at.eq.${after.created_at},id.gt.${after.id})`);
      const { data, error } = await query.order("created_at", { ascending: true }).order("id", { ascending: true }).limit(pageSize);
      if (error) {
        if (!missingTable(error)) throw error;
        return notesFromMetadata(tickets);   // before sql/zella_support_notes.sql: still read from metadata
      }
      for (const n of data ?? []) {
        const notes = out.get(n.ticket_id) ?? [];
        notes.push({ body: n.body, author_id: n.author_id, created_at: n.created_at });
        out.set(n.ticket_id, notes);
      }
      if ((data ?? []).length < pageSize) break;
      const last = data![data!.length - 1];
      after = { created_at: last.created_at, id: last.id };
    }
  }
  return out;
}
function notesFromMetadata(tickets: { id: string; metadata: unknown }[]) {
  const out = new Map<string, TicketNote[]>();
  for (const t of tickets) {
    out.set(t.id, (Array.isArray(obj(t.metadata).notes) ? (obj(t.metadata).notes as unknown[]) : []).map((x) => {
      const n = obj(x);
      return { body: text(n.text, 4000), author_id: text(n.author_id, 64) || null, created_at: text(n.created_at, 40) };
    }));
  }
  return out;
}

async function ticketCreate(admin: SupabaseClient, fields: Json, userId: string) {
  const businessId = requireId(fields.businessId);
  const subject = text(fields.subject, 200);
  if (!subject) throw new InputError("Enter a subject");
  // a listed key only, refused with words before the database's check would (sql/zella_support_ticket_categories.sql)
  const picked = ticketCategory(fields.category);
  if ("refusal" in picked) throw new InputError(picked.refusal);
  const category = picked.key;
  await getBusiness(admin, businessId);

  const { data, error } = await admin
    .from("support_tickets")
    .insert({
      business_id: businessId,
      subject,
      description: text(fields.description, 5000) || null,
      category,
      priority: oneOf(fields.priority, TICKET_PRIORITIES, "normal"),
      status: "open",
      created_by: userId,
    })
    .select("id")
    .single();
  if (error) throw error;

  return { ticketId: data.id, businessId, subject };
}

async function ticketUpdate(admin: SupabaseClient, fields: Json, userId: string) {
  const ticketId = requireId(fields.ticketId, "ticket");

  const { data: ticket, error: ticketError } = await admin
    .from("support_tickets")
    .select("id, business_id, status, priority, category, assigned_to, metadata")
    .eq("id", ticketId)
    .maybeSingle();
  if (ticketError) throw ticketError;
  if (!ticket) throw new InputError("Ticket not found", 404);

  const now = new Date().toISOString();
  const update: Json = { updated_at: now };
  const changes: Json = {};

  if (fields.status !== undefined) {
    const status = oneOf(fields.status, TICKET_STATUSES, ticket.status);
    if (status !== ticket.status) {
      update.status = status;
      update.resolved_at = ["resolved", "closed"].includes(status) ? now : null;
      changes.status = { from: ticket.status, to: status };
    }
  }

  if (fields.priority !== undefined) {
    const priority = oneOf(fields.priority, TICKET_PRIORITIES, ticket.priority);
    if (priority !== ticket.priority) {
      update.priority = priority;
      changes.priority = { from: ticket.priority, to: priority };
    }
  }

  if (fields.category !== undefined) {
    const picked = ticketCategory(fields.category);
    if ("refusal" in picked) throw new InputError(picked.refusal);
    if (picked.key !== ticket.category) {
      update.category = picked.key;
      changes.category = { from: ticket.category, to: picked.key };
    }
  }

  if (fields.assignedTo !== undefined) {
    const assignee = text(fields.assignedTo, 64) || null;
    if (assignee) {
      requireId(assignee, "assignee");
      // the same rule as the picker in tickets_list: an active admin whose role may work tickets (OPS-27)
      const { data: target, error } = await admin
        .from("platform_admins").select("user_id, role").eq("user_id", assignee).eq("is_active", true).maybeSingle();
      if (error) throw error;
      if (!target) throw new InputError("Tickets can only be assigned to active platform admins");
      if (!["zella_owner", "super_admin"].includes(target.role) && !(await platformOwner(admin, target.user_id, target.role))) {
        const { data: grant, error: grantError } = await admin.from("platform_role_permissions").select("role")
          .eq("role", target.role).eq("permission", "support.manage").maybeSingle();
        if (grantError) throw grantError;
        if (!grant) throw new InputError("Tickets can only be assigned to admins whose role can work support tickets");
      }
    }
    if (assignee !== ticket.assigned_to) {
      update.assigned_to = assignee;
      changes.assigned_to = { from: ticket.assigned_to, to: assignee };
    }
  }

  // a reply over the limit is refused, never cut short: the page would clear a draft that wasn't sent in full
  if (typeof fields.reply === "string" && fields.reply.trim().length > 4000) throw new InputError("A reply can be at most 4,000 characters.");
  const reply = text(fields.reply, 4000);

  const note = text(fields.note, 4000);
  if (note) {
    // its own row, so no note is ever dropped or overwritten by another admin saving at the same time (OPS-26)
    const { error: noteError } = await admin.from("support_ticket_notes").insert({ ticket_id: ticketId, author_id: userId, body: note });
    if (noteError && !missingTable(noteError)) throw noteError;
    if (noteError) {
      // sql/zella_support_notes.sql not applied yet: the old place, keeping every earlier note
      const metadata = obj(ticket.metadata);
      const earlier = Array.isArray(metadata.notes) ? metadata.notes : [];
      update.metadata = { ...metadata, notes: [...earlier, { text: note, author_id: userId, created_at: now }] };
    }
    changes.note_added = true;
  }

  if (Object.keys(changes).length === 0 && !reply) return { ticketId, businessId: ticket.business_id, changes };

  // The ticket's own changes (status, priority, assignee, a note) are saved first, and only when there are any: a reply
  // alone needs no write here...
  if (Object.keys(changes).length > 0) {
    const { error } = await admin.from("support_tickets").update(update).eq("id", ticketId);
    if (error) throw error;
  }

  // ...and the reply the business sees goes last (OPS-25; first_response_at and the opener's notice are set in the
  // database), so nothing after it can fail and leave a published reply unaudited or tempt a resend. If the reply
  // fails after other changes were saved, those changes are returned (and audited) with replyFailed, so the page
  // says exactly what was saved and only the reply is sent again.
  if (reply) {
    const { error: replyError } = await admin.rpc("zella_admin_ticket_reply", { p_ticket: ticketId, p_author: userId, p_body: reply });
    if (replyError) {
      const why = /zella_admin_ticket_reply|does not exist|PGRST202/i.test(replyError.message ?? "")
        ? "Replies to the business aren't switched on yet. Ask the Zella Voice team to finish the support update." : "The reply could not be sent. Try again.";
      if (Object.keys(changes).length === 0) throw new InputError(why, /switched on yet/.test(why) ? 503 : 500);
      console.error("Ticket reply failed after other changes were saved", replyError.message);
      return { ticketId, businessId: ticket.business_id, changes, replyFailed: why };
    }
    changes.reply_added = true;
  }

  return { ticketId, businessId: ticket.business_id, changes };
}

// ---------------------------------------------------------------------------
// Plans & subscriptions. Prices are never sent to the browser: pricing
// has not been decided, and plan configuration must not show amounts.
// ---------------------------------------------------------------------------

function withoutPricing(row: Json) {
  return Object.fromEntries(
    Object.entries(row).filter(([key]) => !/price|amount|fee|cost/i.test(key)),
  );
}

async function plansList(admin: SupabaseClient) {
  const [plansResult, subscriptionsResult, businessesResult] = await Promise.all([
    admin.from("plans")
      .select("id, name, slug, description, is_active, features, limits, price_monthly, price_yearly, currency, created_at, updated_at")
      .order("created_at", { ascending: true }),
    admin.from("subscriptions").select("*"),
    admin.from("businesses").select("id, name"),
  ]);
  const queryError = plansResult.error ?? subscriptionsResult.error ?? businessesResult.error;
  if (queryError) throw queryError;

  const plans = plansResult.data ?? [];
  const planName = new Map(plans.map((p) => [p.id, p.name]));
  const businessName = new Map((businessesResult.data ?? []).map((b) => [b.id, b.name]));
  const subscriptions = subscriptionsResult.data ?? [];

  return {
    plans: plans.map((p) => ({
      ...p,
      subscriptions: subscriptions.filter((s) => s.plan_id === p.id).length,
    })),
    subscriptions: subscriptions.map((s) => ({
      ...withoutPricing(s),
      business_name: businessName.get(s.business_id) ?? "Unknown business",
      plan_name: planName.get(s.plan_id) ?? "Unknown plan",
    })),
  };
}

async function planSave(admin: SupabaseClient, fields: Json) {
  const name = text(fields.name, 80);
  if (!name) throw new InputError("Enter a plan name");
  const values = {
    name,
    description: text(fields.description, 500) || null,
    is_active: bool(fields.isActive, true),
    updated_at: new Date().toISOString(),
  };

  const id = text(fields.planId, 64);
  if (id) {
    requireId(id, "plan");
    const { data: before, error: beforeError } = await admin
      .from("plans").select("name, description, is_active").eq("id", id).maybeSingle();
    if (beforeError) throw beforeError;
    if (!before) throw new InputError("Plan not found", 404);

    const { error } = await admin.from("plans").update(values).eq("id", id);
    if (error) throw error;
    return { planId: id, created: false, before, after: { name, description: values.description, is_active: values.is_active } };
  }

  const { data: existing, error: existingError } = await admin.from("plans").select("name, slug");
  if (existingError) throw existingError;
  if ((existing ?? []).some((p) => p.name.trim().toLowerCase() === name.toLowerCase())) {
    throw new InputError("A plan with this name already exists", 409);
  }

  // Price columns are left at their database defaults until pricing is decided.
  const { data, error } = await admin
    .from("plans")
    .insert({
      ...values,
      slug: uniqueSlug(slugify(name), new Set<string>((existing ?? []).map((p: { slug: string }) => p.slug))),
    })
    .select("id")
    .single();
  if (error) throw error;

  return { planId: data.id, created: true, before: null, after: { name, description: values.description, is_active: values.is_active } };
}

// ---------------------------------------------------------------------------
// Platform operations & settings
// ---------------------------------------------------------------------------

async function platformStatus(admin: SupabaseClient, userId: string) {
  const dayAgo = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
  const head = { count: "exact" as const, head: true };

  const checks = await Promise.all([
    admin.from("businesses").select("id", head),
    admin.from("businesses").select("id", head).eq("onboarding_status", "failed"),
    admin.from("business_invitations").select("id", head).eq("status", "failed"),
    // Connections that need attention, from the shared definition; the integrations table alone until it is applied.
    (async () => {
      const c = await connectionCounts(admin);
      if (c) return { count: c.problems, error: null };
      const r = await admin.from("integrations").select("id", head).in("status", ["error", "disconnected"]);
      return { count: r.count, error: r.error };
    })(),
    admin.from("support_tickets").select("id", head).eq("priority", "urgent").in("status", ["open", "in_progress"]),
    admin.from("audit_logs").select("id", head).gte("created_at", dayAgo),
    admin.from("calls").select("id", head).gte("created_at", dayAgo),
    admin.from("industries").select("id", head).eq("is_active", true),
  ]);

  const failed = checks.find((c) => c.error);
  if (failed?.error) throw failed.error;
  const [businesses, failedSetups, failedInvites, brokenIntegrations, urgentTickets, auditDay, callsDay, industries] =
    checks.map((c) => c.count ?? 0);

  const { data: me } = await admin.auth.admin.getUserById(userId);
  const has = (name: string) => Boolean(Deno.env.get(name));

  return {
    me: {
      email: me?.user?.email ?? null,
      role: await callerRole(admin, userId),
      lastSignInAt: me?.user?.last_sign_in_at ?? null,
    },
    // Only whether each value is set. Secret values never leave the server.
    // (the list, with the calendar app and email keys, is SERVER_SECRETS in ops.ts)
    configuration: serverConfiguration(has),
    appUrl: Deno.env.get("ZELLA_APP_URL") ?? null,
    health: {
      businesses, failedSetups, failedInvites, brokenIntegrations, urgentTickets,
      auditLast24h: auditDay, callsLast24h: callsDay, activeIndustries: industries,
    },
    checkedAt: new Date().toISOString(),
  };
}

// ---------------------------------------------------------------------------
// Modules across industries
// ---------------------------------------------------------------------------

async function modulesOverview(admin: SupabaseClient) {
  const [modulesResult, industriesResult, enabledResult] = await Promise.all([
    admin.from("industry_modules").select("id, industry_id, name, slug, description, is_active"),
    admin.from("industries").select("id, name, is_active"),
    admin.from("business_modules").select("module_id, business_id").eq("enabled", true),
  ]);
  const queryError = modulesResult.error ?? industriesResult.error ?? enabledResult.error;
  if (queryError) throw queryError;

  const industryName = new Map((industriesResult.data ?? []).map((i) => [i.id, i.name]));
  const businessesByModule = new Map<string, Set<string>>();
  for (const row of enabledResult.data ?? []) {
    const set = businessesByModule.get(row.module_id) ?? new Set<string>();
    set.add(row.business_id);
    businessesByModule.set(row.module_id, set);
  }

  // Group the same module (by slug) across industries.
  const groups = new Map<string, {
    slug: string; name: string; description: string | null;
    offeredIn: string[]; hiddenIn: string[]; businesses: Set<string>;
  }>();
  for (const m of modulesResult.data ?? []) {
    const group = groups.get(m.slug) ?? {
      slug: m.slug, name: m.name, description: m.description,
      offeredIn: [], hiddenIn: [], businesses: new Set<string>(),
    };
    const industry = String(industryName.get(m.industry_id) ?? "Unknown industry");
    (m.is_active ? group.offeredIn : group.hiddenIn).push(industry);
    if (!group.description && m.description) group.description = m.description;
    for (const b of businessesByModule.get(m.id) ?? []) group.businesses.add(b);
    groups.set(m.slug, group);
  }

  return {
    modules: [...groups.values()]
      .map((g) => ({
        slug: g.slug,
        name: g.name,
        description: g.description,
        offeredIn: g.offeredIn.sort(),
        hiddenIn: g.hiddenIn.sort(),
        businesses: g.businesses.size,
        requires: MODULE_DEPENDENCIES[g.slug] ?? [],
      }))
      .sort((a, b) => a.name.localeCompare(b.name)),
    industries: (industriesResult.data ?? []).filter((i) => i.is_active).length,
  };
}

// ---------------------------------------------------------------------------
// Business lifecycle: suspend, reactivate, cancel at month end
// ---------------------------------------------------------------------------

const LIFECYCLE_ERRORS: Record<string, [string, number]> = {
  BUSINESS_NOT_FOUND: ["Business not found", 404],
  BUSINESS_CANCELLED: ["This business has been cancelled", 409],
  ALREADY_SUSPENDED: ["This business is already suspended", 409],
  NOT_SUSPENDED: ["This business isn't suspended", 409],
  // sql/zella_fallback_number_required.sql (#681): a live business is restored only with a valid fallback number
  FALLBACK_NUMBER_REQUIRED: ["This business needs a valid fallback number before it can be reactivated. Set one on its Phone tab, then reactivate.", 409],
};
// refusals whose stable code goes back with the words (DB-12), so the screen can point at what to fix
const LIFECYCLE_CODES = new Set(["FALLBACK_NUMBER_REQUIRED"]);

export function lifecycleError(error: { message?: string }) {
  for (const [code, [message, status]] of Object.entries(LIFECYCLE_ERRORS)) {
    if (error.message?.includes(code)) {
      const e = new InputError(message, status);
      if (LIFECYCLE_CODES.has(code)) Object.assign(e, { code });
      return e;
    }
  }
  return error;
}

// Carries out cancellations whose date has passed. Never blocks the page.
async function processCancellations(admin: SupabaseClient) {
  const { error } = await admin.rpc("zella_process_cancellations");
  if (error) console.error("Cancellation processing failed", error);
}

// The same day next month as the anchor (clamped to short months),
// i.e. when the business's current month is over.
function nextMonthlyBoundary(anchorIso: string, now = new Date()) {
  const anchor = new Date(anchorIso);
  const day = anchor.getUTCDate();
  const build = (year: number, month: number) => {
    const lastDay = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    return new Date(Date.UTC(year, month, Math.min(day, lastDay), anchor.getUTCHours(), anchor.getUTCMinutes()));
  };
  let year = now.getUTCFullYear();
  let month = now.getUTCMonth();
  let candidate = build(year, month);
  if (candidate <= now) {
    month += 1;
    if (month > 11) {
      month = 0;
      year += 1;
    }
    candidate = build(year, month);
  }
  return candidate;
}

// --- Signed "continue my plan" links and n8n events -------------------------

function base64Url(bytes: Uint8Array) {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function hmacSign(secret: string, data: string) {
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(data));
  return base64Url(new Uint8Array(signature));
}

// The link is only valid for this business and this exact cancellation date.
async function continuePlanUrl(businessId: string, cancelAt: string) {
  const secret = Deno.env.get("ZELLA_LINK_SECRET");
  const appUrl = Deno.env.get("ZELLA_APP_URL");
  if (!secret || !appUrl) return null;
  const payload = base64Url(new TextEncoder().encode(JSON.stringify({ b: businessId, c: cancelAt })));
  const token = `${payload}.${await hmacSign(secret, payload)}`;
  return `${appUrl.replace(/\/+$/, "")}/continue-plan?token=${encodeURIComponent(token)}`;
}

// Sends an event to n8n, which sends the emails. Never throws: a failed email
// must not undo the admin's action, but the result is reported back.
// The payload holds the owner's email, so it is only sent with the shared secret: without N8N_WEBHOOK_SECRET nothing
// is sent (fails closed) and the event is reported as not sent.
export async function sendToN8n(event: string, payload: Json) {
  const url = Deno.env.get("N8N_WEBHOOK_URL");
  if (!url) return { sent: false, reason: "Email sending isn't switched on yet." };

  const secret = Deno.env.get("N8N_WEBHOOK_SECRET");
  if (!secret) {
    console.warn("n8n event not sent: N8N_WEBHOOK_SECRET is not set");
    return { sent: false, reason: "Email sending isn't fully set up yet." };
  }
  // the secret travels in a header, so only over https (an http address would send it unencrypted)
  let https = false;
  try { https = new URL(url).protocol === "https:"; } catch { /* not a URL */ }
  if (!https) {
    console.warn("n8n event not sent: N8N_WEBHOOK_URL is not an https address");
    return { sent: false, reason: "Email sending isn't fully set up yet." };
  }
  try {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${secret}`,
      },
      body: JSON.stringify({ event, sent_at: new Date().toISOString(), ...payload }),
      signal: AbortSignal.timeout(8000),
    });
    return response.ok
      ? { sent: true, reason: null }
      : { sent: false, reason: "The email service didn't accept it." };
  } catch (error) {
    console.error("n8n event failed", event, errorTag(error));   // the event name is a fixed string; never the payload
    return { sent: false, reason: "The email service couldn't be reached." };
  }
}

async function ownerContact(admin: SupabaseClient, businessId: string) {
  const { data, error } = await latestOwnerInvitation(admin, businessId, "email, owner_name, status");
  if (error) throw error;
  return data ? { email: data.email, name: data.owner_name } : null;
}

async function businessSuspend(admin: SupabaseClient, fields: Json) {
  const businessId = requireId(fields.businessId);
  const reason = text(fields.reason, 500);
  const before = lifecycleOf(await getBusiness(admin, businessId));
  const { error } = await admin.rpc("zella_suspend_business", { p_business_id: businessId, p_reason: reason });
  if (error) throw lifecycleError(error);
  return withBefore({ businessId, reason, after: lifecycleOf(await getBusiness(admin, businessId)) }, before);
}

async function businessReactivate(admin: SupabaseClient, fields: Json) {
  const businessId = requireId(fields.businessId);
  const before = lifecycleOf(await getBusiness(admin, businessId));
  const { error } = await admin.rpc("zella_reactivate_business", { p_business_id: businessId });
  if (error) throw lifecycleError(error);
  return withBefore({ businessId, after: lifecycleOf(await getBusiness(admin, businessId)) }, before);
}

async function businessCancel(admin: SupabaseClient, fields: Json) {
  const businessId = requireId(fields.businessId);
  const reason = text(fields.reason, 500);
  const business = await getBusiness(admin, businessId);

  if (business.cancelled_at) throw new InputError("This business has already been cancelled", 409);
  if (business.cancel_at) throw new InputError("A cancellation is already scheduled", 409);

  const { data: subscriptions, error: subsError } = await admin
    .from("subscriptions")
    .select("*")
    .eq("business_id", businessId);
  if (subsError) throw subsError;

  const current = (subscriptions ?? []).find((s) =>
    ["trial", "active", "renewal_due", "past_due", "grace_period"].includes(s.status)
  );

  // Prefer the subscription's own period end; otherwise the business's monthly
  // anniversary (from when its subscription, or the business, started).
  const now = new Date();
  const periodEnd = current?.current_period_end ? new Date(current.current_period_end) : null;
  const cancelAt = periodEnd && periodEnd > now
    ? periodEnd
    : nextMonthlyBoundary(current?.current_period_start ?? current?.created_at ?? business.created_at, now);

  const { error } = await admin
    .from("businesses")
    .update({
      cancel_at: cancelAt.toISOString(),
      cancel_requested_at: now.toISOString(),
      cancellation_reason: reason || null,
      updated_at: now.toISOString(),
    })
    .eq("id", businessId);
  if (error) throw error;

  // Email the owner a "continue my plan" link (sent by n8n).
  const owner = await ownerContact(admin, businessId);
  const continueUrl = await continuePlanUrl(businessId, cancelAt.toISOString());
  let email = { sent: false, reason: null as string | null };

  if (!owner) {
    email.reason = "This business has no owner email.";
  } else if (!continueUrl) {
    email.reason = "Links to keep a plan aren't switched on yet.";
  } else {
    email = await sendToN8n("business.cancellation_scheduled", {
      business_id: businessId,
      business_name: business.name,
      owner_name: owner.name,
      owner_email: owner.email,
      cancel_at: cancelAt.toISOString(),
      timezone: business.timezone,
      continue_url: continueUrl,
    });
  }

  return withBefore({
    businessId,
    cancelAt: cancelAt.toISOString(),
    reason,
    emailSent: email.sent,
    emailError: email.reason,
  }, { cancel_at: business.cancel_at ?? null, cancellation_reason: business.cancellation_reason ?? null });
}

async function businessUndoCancel(admin: SupabaseClient, fields: Json) {
  const businessId = requireId(fields.businessId);
  const business = await getBusiness(admin, businessId);
  if (business.cancelled_at) {
    throw new InputError("The cancellation has already taken effect and can't be undone here", 409);
  }
  if (!business.cancel_at) throw new InputError("No cancellation is scheduled", 409);

  const { error } = await admin
    .from("businesses")
    .update({
      cancel_at: null,
      cancel_requested_at: null,
      cancellation_reason: null,
      updated_at: new Date().toISOString(),
    })
    .eq("id", businessId);
  if (error) throw error;

  // Lets n8n stop any reminder emails it has scheduled for this cancellation.
  await sendToN8n("business.cancellation_undone", {
    business_id: businessId,
    business_name: business.name,
    previous_cancel_at: business.cancel_at,
  });

  return withBefore({ businessId, previousCancelAt: business.cancel_at }, { cancel_at: business.cancel_at, cancellation_reason: business.cancellation_reason ?? null });
}

// A resend holds the invitation for SEND_LEASE_MS, longer than an edge function can run (150 s on the Free plan, 400 s
// on paid plans), so the send always finishes (and records what happened) while its lease is held: no second send can
// start meanwhile, and no deadline drops a send that is still under way. A run that is stopped part way frees the
// invitation when the lease ends.
const SEND_LEASE_MS = 7 * 60 * 1000;
// Resend's claim given back, only while the lease is still this request's. An invitation that was sent goes back to sent
// at its old time through the server (zella_owner_invitation_give_back): the D-228 trigger checks every other write to
// sent, and once the fallback number is gone it would refuse this one too (backend review of #681). Before
// sql/zella_fallback_number_required.sql is applied there is no such check, and the row is written directly.
async function giveBackResendClaim(admin: SupabaseClient, id: string, status: string, updatedAt: string | null, lease: string) {
  if (status === "sent" && updatedAt) {
    const { data, error } = await admin.rpc("zella_owner_invitation_give_back", { p_invitation: id, p_lease: lease, p_updated_at: updatedAt });
    if (!error && data === true) return;
    if (error) {
      const notInstalled = (error as { code?: string }).code === "PGRST202" || /Could not find the function|does not exist/.test(String(error.message ?? ""));
      if (!notInstalled) throw error;
    }
    // false (backend review of #681): the server gave nothing back (an old sent invitation with no account linked, or
    // a lease that isn't this request's any more). The direct write below still applies only under this request's
    // lease, and the D-228 trigger still checks it; it is never left pending after the lease without a word
  }
  const moved = await moveOwnerInvitation(admin, id, { status, updated_at: updatedAt }, lease);
  if (!moved) console.error("Resend claim not given back: the lease is no longer this request's", { id });
}

export async function invitationResend(admin: SupabaseClient, fields: Json, actorId: string) {
  const businessId = requireId(fields.businessId);
  const business = await getBusiness(admin, businessId);
  if (business.cancelled_at) throw new InputError("This business has been cancelled", 409);

  const { data: invitation, error: invitationError } = await latestOwnerInvitation(admin, businessId, "id, email, owner_name, status, invited_at, updated_at");
  if (invitationError) throw invitationError;
  if (!invitation) throw new InputError("This business has no owner invitation yet");
  if (invitation.status === "accepted") throw new InputError("The owner has already accepted the invitation", 409);
  // D-145: the invitation emails switch before anything changes. While it is off nothing is claimed or emailed, the
  // invitation stays as it was, the gate has recorded the dry run, and the answer says it wasn't emailed.
  const gate = await askEmailGate(() => inviteEmailGate(admin, invitation.id, actorId));
  if (gate === "unknown") throw new InputError(EMAIL_SWITCH_UNKNOWN, 503);
  if (gate === "off") {
    return withBefore({ businessId, email: invitation.email, invitationStatus: invitation.status, emailsOff: true }, { status: invitation.status });
  }
  // D-228: never emailed without a valid fallback number, checked before anything is claimed or sent (the database
  // refuses the resend's reopen and the sent write too, but for an invitation that failed earlier that write comes
  // after the email)
  if (!(await savedFallbackNumber(admin, business))) throw new InputError(FALLBACK_REQUIRED, 409);
  // before anything changes: without the app address the link would not open (BIZ-01)
  const appUrl = appUrlUsable(Deno.env.get("ZELLA_APP_URL"));
  if (!appUrl) throw new InputError(APP_URL_MISSING, 503);
  // BIZ-21: one resend per RESEND_COOLDOWN_MINUTES after the last one that went out (invited_at, set only on success),
  // claimed with a compare and set on updated_at so two clicks at once send one email. invited_at and
  // last_reminded_at (the reminder job's clock) are not touched by the claim.
  const inv = invitation as typeof invitation & { invited_at?: string | null; updated_at?: string | null };
  const retryAt = resendAllowedAt(inv.invited_at, new Date());
  if (retryAt) {
    const minutes = Math.max(1, Math.ceil((retryAt.getTime() - Date.now()) / 60000));
    throw new InputError(`An invitation was sent less than ${RESEND_COOLDOWN_MINUTES} minutes ago. It can be sent again in ${minutes} minute${minutes === 1 ? "" : "s"}.`, 429);
  }
  // The claim is a lease: updated_at is set SEND_LEASE_MS ahead, and a request that finds updated_at in the future
  // knows a send is in progress and stops. The send's outcome (sent or failed) sets updated_at to now, ending the
  // lease, and only while the lease is still this request's; a run that is stopped frees it when the lease runs out.
  const ALREADY_SENDING = "The invitation is already being sent from another window. Reload the page to see the result.";
  if (inv.updated_at && Date.parse(inv.updated_at) > Date.now()) throw new InputError(ALREADY_SENDING, 409);
  const lease = new Date(Date.now() + SEND_LEASE_MS).toISOString();
  const claim = admin.from("business_invitations").update({ updated_at: lease }).eq("id", invitation.id);
  const { data: claimed, error: claimError } = await (inv.updated_at ? claim.eq("updated_at", inv.updated_at) : claim.is("updated_at", null)).select("id");
  if (claimError) throw claimError;
  if (!claimed?.length) throw new InputError(ALREADY_SENDING, 409);
  if (invitation.status === "sent") {
    // Re-open it so the guarded write below applies (keeping the lease); a cancel in between still wins.
    const { error: reopenError } = await admin.from("business_invitations").update({ status: "pending", updated_at: lease })
      .eq("id", invitation.id).eq("status", "sent");
    if (reopenError) {
      // CodeAnt on #681: refused (the D-228 guard, once the fallback number turned invalid, or any other error), so the
      // row is still sent under this request's lease, which the server's give-back (pending only) can't match. The
      // lease is given back on the row as it is (updated_at as it was, status untouched, only while the lease is still
      // this request's) and nothing is emailed, so it isn't left looking "already being sent" until the lease runs out.
      // (moveOwnerInvitation only moves an open invitation, and this one is still sent)
      const back = admin.from("business_invitations").update({ updated_at: inv.updated_at ?? null })
        .eq("id", invitation.id).eq("role", "owner").eq("status", "sent").eq("updated_at", lease);
      const { data: given, error: giveError } = await back.select("id");
      if (giveError || !given?.length) console.error("Resend claim not given back", giveError ?? "the lease is no longer this request's", { id: invitation.id });
      if (String((reopenError as { message?: string }).message ?? "").includes("FALLBACK_NUMBER_REQUIRED")) throw new InputError(FALLBACK_AT_SEND_RESEND, 409);
      throw reopenError;
    }
  }

  // CodeAnt on #704: the switch once more, right before the email is handed to Auth (the dispatch boundary). Turned off
  // meanwhile, or unreadable: the claim is given back (status and updated_at as they were, only while the lease is
  // still this request's) and nothing is emailed. Off after this point can't recall an email Auth already has.
  const last = await askEmailGate(() => inviteEmailGate(admin, invitation.id, actorId));
  if (last !== "live") {
    await giveBackResendClaim(admin, invitation.id, invitation.status, inv.updated_at ?? null, lease);
    if (last === "unknown") throw new InputError(EMAIL_SWITCH_UNKNOWN, 503);
    return withBefore({ businessId, email: invitation.email, invitationStatus: invitation.status, emailsOff: true }, { status: invitation.status });
  }

  // D-228, CodeAnt on #681: the reopen above was committed, which released the fallback lock it took, so a Zella Voice
  // number registered since (or a changed answer) may have made the fallback number invalid. Asked once more, right
  // before the email: no longer valid, or unreadable, the claim is given back (only while the lease is still this
  // request's) and nothing is emailed.
  let fallbackNow: string | null;
  try { fallbackNow = await savedFallbackNumber(admin, business); }
  catch (e) {
    console.error("Fallback number check failed", e);
    await giveBackResendClaim(admin, invitation.id, invitation.status, inv.updated_at ?? null, lease).catch((g) => console.error("Resend claim not given back", g));
    throw new InputError(FALLBACK_CHECK_FAILED_RESEND, 503);
  }
  if (!fallbackNow) {
    await giveBackResendClaim(admin, invitation.id, invitation.status, inv.updated_at ?? null, lease).catch((g) => console.error("Resend claim not given back", g));
    throw new InputError(FALLBACK_AT_SEND_RESEND, 409);
  }

  const now = new Date().toISOString();
  const sent = await sendOwnerEmail(admin, invitation.email, invitation.owner_name, businessId, appUrl);

  if ("error" in sent) {
    const reason = sent.error;
    // only while this request's lease is still the invitation's
    await moveOwnerInvitation(admin, invitation.id, { status: "failed", last_error: reason, updated_at: now }, lease);
    return withBefore({ businessId, email: invitation.email, invitationStatus: "failed", invitationError: reason }, { status: invitation.status });
  }
  const invited = { user: { id: sent.userId } };
  // the cooldown counts from when the send succeeded, not from when it started
  const sentAt = new Date().toISOString();

  const moved = await moveOwnerInvitation(admin, invitation.id, {
    status: "sent",
    auth_user_id: invited.user.id,
    invited_at: sentAt,
    expires_at: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
    last_error: null,
    updated_at: sentAt,
  }, lease);
  if (!moved) {
    return {
      businessId,
      email: invitation.email,
      invitationStatus: "closed",
      invitationError: "The owner invitation was cancelled or accepted while it was being sent.",
    };
  }

  const { data: member } = await admin
    .from("business_members")
    .select("id")
    .eq("business_id", businessId)
    .eq("user_id", invited.user.id)
    .maybeSingle();
  if (!member) {
    const { error: memberError } = await admin.from("business_members").insert({
      business_id: businessId,
      user_id: invited.user.id,
      role: "owner",
      status: "invited",
    });
    if (memberError) {
      // BIZ-02: the email went out but the owner has no seat to accept, so say so and keep it on the invitation
      console.error("Owner membership insert failed", errorTag(memberError));
      await admin.from("business_invitations").update({ last_error: "The owner's seat couldn't be created." }).eq("id", invitation.id);
      return withBefore({ businessId, email: invitation.email, invitationStatus: "sent", warning: "The invitation was sent, but the owner's seat could not be created. Check the invitation before they sign in.",
        ...(sent.existingAccount ? { existingAccount: true } : {}) }, { status: invitation.status });
    }
  }

  return withBefore({ businessId, email: invitation.email, invitationStatus: "sent", ...(sent.existingAccount ? { existingAccount: true } : {}) }, { status: invitation.status });
}

// ---------------------------------------------------------------------------
// Request handler
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Platform settings and failed events (admin Settings and Platform Operations)
// ---------------------------------------------------------------------------

// Settings an owner may change here. The live switches (sms_live, email_live, calls_live, ...) are left out on
// purpose: they start real texts, emails and calls, and go-live turns them on in order (n8n/GO-LIVE.md).
const EDITABLE_SETTINGS: Record<string, { label: string; check: (v: unknown) => unknown }> = {
  email_from_address: { label: "Sender address for emails", check: (v) => {
    const t = text(v, 254).toLowerCase();
    if (t && !EMAIL_RE.test(t)) throw new InputError("Enter a valid sender email address");
    return t;
  } },
  sms_from_number: { label: "Number texts are sent from", check: (v) => {
    const t = text(v, 20).replace(/[\s()-]/g, "");
    if (t && !/^\+[1-9]\d{7,14}$/.test(t)) throw new InputError("Enter the number with its country code, like +15551234567");
    return t;
  } },
  response_time_minutes: { label: "Target time to reply to a new lead (minutes)", check: (v) => intIn(v, 1, 1440) },
  task_overdue_grace_minutes: { label: "Minutes before a task counts as overdue", check: (v) => intIn(v, 0, 1440) },
  task_escalate_hours: { label: "Hours before an overdue task is escalated", check: (v) => intIn(v, 1, 168) },
  team_summary_hour: { label: "Hour the daily team summary is sent (0-23, business time)", check: (v) => intIn(v, 0, 23) },
  missed_call_max_seconds: { label: "Calls shorter than this count as missed (seconds)", check: (v) => intIn(v, 0, 60) },
  knowledge_repeat_threshold: { label: "Times a question repeats before it's suggested as knowledge", check: (v) => intIn(v, 1, 50) },
  call_intel_monthly_limit: { label: "Calls analysed by AI per business per month", check: (v) => intIn(v, 0, 100000) },
  retention_days: { label: "Days a cancelled business's records are kept", check: (v) => intIn(v, 30, 3650) },
  payment_grace_days: { label: "Grace days after a failed payment", check: (v) => intIn(v, 0, 60) },
  payment_suspend_after_days: { label: "Days past due before a workspace is paused", check: (v) => intIn(v, 0, 120) },
  // The AI model settings (voice_llm_provider, voice_llm_model, call_intel_model, knowledge_ai_model) are left out
  // too (owner decision E4): they change only from an owner kept list, after a passing evaluation and an owner's
  // approval (safety.ts ai_model_request, sql/zella_ai_model_gate.sql).
  invitation_reminder_hours: { label: "Hours after an invitation that reminders are sent", check: (v) => intList(v, 1, 336, 5, "up") },
  setup_incomplete_after_days: { label: "Days before an unfinished setup is flagged", check: (v) => intIn(v, 1, 60) },
  trial_notice_days: { label: "Days before a trial ends that the owner is told", check: (v) => intList(v, 1, 60, 5, "down") },
  transfer_failure_threshold: { label: "Failed transfers before a business is flagged", check: (v) => intIn(v, 1, 50) },
  ai_low_confidence_questions: { label: "Unsure answers in one call before it is flagged for review", check: (v) => intIn(v, 2, 20) },
  response_sample_rate: { label: "Share of AI conversations sampled for quality review (0 to 1)", check: (v) => fraction(v) },
  draft_abandon_days: { label: "Days without changes before a draft business is marked abandoned", check: (v) => intIn(v, 7, 365) },
};

// A short list of whole numbers, from "24, 72", "[24,72]" or an array. Kept unique and in the order its job reads
// them: reminder hours rising (first reminder first), trial notice days falling.
function intList(v: unknown, min: number, max: number, most: number, order: "up" | "down") {
  let items: unknown[];
  if (Array.isArray(v)) items = v;
  else {
    const t = String(v ?? "").trim().replace(/^\[|\]$/g, "");
    items = t ? t.split(/[\s,]+/) : [];
  }
  const nums = [...new Set(items.map((x) => intIn(x, min, max)))].sort((a, b) => (order === "up" ? a - b : b - a));
  if (!nums.length || nums.length > most) throw new InputError(`Enter 1 to ${most} whole numbers from ${min} to ${max}, separated by commas`);
  return nums;
}

function fraction(v: unknown) {
  const n = typeof v === "number" ? v : Number(String(v ?? "").trim());
  if (!Number.isFinite(n) || n < 0 || n > 1) throw new InputError("Enter a number from 0 to 1, for example 0.1 for one in ten");
  return Math.round(n * 1000) / 1000;
}


function intIn(v: unknown, min: number, max: number) {
  const n = typeof v === "number" ? v : Number(String(v ?? "").trim());
  if (!Number.isInteger(n) || n < min || n > max) throw new InputError(`Enter a whole number from ${min} to ${max}`);
  return n;
}

async function platformSettingsList(admin: SupabaseClient, userId: string) {
  const { data, error } = await admin.from("platform_settings").select("key, value, updated_at").order("key");
  if (error) throw error;
  const canEdit = await isOwner(admin, userId);
  return {
    canEdit,
    settings: (data ?? []).map((row) => ({
      ...row,
      label: EDITABLE_SETTINGS[row.key]?.label ?? null,
      editable: canEdit && Boolean(EDITABLE_SETTINGS[row.key]),
      live: /_live$/.test(row.key),
    })),
  };
}

async function platformSettingSave(admin: SupabaseClient, fields: Json, userId: string) {
  if (!(await isOwner(admin, userId))) throw new InputError("Only a Zella Voice owner can change platform settings", 403);
  const key = text(fields.key, 80);
  const rule = EDITABLE_SETTINGS[key];
  if (!rule) throw new InputError("This setting can't be changed here", 400);
  const value = rule.check(fields.value);
  // the sender number and address: only through the database's own save, with a reason, recorded there with before
  // and after (owner, 20 Dec 2026; sql/zella_sender_setting_rules.sql); the database refuses any other write of them
  if (SENDER_SETTING_KEYS.has(key)) return await senderSettingSave(admin, key, String(value ?? ""), fields.reason, userId);
  const { data: before } = await admin.from("platform_settings").select("value").eq("key", key).maybeSingle();
  const { error } = await admin.from("platform_settings")
    .upsert({ key, value, updated_at: new Date().toISOString() }, { onConflict: "key" });
  if (error) throw error;
  return { key, value, previous: before?.value ?? null };
}

export const SENDER_SETTING_KEYS = new Set(["sms_from_number", "email_from_address"]);
export const SENDER_SETTING_WORDS: Record<string, [string, number]> = {
  OWNER_REQUIRED: ["Only a Zella Voice owner can change the sender number or address. Nothing was changed.", 403],
  REASON_REQUIRED: ["Write a reason of 10 to 500 characters. It is kept in the activity log. Nothing was changed.", 400],
  INVALID_SENDER_NUMBER: ["Enter the number with its country code, like +15551234567. Nothing was changed.", 400],
  INVALID_SENDER_ADDRESS: ["Enter a valid email address. Nothing was changed.", 400],
  INVALID_SETTING: ["This setting can't be changed here. Nothing was changed.", 400],
};
export const SENDER_SETTING_NOT_INSTALLED = "Changing the sender needs the latest Zella Voice database update. Nothing was changed.";

// The database's save of a sender setting (it checks the owner, the reason and the value again, and writes the audit
// row with before, after and the reason, so the edge's own audit row is left out for it: AUDITED below)
export async function senderSettingSave(admin: SupabaseClient, key: string, value: string, reason: unknown, userId: string) {
  const { data, error } = await admin.rpc("zella_admin_sender_setting_save", {
    p_actor: userId, p_key: key, p_value: value, p_reason: typeof reason === "string" ? reason : "",
  });
  if (error) {
    if (error.code === "PGRST202") throw new InputError(SENDER_SETTING_NOT_INSTALLED, 503);
    const code = Object.keys(SENDER_SETTING_WORDS).find((k) => String(error.message ?? "").startsWith(k));
    if (code) throw Object.assign(new InputError(SENDER_SETTING_WORDS[code][0], SENDER_SETTING_WORDS[code][1]), { code });
    throw error;
  }
  const r = (data ?? {}) as Json;
  return { key, value: r.value ?? value, previous: r.previous ?? null, changed: r.changed === true, audited: true };
}

// Events that failed for good, newest first. The payload is left out (it can hold customer details).
async function failedEventsList(admin: SupabaseClient, fields: Json) {
  const limit = Math.min(Math.max(Number(fields.limit) || 50, 1), 200);
  const { data, error } = await admin.from("automation_events")
    .select("id, business_id, event_type, source, attempts, error_category, error_message, received_at")
    .eq("status", "failed").order("received_at", { ascending: false }).limit(limit);
  if (error) throw error;
  const ids = [...new Set((data ?? []).map((e) => e.business_id))];
  const { data: names } = ids.length ? await admin.from("businesses").select("id, name").in("id", ids) : { data: [] };
  const nameOf = Object.fromEntries((names ?? []).map((b) => [b.id, b.name]));
  return { events: (data ?? []).map((e) => ({ ...e, business_name: nameOf[e.business_id] ?? null })) };
}

// only when run as the function: a test that imports this file for AUTOMATIONS starts no server
if (import.meta.main) Deno.serve(withCors(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return respond({ error: "Method not allowed" }, 405);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const publishableKey =
      Deno.env.get("SUPABASE_ANON_KEY") ??
      Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
    const serverSecretKey = Deno.env.get("ZELLA_SERVER_SECRET_KEY");

    if (!supabaseUrl || !publishableKey || !serverSecretKey) {
      console.error("Required server configuration is missing");
      return respond(
        { error: "Nothing was changed. This isn't switched on yet. Ask the Zella Voice team." },
        500,
      );
    }

    const authorization = req.headers.get("Authorization");

    if (!authorization?.startsWith("Bearer ")) {
      return respond({ error: "Sign in first." }, 401);
    }

    // Verify the caller's own access token.
    const callerClient = createClient(
      supabaseUrl,
      publishableKey,
      {
        global: {
          headers: { Authorization: authorization },
          fetch: fetchWithTimeout(),
        },
        auth: {
          persistSession: false,
          autoRefreshToken: false,
        },
      },
    );

    const {
      data: { user },
      error: userError,
    } = await callerClient.auth.getUser();

    if (userError || !user) {
      return respond({ error: "Sign in first." }, 401);
    }

    // Server-side client, used only after the caller's role is known.
    const adminClient = createClient(supabaseUrl, serverSecretKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { fetch: fetchWithTimeout() },
    });

    // The caller's platform role (any of the seven), read with the server key: the caller's own database session can't
    // be used for this, because an admin who hasn't finished two step sign in is refused by the database (ACC-34).
    let role: string | null = null;
    try { role = await callerRole(adminClient, user.id); }
    catch (e) { console.error("Platform admin verification failed", errorTag(e)); return respond({ error: "Could not verify platform admin access" }, 500); }
    if (!role) {
      await recordRefusal(adminClient, requestContext(req, user.id), { code: "NOT_ADMIN" });   // ACC-15
      return respond({ error: "Platform admin access required" }, 403);
    }
    // Either Zella Voice owner (the owner role or the partner, D-80), from the database's rule; fails closed (owner_flag.ts).
    // Every owner-only check below compares ownerRole, never the stored role.
    const owner = await platformOwner(adminClient, user.id, role);
    const ownerRole = accessRole(role, owner);

    // Two step sign in, required for every admin (mfa_gate.ts); checked once the action is known.
    const factors = ((user as { factors?: { status?: string }[] }).factors ?? []);
    const hasMfa = factors.some((f) => f.status === "verified");
    const aal = tokenAal(authorization);

    let body: unknown;

    const read = await readJsonLimited(req, 1_000_000);   // SEC-12: settings and setup payloads stay well under 1 MB
    if (!read.ok) {
      return read.error === "too_large"
        ? respond({ error: "Request body is too large" }, 413)
        : respond({ error: "Request body must be valid JSON" }, 400);
    }
    body = read.value;

    if (
      typeof body !== "object" ||
      body === null ||
      Array.isArray(body)
    ) {
      return respond(
        { error: "Request body must be a JSON object" },
        400,
      );
    }

    const fields = body as Json;
    const action =
      typeof fields.action === "string" ? fields.action : "";

    const gate = mfaGate({ hasVerifiedFactor: hasMfa, aal, action });
    if (!gate.ok) {
      await recordRefusal(adminClient, requestContext(req, user.id), { code: gate.code, action });   // ACC-15
      return respond({ error: gate.error, code: gate.code }, gate.status);
    }

    // Every action needs a permission; restricted roles only have what the owner gave them.
    const permission = permissionFor(action);
    if (!permission) return respond({ error: "Unknown action" }, 400);
    // Every active admin may read their own role and permissions (me_admin): without it a restricted role that lacks
    // businesses.view couldn't learn what it is allowed to do. It returns nothing about other people or businesses.
    // ACC-30: an admin's own authenticator and password changes (access.ts SELF_ACTIONS) are allowed for every role too.
    // R1: approvals reach the database for every active admin; it lets only an approver decide (platform.ts APPROVER_ACTIONS).
    let allowed = action === "me_admin" || SELF_ACTIONS.includes(action) || (APPROVER_ACTIONS as readonly string[]).includes(action) || owner || (role === "super_admin" && !["admins.manage", "roles.manage"].includes(permission));
    if (!allowed && RESTRICTED_ROLES.includes(role)) {
      const { data: grant } = await adminClient.from("platform_role_permissions").select("permission").eq("role", role).eq("permission", permission).maybeSingle();
      allowed = Boolean(grant);
    }
    // the owner and the partner pass where the database admits them whatever their role (safety.ts APPROVER_ACTIONS)
    if (!allowed) allowed = await approverMayAct(adminClient, action, user.id);
    if (!allowed) {
      await recordRefusal(adminClient, requestContext(req, user.id), { code: "NOT_PERMITTED", action, permission });   // ACC-15
      return respond({ error: "Your admin role doesn't allow this. Ask a Zella Voice owner to change your role or its permissions.", code: "NOT_PERMITTED", permission }, 403);
    }
    // ACC-19: granting or changing admin access needs a code entered in the last 5 minutes (mfa_gate.ts).
    const fresh = freshCodeGate(action, authorization);
    if (!fresh.ok) return respond({ error: fresh.error, code: fresh.code }, fresh.status);

    // dashboard_data keeps its shape for the Offers page, the setup wizard's industry list and a web app older than
    // businesses_list (which falls back to it). The Businesses list reads businesses_list (businesses.ts).
    if (action === "dashboard_data") {
      await processCancellations(adminClient);

      const [
        businessesResult,
        industriesResult,
        invitationsResult,
        subscriptionsResult,
      ] = await Promise.all([
        adminClient
          .from("businesses")
          .select(
            "id, name, industry_id, phone, timezone, onboarding_status, is_active, created_at, suspended_at, cancel_at, cancelled_at",
          )
          .order("created_at", { ascending: false }),

        adminClient
          .from("industries")
          .select("id, name, slug, is_active, identity")
          .eq("is_active", true)
          .order("name"),

        adminClient
          .from("business_invitations")
          .select(
            "id, business_id, email, owner_name, status, invited_at, expires_at, created_at",
          )
          .eq("role", "owner")
          .order("created_at", { ascending: false }),

        adminClient
          .from("subscriptions")
          .select("id, business_id, status"),
      ]);

      const queryError =
        businessesResult.error ??
        industriesResult.error ??
        invitationsResult.error ??
        subscriptionsResult.error;

      if (queryError) {
        console.error("Dashboard data query failed", errorTag(queryError));
        return respond(
          { error: "The businesses didn't load. Try again." },
          500,
        );
      }

      const businesses = businessesResult.data ?? [];
      const industries = industriesResult.data ?? [];
      const invitations = invitationsResult.data ?? [];
      const subscriptions = subscriptionsResult.data ?? [];

      const industryById = new Map(
        industries.map((industry) => [industry.id, industry.name]),
      );

      const groupBy = <T extends { business_id: string }>(rows: T[]) => {
        const map = new Map<string, T[]>();
        for (const row of rows) {
          const current = map.get(row.business_id) ?? [];
          current.push(row);
          map.set(row.business_id, current);
        }
        return map;
      };

      const invitationsByBusiness = groupBy(invitations);
      const subscriptionsByBusiness = groupBy(subscriptions);

      const businessRecords = businesses.map((business) => ({
        ...business,
        industry_name:
          industryById.get(business.industry_id) ?? "Unassigned",
        invitations: invitationsByBusiness.get(business.id) ?? [],
        subscriptions:
          subscriptionsByBusiness.get(business.id) ?? [],
      }));

      return respond({
        businesses: businessRecords,
        industries,
        stats: {
          totalBusinesses: businesses.length,
          activeWorkspaces: businesses.filter(
            (item) => item.is_active,
          ).length,
          pendingInvitations: invitations.filter(
            (item) => item.status === "pending" || item.status === "sent",
          ).length,
          provisioningIssues: invitations.filter(
            (item) => item.status === "failed",
          ).length,
        },
      });
    }

    // the nine setup saves: one database transaction each, as the admin, with this request's details for the audit row
    const auditContext = requestContext(req, user.id);
    // server only (owner decision, 3 Dec 2026): called with the service key after the checks above, naming the admin
    const save: Save = (name, args) => setupSave(adminClient, name, args, { ip: auditContext.ip, user_agent: auditContext.userAgent }, InputError, user.id);
    // What a support ticket says is shown only with support.manage, as Support itself asks (ticket_words.ts): asked only by the reads that could hold
    // those words (the audit log, its export, the alerts), from the permissions business_detail gets. A failed lookup grants nothing.
    const ticketWords = async () => (await adminPermissions(adminClient, ownerRole ?? "")).has(TICKET_WORDS_PERMISSION);
    const handlers: Record<string, () => Promise<unknown>> = {
      setup_load: () => loadSetup(adminClient, requireId(fields.businessId)),
      setup_save_business: () => saveBusiness(fields, save),
      setup_save_owner: () => saveOwner(adminClient, fields, save),
      setup_save_terminology: () => saveTerminology(fields, save),
      // step 3's texting registration (D-303): its details, checked and saved by the database
      setup_save_texting: async () => {
        const businessId = requireId(fields.businessId);
        // the reads show the tax ID only masked, so a save without a new one keeps the saved one (texting.ts)
        const r = await save("setup_save_texting", { p_business_id: businessId, p_input: withTaxIdChoice(cleanTexting(obj(fields.texting))) });
        // who asked is the admin this save ran for (p_actor, which the database records as requested_by), so the screen
        // never takes it from its own lookup (CodeAnt nitpick on #837)
        return r?.requestStatus === "waiting_approval" ? { ...r, requestedBy: user.id } : r;
      },
      setup_save_modules: () => saveModules(adminClient, fields),
      setup_save_receptionist: () => saveReceptionist(adminClient, fields, save),
      setup_save_integrations: () => saveIntegrations(adminClient, fields, save),
      setup_save_automations: () => saveAutomations(fields, save),
      // two way AI texting on the Automations step (ai_texting.ts, sql/zella_ai_texting.sql)
      setup_load_ai_texting: () => loadAiTexting(adminClient, user.id, requireId(fields.businessId), InputError),
      setup_save_ai_texting: () => {
        const businessId = requireId(fields.businessId);
        return saveAiTexting({ ...fields, businessId }, save, () => loadAiTexting(adminClient, user.id, businessId, InputError), InputError);
      },
      setup_finish: () => finishSetup(adminClient, fields, user.id),
      // what still blocks finishing, from the database (finish_check.ts); the Review step shows it
      setup_finish_check: () => finishCheck(adminClient, requireId(fields.businessId)),
      overview_data: () => overviewData(adminClient),
      // The Businesses page opening (it then reads zella_admin_businesses_page): due cancellations take effect first,
      // as businesses_list and dashboard_data did (BIZ-03), while the scheduled jobs are off in production.
      businesses_open: async () => {
        await processCancellations(adminClient);
        return { ok: true };
      },
      businesses_list: async () => {
        await processCancellations(adminClient);   // as dashboard_data did when Businesses opened (BIZ-03)
        return businessesList(adminClient, fields, { text, InputError, UUID_RE });
      },
      business_detail: async () =>
        businessDetail(adminClient, requireId(fields.businessId), await adminPermissions(adminClient, ownerRole ?? ""), { loadSetup, viewerId: user.id, viewerRole: ownerRole }),
      audit_logs: async () => auditLogList(adminClient, fields, ownerRole, await ticketWords()),
      industries_list: () => industriesList(adminClient),
      industry_save: () => industrySave(adminClient, fields),
      industry_create: () => industryCreate(adminClient, fields),
      agents_list: () => agentsList(adminClient),
      admins_list: () => adminsList(adminClient, user.id),
      admin_invite: () => adminInvite(adminClient, fields, user.id),
      admin_update: () => adminUpdate(adminClient, fields, user.id),
      admin_sessions_end: () => adminEndSessions(adminClient, fields, user.id),
      integrations_overview: () => integrationsOverview(adminClient),
      tickets_list: () => ticketsList(adminClient, fields),
      ticket_create: () => ticketCreate(adminClient, fields, user.id),
      ticket_update: () => ticketUpdate(adminClient, fields, user.id),
      plans_list: () => plansList(adminClient),
      plan_save: () => planSave(adminClient, fields),
      platform_status: () => platformStatus(adminClient, user.id),
      business_suspend: () => businessSuspend(adminClient, fields),
      business_reactivate: () => businessReactivate(adminClient, fields),
      business_cancel: () => businessCancel(adminClient, fields),
      business_undo_cancel: () => businessUndoCancel(adminClient, fields),
      invitation_resend: () => invitationResend(adminClient, fields, user.id),
      modules_overview: () => modulesOverview(adminClient),
      platform_settings_list: () => platformSettingsList(adminClient, user.id),
      platform_setting_save: () => platformSettingSave(adminClient, fields, user.id),
      failed_events_list: () => failedEventsList(adminClient, fields),
    };

    const reqCtx = requestContext(req, user.id);   // the request's origin, for the database's own audit rows (number_assign)
    const extra = settingsHandlers(adminClient, fields, { userId: user.id, role, platformOwner: owner, aal, mfa: hasMfa, ip: reqCtx.ip, userAgent: reqCtx.userAgent, ticketWords },
      { text, bool, obj, requireId, validTimezone, InputError, EMAIL_RE, UUID_RE, ticketAlertFor,
        draftAges: (a: SupabaseClient, rows: { id: string; name: unknown; created_at: unknown; updated_at: unknown }[]) => draftAges(a, rows, Date.now(), { everyDraft: true }) });
    const onboarding = onboardingHandlers(adminClient, fields, user.id, {
      text, bool, obj, requireId, optionalPhone, getBusiness, getReceptionist, advance, save, InputError, EMAIL_RE, UUID_RE,
    }, callerClient);   // document_review decides as the admin themselves (zella_admin_document_decide, I8)
    const platform = platformHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id, ownerRole, callerClient);
    const ops = opsHandlers(adminClient, fields);
    const providerHealth = providerHealthHandlers(adminClient, fields, user.id, { InputError });
    const providerMore = providerMoreHandlers(adminClient, fields, user.id, { InputError });
    const providers = providerHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id, ownerRole);
    const retention = retentionHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id, ownerRole);
    const safety = safetyHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id);
    const aiphone = aiphoneHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id);
    const closures = closureHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id);
    const automationPlan = automationPlanHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id);
    const industryControls = industryControlHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id);
    const config = configHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, ownerRole);
    const detail = detailHandlers(adminClient, fields, { text, requireId, InputError }, user.id, callerClient);
    const enrollmentProof = action === "me_mfa_authorize_add" ? codeEnteredAt(authorization) : null;
    const access = accessHandlers(adminClient, fields, user.id, { InputError, requireId }, ownerRole,
      enrollmentProof === null ? null : enrollmentProof + FRESH_CODE_MAX_AGE_SECONDS, ticketWords);
    const lifecycle = lifecycleHandlers(adminClient, fields, { text, bool, obj, requireId, InputError }, user.id, ownerRole);
    const handler = handlers[action] ?? extra.handlers[action] ?? onboarding.handlers[action] ?? platform.handlers[action] ?? config.handlers[action] ?? detail.handlers[action] ?? access.handlers[action] ?? lifecycle.handlers[action] ?? ops.handlers[action] ?? providers.handlers[action] ?? retention.handlers[action] ?? safety.handlers[action] ?? aiphone.handlers[action] ?? closures.handlers[action] ?? automationPlan.handlers[action] ?? providerHealth.handlers[action] ?? providerMore.handlers[action] ?? industryControls.handlers[action];
    if (!handler) return respond({ error: "Unknown action" }, 400);

    try {
      // SET-ONB-RETRY: setup steps are recorded (not the early automations on/off save, which moves no progress). A setup
      // save writes its data, its saved-step marker and its audit row in its own database transaction (setup_saves.ts),
      // so nothing here writes them.
      const result = await trackSetup(adminClient, action, fields, handler);

      // Setup actions describe themselves from the request and result; settings and onboarding actions from
      // their result only (passing the request there recorded empty before/after values).
      const later = extra.audited[action] ?? onboarding.audited[action] ?? platform.audited[action] ?? config.audited[action] ?? detail.audited[action] ?? access.audited[action] ?? lifecycle.audited[action] ?? ops.audited[action] ?? providers.audited[action] ?? retention.audited[action];
      const entry = AUDITED[action] ? AUDITED[action](fields, result) : later ? (later(result as Json) as AuditEntry) : null;
      const unchanged = action === "ticket_update" &&
        Object.keys(obj((result as Json).changes)).length === 0;
      if (entry && !unchanged) {
        const recorded = await writeAudit(adminClient, requestContext(req, user.id), entry);
        // ACC-12: an export of the audit log is handed over only once the export itself is on record
        if (!recorded && action === "audit_export") {
          return respond({ error: "The export could not be recorded in the audit log, so it was not downloaded. Try again." }, 503);
        }
        // ACC-30: a new authenticator counts as recorded only once its entry is written, so the browser keeps it to retry
        if (!recorded && action === "me_mfa_added") {
          return respond({ error: "The new authenticator could not be recorded in the audit log yet. It is tried again later." }, 503);
        }
        // CFG-05: a sensitivity change that couldn't be audited is undone, so it never stays in effect unrecorded
        const undo = config.undoUnaudited[action];
        if (!recorded && undo) {
          await undo(result as Json);
          return respond({ error: "The change could not be recorded in the audit log, so it was undone. Nothing changed. Try again." }, 503);
        }
        // BIZ-17: any other action stands (it has already happened); the admin is told it wasn't recorded
        if (!recorded && result && typeof result === "object") (result as Json).auditWarning = AUDIT_WARNING;
      }

      return respond(result);
    } catch (error) {
      if (error instanceof InputError) {
        // a database refusal's stable code (DB-12), when a module kept one, goes back with the words
        const code = (error as { code?: unknown }).code;
        // a refused add-on is named too (platform.ts ADDON_ERRORS), so the screen can point at it
        const addon = (error as { addon?: unknown }).addon;
        // a refused team member is named by their place in the screen's list (onboarding.ts saveTeam)
        const member = (error as { member?: unknown }).member;
        const service = (error as { service?: unknown }).service;
        // an automation the database refused, by its name or kind (setup_saves.ts), so the automations step marks its row
        const automation = (error as { automation?: unknown }).automation;
        return respond(typeof code === "string" ? { error: error.message, code, ...(typeof addon === "string" ? { addon } : {}), ...(typeof member === "number" ? { member } : {}), ...(typeof service === "number" ? { service } : {}), ...(typeof automation === "string" ? { automation } : {}) } : { error: error.message }, error.status);
      }
      console.error(`Setup action ${action} failed`, errorTag(error));
      return respond({ error: "That didn't work. Reload the page to see what was saved, then try again." }, 500);
    }
  } catch (error) {
    console.error("Platform dashboard function failed", errorTag(error));
    return respond({ error: "That didn't work, and it isn't clear whether anything was saved. Reload the page to check, then try again." }, 500);
  }
}));
