// Admin dashboard: industry records, per-business record types and modules, and the verification queue.
//
// Every action runs after index.ts has checked the caller's sign-in, platform role and the permission listed in
// PLATFORM_PERMISSIONS. Industry records are the per-industry record types (restaurant: tables and events; dental:
// recalls ...) kept in industry_crm_presets and copied into each business by zella_apply_crm_preset.

import type { SupabaseClient } from "@supabase/supabase-js";
import { DOCUMENT_BUCKET, missingTable } from "./onboarding.ts";

type Json = Record<string, unknown>;

export type PlatformKit = {
  text: (v: unknown, max?: number) => string;
  bool: (v: unknown, fallback?: boolean) => boolean;
  obj: (v: unknown) => Json;
  requireId: (v: unknown, label?: string) => string;
  InputError: new (message: string, status?: number) => Error;
};

// R1 (owner decision): admins the owner chose may approve, whatever their role's permissions, so these reach the
// database for every active admin; the database refuses anyone but an approver (APPROVER_ONLY) and the person who asked
// (SECOND_PERSON_REQUIRED).
export const APPROVER_ACTIONS = ["discount_decide", "custom_plan_decide", "approvals_page"] as const;

export const PLATFORM_PERMISSIONS: Record<string, string> = {
  industry_records_get: "businesses.view",
  industry_records_save: "platform.configure",
  business_records_get: "businesses.view",
  business_records_save: "businesses.manage",
  documents_queue: "businesses.manage",     // kept for older web apps (DB-6); the Verification desk uses documents_page
  documents_page: "businesses.manage",
  document_decide: "businesses.manage",
  plans_page: "billing.view",               // the Plans and offers page (sql/zella_admin_plans_page.sql); plans_list stays (DB-6)
  offers_page: "billing.view",
  pricing_catalog: "billing.view",          // the v11 price list (sql/zella_pricing_v11.sql), read only
  business_plan_pricing: "billing.view",    // one business's plan fee after its discount, setup fee, currency
  plan_discount_save: "billing.manage",     // the plan-fee discount entered when a business is created (owner decision P3)
  business_pricing_page: "billing.view",    // every business's discount and price against the price list (sql/zella_plans_offers_reads.sql)
  effective_plan_price: "billing.view",     // one business's fee after its discount, with the breakdown (sql/zella_plan_discount_rule.sql)
  discount_policy: "billing.view",          // the owner's discount rules (O1, O2)
  discount_policy_save: "billing.view",     // the database lets only a Zella Voice owner change them (OWNER_ONLY)
  discount_decide: "billing.view",          // R1: any active admin reaches it (APPROVER_ACTIONS); the database lets only an approver decide
  custom_plan_decide: "billing.view",       // R1: as above, for a Custom price
  approvals_page: "billing.view",           // R1: the approvers' queue (billing.view or an approver, checked in the database)
  approver_grant: "admins.manage",          // R1: the owner grants or revokes approvals.decide (owner only in the database too)
  discount_report: "billing.view",          // businesses with a discount and the value at list price (sql/zella_discount_controls.sql)
  offer_claims_page: "billing.view",        // who used an offer or its code, paginated
  offer_code_generate: "billing.manage",    // the database lets only a Zella Voice owner generate a code (OWNER_ONLY)
  offer_code_switch: "billing.manage",      // off: billing.manage; back on: the owner (checked in the database)
  plan_change_preview: "billing.view",      // a plan change's price with the discount carried and the setup fee difference
  business_billing_view: "businesses.view", // support's read-only view of one business's billing; every read is audited
  pricing_review: "billing.view",           // a price list draft's changes and the businesses per plan (sql/zella_pricing_versions.sql)
  pricing_history: "billing.view",
  pricing_draft_create: "billing.view",     // the price list steps below: the database lets only a Zella Voice owner (OWNER_ONLY)
  pricing_draft_save: "billing.view",
  pricing_draft_discard: "billing.view",
  pricing_publish: "billing.view",
  pricing_restore: "billing.view",
  business_addons_quote: "billing.view",    // a business's add-ons, or a draft of them, priced from the catalog (O7)
  setup_save_addons: "billing.manage",      // the setup wizard's Add ons step (sql/zella_business_addons.sql)
  business_addons_set: "billing.manage",    // the business page: start now, stop at the end of the month
  spam_admin_rules: "security.view",
  spam_admin_overview: "security.view",
  spam_admin_incidents: "security.view",
  spam_admin_incident: "security.view",
  spam_admin_policy_save: "platform.configure",
  spam_admin_rule_add: "security.manage",
  spam_admin_rule_remove: "security.manage",
  spam_admin_incident_block: "security.manage",   // Block everywhere from an incident (owner, 20 Dec 2026)
  spam_admin_automation_save: "platform.configure",
};

// ---- The Verification desk (sql/zella_admin_documents.sql) ----
// documents_page and document_decide run as the admin themselves (the caller's own client): the database checks
// businesses.manage and the two step sign in again, decides, and writes the decision's audit row in its own
// transaction, so this module only checks the shape of the request and puts the database's codes into words (ARC-3).
export const DOCUMENT_PAGE_STATUSES = ["pending_review", "rejected", "verified", "all", "missing"] as const;
export const DOCUMENT_PAGE_SIZES = [25, 50, 100] as const;
export const DOCUMENT_CHECKS = ["name_matches", "current", "readable"] as const;
export const DOCUMENT_REASON_MAX = 500;
// The database's refusals from zella_admin_document_decide and zella_admin_documents_page: [words, HTTP status].
// The code itself goes back too (response field `code`), so the screen can act on it (STALE: reload the document).
export const DOCUMENT_ERRORS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role can't review documents (it needs businesses.manage).", 403],
  MFA_REQUIRED: ["Enter the code from your authenticator app to continue.", 403],
  INVALID_INPUT: ["Something in the request wasn't valid. Reload the page and try again. Nothing was changed.", 400],
  NOT_FOUND: ["That document no longer exists. Reload the list. Nothing was changed.", 404],
  REPLACED: ["A newer copy of this document was uploaded. Review that one. Nothing was changed.", 409],
  STALE: ["Someone else decided this document while you had it open. Reload to see their decision. Nothing was changed.", 409],
  NO_CHANGE: ["This document already has that decision. Nothing was changed.", 409],
  CHECKS_INCOMPLETE: ["Confirm all three checks (the name matches, it is current, it is readable) before verifying. Nothing was changed.", 400],
  REASON_REQUIRED: ["Say why the document was rejected, in 10 to 500 characters, so the owner can fix it. Nothing was changed.", 400],
  // sql/zella_document_second_person.sql (SEC-18, owner decision B3)
  SECOND_PERSON_REQUIRED: ["You uploaded this document, so another Zella Voice admin must review it. Nothing was changed.", 409],
  SECOND_REVIEWER_REQUIRED: ["You already gave this document its first approval. A different Zella Voice admin must give the second. Nothing was changed.", 409],
  REVIEWER_REQUIRED: ["The decision couldn't be tied to a reviewer. Sign in again and retry. Nothing was changed.", 409],
};
// ---- The Plans and offers page (sql/zella_admin_plans_page.sql) ----
// plans_page and offers_page are reads that run as the admin themselves (the caller's own client): the database checks
// billing.view and the two step sign in, pages and counts. Here only the shape of the request is checked (ARC-3).
export const PLANS_VIEWS = ["business", "shared"] as const;
export const PLANS_PLAN_FILTERS = ["any", "saved", "none"] as const;
// core, nova, apex and custom are the price list's plans; base and pro stay readable until the contract step (DB-6)
export const PLANS_TIERS = ["core", "nova", "apex", "custom", "base", "pro"] as const;
export const PLANS_SUBSCRIPTIONS = ["trial", "active", "renewal_due", "past_due", "grace_period", "cancelled", "expired", "pending_payment",
  "paused_nonpayment", "suspended_dispute", "none"] as const;
export const OFFER_STATUSES = ["all", "draft", "pending_approval", "scheduled", "active", "paused", "expired", "archived"] as const;
export const OFFER_TYPES = ["percent_discount", "fixed_discount", "annual_promo", "business_specific", "industry_specific", "size_specific",
  "promo_code", "custom_negotiated", "intro_pricing", "referral", "win_back", "free_trial"] as const;
export const PLANS_PAGE_SIZES = [25, 50, 100] as const;
// The one paging rule for every page read: page a whole number from 0, at most 100,000; size one of `sizes`, else 25.
export function pageAndSize(f: { page?: unknown; size?: unknown }, sizes: readonly number[]): { page: number; size: number } {
  const page = Math.floor(Number(f.page));
  const size = Number(f.size);
  return { page: Number.isFinite(page) && page > 0 ? Math.min(page, 100_000) : 0, size: sizes.includes(size) ? size : 25 };
}
export const PLANS_SEARCH_MAX = 80;
export const PLANS_ERRORS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role can't see plans and offers (it needs billing.view).", 403],
  MFA_REQUIRED: ["Enter the code from your authenticator app to continue.", 403],
  INVALID_INPUT: ["Something in the request wasn't valid. Reload the page and try again.", 400],
};

// ---- Prices (sql/zella_pricing_v11.sql) ----
// pricing_catalog and business_plan_pricing are reads; plan_discount_save enters a business's plan-fee discount. All
// three run as the admin themselves: the database checks the permission and the two step sign in, rounds (integer
// cents, half up) and writes the audit row with before and after in its own transaction. Here only the shape is checked.
// A discount is a whole number of basis points, 0 to 10000 (10000 = 100%), and applies to the plan fee only.
export const DISCOUNT_BP_MAX = 10000;
export const PRICING_NOT_INSTALLED = "Discounts need the latest Zella Voice database update. Nothing was changed.";
export const PRICING_ERRORS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role can't do this (prices need billing.view; a discount needs billing.manage). Nothing was changed.", 403],
  MFA_REQUIRED: ["Enter the code from your authenticator app to continue.", 403],
  INVALID_INPUT: ["The discount must be a whole percent from 0 to 100 (in basis points, 0 to 10000). Nothing was changed.", 400],
  NOT_FOUND: ["That business or price list wasn't found. Reload the page. Nothing was changed.", 404],
  IDEMPOTENCY_CONFLICT: ["This discount was already saved with a different percent. Reload the page to see it. Nothing was changed.", 409],
  // owner decisions O1 and O2 and the P3 lock (sql/zella_plan_discount_rule.sql)
  OWNER_ONLY: ["Only a Zella Voice owner can do this. Nothing was changed.", 403],
  NOT_PENDING: ["This discount was already approved, declined or replaced. Reload to see it. Nothing was changed.", 409],
  APPROVAL_EXPIRED: ["This request passed its deadline, so it can't be approved. It can still be declined. Nothing was changed.", 409],
  DISCOUNT_LOCKED: ["This business has paid a plan invoice, so its setup discount can't change. Use an offer instead. Nothing was changed.", 409],
  OFFER_HELD: ["This business holds an offer, and only one discount can be used at a time. Nothing was changed.", 409],
  ONE_PER_YEAR: ["This business used an offer in the last 12 months. Only one discount a year can be used. Nothing was changed.", 409],
  NOT_DRAFT: ["A code can be generated only while the offer is a draft. Nothing was changed.", 409],
  NO_CODE: ["This offer has no code. Nothing was changed.", 409],
  NOTE_REQUIRED: ["Say why the code is being turned off, in 5 to 500 characters. Nothing was changed.", 400],
  NO_PLAN: ["This business has no plan saved yet, so there is nothing to compare.", 409],
  CUSTOM_IS_QUOTED: ["Custom is priced per business. Save it from the plan step instead.", 400],
  DRAFT_EXISTS: ["A price list draft is already open. Finish or discard it first. Nothing was changed.", 409],
  CONFIRM_MISMATCH: ["Type the version exactly to confirm. Nothing was changed.", 400],
  REVIEW_STALE: ["The draft changed after this review. Review it again before publishing. Nothing was changed.", 409],
  PENDING_REQUEST_EXISTS: ["A Custom price is already waiting for approval. Confirm that the new one replaces it. Nothing was changed.", 409],
  APPROVER_ONLY: ["Only an approver (a Zella Voice owner or an admin the owners chose) can approve this. Nothing was changed.", 403],
  SECOND_PERSON_REQUIRED: ["You asked for this, so someone else must approve it. Nothing was changed.", 403],
  // approving a Custom price (sql/zella_plan_step_guard.sql)
  CUSTOM_REASON_REQUIRED: ["These terms are now below the Custom minimum, so approving them needs a written reason (at least 5 characters). Nothing was changed.", 409],
  CHECKOUT_IN_PROGRESS: ["A Stripe payment for this business is still in progress, so its plan can't change yet. Try again once it finishes or expires. Nothing was changed.", 409],
  STRIPE_PLAN_MANAGED: ["This business now pays through Stripe, so its plan changes only through Stripe. Nothing was changed.", 409],
  DAILY_LIMIT_REACHED: ["You've entered the most discounts allowed in a day without the owner. Ask a Zella Voice owner. Nothing was changed.", 429],
};
export const DISCOUNT_SHOW = ["all", "discounted", "pending_approval", "differs", "no_plan"] as const;
export const DISCOUNT_DECISIONS = ["approve", "decline"] as const;
export const YEARLY_OFFER_RULES = ["refuse", "first_month_equivalent"] as const;
export const OFFER_CLAIM_STATUSES = ["all", "pending", "confirmed", "cancelled", "lapsed", "reversed", "failed"] as const;
export const PREVIEW_TIERS = ["core", "nova", "apex", "custom"] as const;
export const PREVIEW_INTERVALS = ["monthly", "yearly"] as const;
export const PRICE_SCOPES = ["new_only", "move_all"] as const;
export const DISCOUNT_NOTE_MAX = 500;
// the below-minimum reason, written with the request or by the approver: 5 to 500 characters (sql/zella_plan_step_guard.sql)
export const CUSTOM_REASON_MAX = 500;

// ---- Add-ons (sql/zella_business_addons.sql, owner decision O7) ----
// business_addons_quote is a read; setup_save_addons and business_addons_set write. All three run as the admin
// themselves: the database checks the permission and the two step sign in, applies every rule (what the plan allows,
// quantity limits), reads every price from the catalog and writes the audit row in its own transaction. Here only the
// shape is checked: a request names add-ons by code and quantity, never a price (O4). An extra phone number also names
// the numbers to ask for (AD2), one per number added, at most 10.
export const ADDON_CODE_RE = /^[a-z][a-z0-9_]{1,60}$/;
export const ADDONS_MAX_ITEMS = 60;
export const ADDON_QUANTITY_MAX = 1000;
export const ADDON_REASON = [5, 300] as const;
export const ADDON_NUMBERS_MAX = 10;
export const ADDONS_NOT_INSTALLED = "Add ons need the latest Zella Voice database update. Nothing was changed.";
// [words, HTTP status]; the code goes back too, and `addon` names the add-on a rule refused when there is one
export const ADDON_ERRORS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role can't do this (the quote needs billing.view; changing add ons needs billing.manage). Nothing was changed.", 403],
  MFA_REQUIRED: ["Enter the code from your authenticator app to continue.", 403],
  INVALID_INPUT: ["Something in the request wasn't valid. Reload the page and try again. Nothing was changed.", 400],
  REASON_REQUIRED: ["Say what the business asked for, in 5 to 300 characters. Nothing was changed.", 400],
  NOT_FOUND: ["That business or price list wasn't found. Reload the page. Nothing was changed.", 404],
  IDEMPOTENCY_CONFLICT: ["These add ons were already saved with different choices. Reload the page to see them. Nothing was changed.", 409],
  PLAN_REQUIRED: ["Save the business's plan first. Add ons depend on the plan. Nothing was changed.", 409],
  PLAN_NOT_IN_CATALOG: ["This business is on an older plan that isn't on the price list. Move it to Core, Nova, Apex or Custom first. Nothing was changed.", 409],
  BUSINESS_CLOSED: ["This business is cancelled, so its add ons can't change. Nothing was changed.", 409],
  NOT_IN_SETUP: ["This business is live. Change its add ons from the business page. Nothing was changed.", 409],
  UNKNOWN_ADDON: ["That add on isn't on the price list. Reload the page. Nothing was changed.", 400],
  NOT_SOLD_AS_ADDON: ["That's part of a plan, not an add on. AI call back comes with Apex and Custom. Nothing was changed.", 400],
  LOCATIONS_NOT_SOLD: ["Extra locations aren't offered yet. Nothing was changed.", 400],
  INCLUDED_IN_PLAN: ["The business's plan already includes that add on. Nothing was changed.", 409],
  NOT_AVAILABLE_ON_PLAN: ["That add on isn't available on the business's plan. Nothing was changed.", 409],
  CONTRACT_PRICED: ["On the Custom plan that add on is priced in the contract. Nothing was changed.", 409],
  ADDON_STRIPE_BILLED: ["This add on was paid for at sign up and Stripe bills it with the plan, so its quantity can't be changed. To stop it, set it to 0 on the business page. Nothing was changed.", 409],
  ADDON_STOP_SENT: ["The plan is changing, so this add on can't be kept right now. Try again once the change is done. Nothing was changed.", 409],
  PACK_ONE_OFF: ["Usage packs are one time purchases, not monthly add ons. Grant or buy a pack instead. Nothing was changed.", 409],
  QUANTITY_LIMIT: ["That's more than the business's plan allows for that add on. Nothing was changed.", 409],
  AUTOMATION_LIMIT: ["Core allows up to 2 automation packs or 4 single automations. Nothing was changed.", 409],
  PACK_LIMIT: ["That's more minute packs than the business's plan allows in a month. Nothing was changed.", 409],
  PACK_NOT_AVAILABLE_YET: ["That pack can't be granted yet. Nothing was changed.", 409],
  // AD2: each extra phone number added asks for a number order (a request only; another owner approves it)
  NUMBERS_REQUIRED: ["Choose one phone number for each extra number added. Nothing was changed.", 400],
  TELEPHONY_MANAGE_REQUIRED: ["Asking for phone numbers needs telephony.manage too. Nothing was changed.", 403],
  INVALID_NUMBER: ["One of the phone numbers isn't a valid number. Nothing was changed.", 400],
  ALREADY_OURS: ["One of the phone numbers is already a Zella Voice number. Choose another. Nothing was changed.", 409],
  BUSINESS_BEING_DELETED: ["This business is being deleted, so no phone number can be ordered for it. Nothing was changed.", 409],
  ORDER_OPEN: ["One of the phone numbers already has an open order. Choose another. Nothing was changed.", 409],
  KEY_REUSED: ["Reload the page and try again. Nothing was changed.", 409],
};

export const DOCUMENT_NOT_INSTALLED = "The Verification desk needs the latest Zella Voice database update. Nothing was changed.";

// Spam: what platform admins see. Masked senders, reasons and decisions; never message bodies, transcripts,
// recordings or the text of a business's internal notes.
const mask = (s: string) => !s || s === "unknown" ? "Unknown" : s.includes("@") ? `${s.split("@")[0].slice(0, 1)}…@${s.split("@")[1]}` : `…${s.slice(-4)}`;
// A platform block rule's value, read the same way for a typed rule and an incident's sender: an address is an email,
// "@domain" or "domain.com" a domain, else a phone number (its last 10 digits). null when it is none of those.
export function blockValue(raw: string): { value_type: string; value: string } | null {
  const v = String(raw ?? "").trim().toLowerCase();
  if (/^[^@\s]+@[^@\s]+\.[a-z]{2,}$/.test(v)) return { value_type: "email", value: v };
  if (/^@?[a-z0-9.-]+\.[a-z]{2,}$/.test(v)) return { value_type: "domain", value: v.replace(/^@/, "") };
  const digits = v.replace(/\D/g, "").slice(-10);
  return digits.length >= 7 ? { value_type: "phone", value: digits } : null;
}
// Block everywhere from an incident (owner, 20 Dec 2026): the rule's channel is the incident's; a web or other incident,
// or a sender that doesn't fit its channel, blocks every channel. null when the sender can't be blocked ("unknown").
export function incidentBlockTarget(channel: string, sender: string): { channel: string; value_type: string; value: string } | null {
  const s = String(sender ?? "").trim();
  if (!s || s.toLowerCase() === "unknown") return null;
  const b = blockValue(s);
  if (!b) return null;
  let ch = ["call", "sms", "email", "booking"].includes(channel) ? channel : "all";
  if ((b.value_type === "phone" && ch === "email") || (b.value_type !== "phone" && ["call", "sms"].includes(ch))) ch = "all";
  return { channel: ch, ...b };
}
const SPAM_POLICY_LIMITS: Record<string, [number, number]> = {
  repeat_call_limit: [2, 50], repeat_window_minutes: [5, 1440], sms_flood_limit: [3, 200], email_flood_limit: [3, 200],
  booking_daily_limit: [1, 20], medium_score: [10, 150], high_score: [20, 200], auto_restrict_hours: [1, 168],
  calls_per_hour_alert: [5, 10000], incidents_per_day_alert: [3, 1000], notify_cooldown_per_hour: [1, 60], retention_days: [30, 3650],
};

const KEY_RE = /^[a-z][a-z0-9_]{0,39}$/;
const ICON_RE = /^[a-z][a-z0-9_]{0,39}$/;
const FIELD_TYPES = ["text", "longtext", "number", "date", "datetime", "select", "phone", "bool"] as const;
const TONES = ["", "info", "success", "warning", "danger"] as const;

// The same normalised name zella_apply_crm_preset matches presets on.
export const normalise = (name: string) => name.toLowerCase().replace(/[^a-z]/g, "");

export function platformHandlers(admin: SupabaseClient, fields: Json, kit: PlatformKit, kitUser: string | null = null, kitRole: string | null = null, caller?: SupabaseClient) {
  const { text, bool, obj, requireId, InputError } = kit;

  const industryOf = async (id: string) => {
    const { data, error } = await admin.from("industries").select("id, name, slug").eq("id", id).maybeSingle();
    if (error) throw error;
    if (!data) throw new InputError("Industry not found", 404);
    return data;
  };

  // The preset this industry's businesses get, which other industries share it, and how many businesses use it.
  const presetFor = async (industry: { id: string; name: string }) => {
    const name = normalise(industry.name);
    const [{ data: presets, error }, { data: industries, error: indError }] = await Promise.all([
      admin.from("industry_crm_presets").select("key, match, config, updated_at").order("key"),
      admin.from("industries").select("id, name"),
    ]);
    if (error) throw error;
    if (indError) throw indError;
    const preset = (presets ?? []).find((p) => (p.match ?? []).includes(name)) ?? null;
    const sharedWith = preset
      ? (industries ?? []).filter((i) => i.id !== industry.id && (preset.match ?? []).includes(normalise(i.name))).map((i) => i.name)
      : [];
    return { preset, sharedWith, fallback: preset ? null : (presets ?? []).find((p) => p.key === "other") ?? null };
  };

  // previous: the record types this save replaces (the industry's own set, or the general set it is copied from).
  const cleanTypes = (input: unknown, previous: unknown) => {
    if (!Array.isArray(input)) throw new InputError("Record types are missing");
    if (input.length > 12) throw new InputError("An industry can have at most 12 record types");
    // A private field stays private (PRV-3): matched by record type key and field key, whatever the editor sent.
    // The database refuses anything else too (sql/zella_preset_field_privacy.sql).
    const wasPrivate = new Set((Array.isArray(previous) ? previous : []).flatMap((rt) => {
      const t = obj(rt);
      return (Array.isArray(t.fields) ? t.fields : []).map(obj).filter((f) => f.sensitive === true).map((f) => `${t.key}.${f.key}`);
    }));
    const seen = new Set<string>();
    return input.map((raw, n) => {
      const t = obj(raw);
      const key = text(t.key, 40);
      if (!KEY_RE.test(key)) throw new InputError(`Record type ${n + 1}: the key must be lower case letters, numbers and _`);
      if (seen.has(key)) throw new InputError(`Two record types use the key "${key}"`);
      seen.add(key);
      const singular = text(t.singular, 60);
      const plural = text(t.plural, 60);
      if (!singular || !plural) throw new InputError(`${key}: enter the singular and plural names`);
      const icon = text(t.icon, 40) || "folder";
      if (!ICON_RE.test(icon)) throw new InputError(`${plural}: the icon must be a Material Symbols name, like table_restaurant`);

      const fieldKeys = new Set<string>();
      const fieldsIn = Array.isArray(t.fields) ? t.fields : [];
      if (fieldsIn.length > 30) throw new InputError(`${plural}: at most 30 fields`);
      const fieldList = fieldsIn.map((rf) => {
        const f = obj(rf);
        const fkey = text(f.key, 40);
        if (!KEY_RE.test(fkey)) throw new InputError(`${plural}: every field needs a key of lower case letters, numbers and _`);
        if (fieldKeys.has(fkey)) throw new InputError(`${plural}: two fields use the key "${fkey}"`);
        fieldKeys.add(fkey);
        const label = text(f.label, 60);
        if (!label) throw new InputError(`${plural}: every field needs a label`);
        const type = text(f.type, 20);
        if (!FIELD_TYPES.includes(type as typeof FIELD_TYPES[number])) throw new InputError(`${plural} > ${label}: choose a field type`);
        const field: Json = { key: fkey, label, type };
        if (type === "select") {
          const options = (Array.isArray(f.options) ? f.options : []).map((o) => text(o, 60)).filter(Boolean).slice(0, 30);
          if (!options.length) throw new InputError(`${plural} > ${label}: a choice field needs at least one option`);
          field.options = [...new Set(options)];
        }
        if (bool(f.required, false)) field.required = true;
        if (bool(f.unique, false)) field.unique = true;
        if ("sensitive" in f && typeof f.sensitive !== "boolean") throw new InputError(`${plural} > ${label}: private must be true or false`);
        if (f.sensitive === true || wasPrivate.has(`${key}.${fkey}`)) field.sensitive = true;
        return field;
      });

      const statusKeys = new Set<string>();
      const statuses = (Array.isArray(t.statuses) ? t.statuses : []).slice(0, 12).map((rs) => {
        const s = obj(rs);
        const skey = text(s.key, 40);
        if (!KEY_RE.test(skey)) throw new InputError(`${plural}: every status needs a key of lower case letters, numbers and _`);
        if (statusKeys.has(skey)) throw new InputError(`${plural}: two statuses use the key "${skey}"`);
        statusKeys.add(skey);
        const label = text(s.label, 40);
        if (!label) throw new InputError(`${plural}: every status needs a label`);
        const tone = text(s.tone, 10);
        return { key: skey, label, tone: TONES.includes(tone as typeof TONES[number]) ? tone : "" };
      });
      if (!statuses.length) throw new InputError(`${plural}: add at least one status`);
      const closed = (Array.isArray(t.closed_statuses) ? t.closed_statuses : []).map((c) => text(c, 40)).filter((c) => statusKeys.has(c));
      const columns = (Array.isArray(t.columns) ? t.columns : []).map((c) => text(c, 40)).filter((c) => fieldKeys.has(c)).slice(0, 6);

      return {
        key, singular, plural, icon,
        title_label: text(t.title_label, 40) || "Name",
        link_person: bool(t.link_person, true),
        notice: text(t.notice, 500) || null,
        fields: fieldList, statuses, closed_statuses: [...new Set(closed)], columns: [...new Set(columns)],
      };
    });
  };

  const industryRecordsGet = async () => {
    const industry = await industryOf(requireId(fields.industryId, "industry"));
    const { preset, sharedWith, fallback } = await presetFor(industry);
    const source = preset ?? fallback;
    const { count, error } = await admin.from("businesses").select("id", { count: "exact", head: true }).eq("industry_id", industry.id);
    if (error) throw error;
    return {
      industryId: industry.id, presetKey: preset?.key ?? null, usesGeneral: !preset, sharedWith,
      types: obj(source?.config).types ?? [], updatedAt: preset?.updated_at ?? null,
      // the general set's version while this industry uses it, so a save can tell that the set it copies changed
      generalUpdatedAt: preset ? null : fallback?.updated_at ?? null, businesses: count ?? 0,
    };
  };

  const industryRecordsSave = async () => {
    const industry = await industryOf(requireId(fields.industryId, "industry"));
    const { preset, fallback } = await presetFor(industry);
    const types = cleanTypes(fields.types, obj((preset ?? fallback)?.config).types);
    // The database's refusal (a private field made ordinary), in words.
    const refused = (error: { message?: string }) => /PRIVATE_FIELD_STAYS_PRIVATE/.test(error?.message ?? "")
      ? new InputError("A private field must stay private. Reload the page and try again.", 409) : error;
    const changedMeanwhile = () => new InputError("Someone changed these record types while you were saving. Reload the page and try again.", 409);
    // The version the editor loaded (industry_records_get's updatedAt, null for the general set). When it is sent, a
    // save from a page loaded before someone else's save is refused, even though this save reads the newer row.
    const version = (name: string) => {
      const loaded = fields[name];
      if (loaded !== null && (typeof loaded !== "string" || loaded.length > 40 || Number.isNaN(Date.parse(loaded)))) throw new InputError(`${name} must be a time or null`);
      return loaded;
    };
    if (fields.updatedAt !== undefined && version("updatedAt") !== (preset?.updated_at ?? null)) throw changedMeanwhile();
    // An industry on the general set copies it: the general set's version the editor loaded (generalUpdatedAt) must
    // still be the one read here, or the copy would carry types from before someone else's change (CodeAnt, PR #264).
    if (fields.generalUpdatedAt !== undefined) {
      const loaded = version("generalUpdatedAt");
      if (!preset && loaded !== (fallback?.updated_at ?? null)) throw changedMeanwhile();
    }
    if (preset) {
      const before = obj(preset.config).types ?? [];
      // Written only over the copy this save read (never over a change saved in between), with a newer time.
      const now = new Date(Math.max(Date.now(), Date.parse(preset.updated_at) + 1)).toISOString();
      const { data: written, error } = await admin.from("industry_crm_presets").update({ config: { ...obj(preset.config), types }, updated_at: now })
        .eq("key", preset.key).eq("updated_at", preset.updated_at).select("key");
      if (error) throw refused(error);
      if (!written?.length) throw changedMeanwhile();
      return { industryId: industry.id, presetKey: preset.key, created: false, before: (before as Json[]).map((t) => t.key), after: types.map((t) => t.key) };
    }
    // This industry used the general set; it now gets its own, matched on its name like every other preset.
    const base = (industry.slug || normalise(industry.name)).replace(/-/g, "_").replace(/[^a-z0-9_]/g, "") || "industry";
    const name = normalise(industry.name);
    const { data: taken, error: takenError } = await admin.from("industry_crm_presets").select("key, match").like("key", `${base}%`);
    if (takenError) throw takenError;
    // Someone else gave this industry its own set since this save read the general one.
    if ((taken ?? []).some((r) => (r.match ?? []).includes(name))) throw changedMeanwhile();
    const used = new Set((taken ?? []).map((r) => r.key));
    let key = base;
    for (let n = 2; used.has(key); n++) key = `${base}_${n}`;
    // Checked and written in one step by the database: the general set's row is locked, its version compared with the
    // one the editor loaded (or, from an older editor, the one this save read), and the copy written only if it is the
    // same (CodeAnt, PR #264).
    const general = fields.generalUpdatedAt !== undefined ? fields.generalUpdatedAt : (fallback?.updated_at ?? null);
    const { data: copied, error } = await admin.rpc("zella_industry_preset_copy",
      { p_key: key, p_match: [name], p_config: { types }, p_general_updated_at: general });
    // another first save took the same key at the same moment: the same answer as any change saved in between
    if ((error as { code?: string } | null)?.code === "23505") throw changedMeanwhile();
    if (error) throw refused(error);
    if (copied !== "ok") throw changedMeanwhile();
    return { industryId: industry.id, presetKey: key, created: true, before: [], after: types.map((t) => t.key) };
  };

  const businessRecordsGet = async () => {
    const businessId = requireId(fields.businessId);
    const { data: business, error: bizError } = await admin.from("businesses").select("id, onboarding_status").eq("id", businessId).maybeSingle();
    if (bizError) throw bizError;
    if (!business) throw new InputError("Business not found", 404);
    const read = () => admin.from("crm_record_types").select("key, singular, plural, icon, enabled, position, preset_key").eq("business_id", businessId).order("position");
    const { data, error } = await read();
    if (error) throw error;
    // Reading never changes the business (this action only needs businesses.view). A finished business whose CRM
    // hasn't been opened yet has no types; the admin can add its industry's types with business_records_save
    // (applyPreset), which needs businesses.manage and is audited, or the CRM adds them when it is first opened.
    const presetPending = !data?.length && ["testing", "ready", "active", "paused"].includes(business.onboarding_status);
    // one exact count per type (a business has a handful of types): reading the rows themselves stops at the server's
    // row limit and undercounts a big business (CodeAnt on #816, UX-1)
    const counts = new Map<string, number>();
    await Promise.all((data ?? []).map(async (t) => {
      const { count, error: recError } = await admin.from("crm_records").select("id", { count: "exact", head: true })
        .eq("business_id", businessId).eq("type_key", t.key);
      if (recError) throw recError;
      counts.set(t.key, count ?? 0);
    }));
    return { businessId, status: business.onboarding_status, presetPending, types: (data ?? []).map((t) => ({ ...t, records: counts.get(t.key) ?? 0 })) };
  };

  const businessRecordsSave = async () => {
    const businessId = requireId(fields.businessId);
    const input = obj(fields.enabled);
    if (fields.applyPreset === true) {
      const { data: business, error: bizError } = await admin.from("businesses").select("id").eq("id", businessId).maybeSingle();
      if (bizError) throw bizError;
      if (!business) throw new InputError("Business not found", 404);
      // the industry's record types for a business that has none yet (the same step the CRM takes when first opened)
      const { data: existing, error: exError } = await admin.from("crm_record_types").select("key").eq("business_id", businessId).limit(1);
      if (exError) throw exError;
      if (existing?.length) throw new InputError("This business already has record types");
      const { data: count, error: applyError } = await admin.rpc("zella_apply_crm_preset", { p_business_id: businessId });
      if (applyError) throw applyError;
      if (typeof count !== "number" || count < 1) throw new InputError("No record types were available to apply");
      return { businessId, changes: [{ applied_preset: true, count }] };
    }
    const { data: current, error } = await admin.from("crm_record_types").select("key, enabled").eq("business_id", businessId);
    if (error) throw error;
    const now = new Date().toISOString();
    const changes: Json[] = [];
    for (const t of current ?? []) {
      if (!(t.key in input)) continue;
      const enabled = bool(input[t.key], t.enabled);
      if (enabled === t.enabled) continue;
      // Switching a type off hides it in the CRM; its records are kept.
      const { error: upError } = await admin.from("crm_record_types").update({ enabled, updated_at: now }).eq("business_id", businessId).eq("key", t.key);
      if (upError) throw upError;
      changes.push({ key: t.key, enabled });
    }
    return { businessId, changes };
  };

  const documentsQueue = async () => {
    const status = text(fields.status, 20) || "pending_review";
    if (!["pending_review", "verified", "rejected", "all"].includes(status)) throw new InputError("Unknown status filter");
    let query = admin.from("business_verification_documents")
      .select("id, business_id, kind, file_name, mime_type, size_bytes, status, review_note, created_at, reviewed_at")
      .neq("status", "replaced").order("created_at", { ascending: status === "pending_review" }).limit(200);
    if (status !== "all") query = query.eq("status", status);
    // BIZ-31: "Review" on a business's page opens the queue for that business only
    const businessId = fields.businessId ? requireId(fields.businessId) : null;
    if (businessId) query = query.eq("business_id", businessId);
    const { data, error } = await query;
    if (error) {
      if (missingTable(error)) return { available: false, documents: [], bucket: DOCUMENT_BUCKET };
      throw error;
    }
    const ids = [...new Set((data ?? []).map((d) => d.business_id))];
    const { data: names, error: nameError } = ids.length
      ? await admin.from("businesses").select("id, name, onboarding_status").in("id", ids)
      : { data: [], error: null };
    if (nameError) throw nameError;
    const byId = new Map((names ?? []).map((b) => [b.id, b]));
    let countQuery = admin.from("business_verification_documents").select("status").neq("status", "replaced");
    if (businessId) countQuery = countQuery.eq("business_id", businessId);
    const { data: counts, error: countError } = await countQuery;
    if (countError) throw countError;
    const totals: Record<string, number> = { pending_review: 0, verified: 0, rejected: 0 };
    for (const c of counts ?? []) totals[c.status] = (totals[c.status] ?? 0) + 1;
    return {
      available: true, totals, bucket: DOCUMENT_BUCKET, businessId,
      documents: (data ?? []).map((d) => ({ ...d, business_name: byId.get(d.business_id)?.name ?? "Deleted business", business_status: byId.get(d.business_id)?.onboarding_status ?? null })),
    };
  };

  // The database's code, in words, with the code kept on the error (index.ts sends it as `code`).
  const documentError = (error: { message?: string; code?: string }) => {
    const code = Object.keys(DOCUMENT_ERRORS).find((c) => (error.message ?? "").includes(c));
    if (!code) return error;
    return Object.assign(new InputError(DOCUMENT_ERRORS[code][0], DOCUMENT_ERRORS[code][1]), { code });
  };
  const needCaller = () => {
    if (!caller) throw new InputError("Not available", 500);
    return caller;
  };

  // One page of documents (or of businesses missing one) with exact totals. A database without the function answers
  // { available: false }, so the screen can read documents_queue instead.
  const documentsPage = async () => {
    const status = fields.status === undefined || fields.status === "" ? "pending_review" : text(fields.status, 20);
    if (!(DOCUMENT_PAGE_STATUSES as readonly string[]).includes(status)) throw new InputError("Unknown status filter");
    const p: Json = { status };
    if (fields.businessId !== undefined && fields.businessId !== null && fields.businessId !== "") p.businessId = requireId(fields.businessId);
    Object.assign(p, pageAndSize(fields, DOCUMENT_PAGE_SIZES));
    const { data, error } = await needCaller().rpc("zella_admin_documents_page", { p });
    if (error?.code === "PGRST202") return { available: false };
    if (error) throw documentError(error);
    return { available: true, ...obj(data) };
  };

  // Verify or reject one document, against the status the reviewer saw. The rules (all three checks to verify, a
  // reason of 10 to 500 characters to reject, STALE, REPLACED) are the database's; here only the shape is checked.
  const documentDecide = async () => {
    const documentId = requireId(fields.documentId, "document");
    const decision = text(fields.decision, 10);
    if (!["verify", "reject"].includes(decision)) throw new InputError("Choose verify or reject");
    const expected = text(fields.expectedStatus, 20);
    if (!["pending_review", "verified", "rejected"].includes(expected)) throw new InputError("Reload the document and try again");
    if (fields.reason !== undefined && fields.reason !== null && typeof fields.reason !== "string") throw new InputError("The reason must be text");
    const reason = typeof fields.reason === "string" ? fields.reason.trim() : "";
    if (reason.length > DOCUMENT_REASON_MAX) throw new InputError(`Keep the reason to ${DOCUMENT_REASON_MAX} characters`);
    const raw = fields.checks ?? {};
    if (typeof raw !== "object" || Array.isArray(raw)) throw new InputError("The checklist wasn't valid");
    const checks: Json = {};
    for (const [k, v] of Object.entries(raw as Json)) {
      if (!(DOCUMENT_CHECKS as readonly string[]).includes(k) || typeof v !== "boolean") throw new InputError("The checklist wasn't valid");
      checks[k] = v;
    }
    const { data, error } = await needCaller().rpc("zella_admin_document_decide", {
      p_document_id: documentId, p_decision: decision, p_reason: reason || null, p_checks: checks, p_expected_status: expected,
    });
    if (error?.code === "PGRST202") throw Object.assign(new InputError(DOCUMENT_NOT_INSTALLED, 503), { code: "NOT_INSTALLED" });
    if (error) throw documentError(error);
    return data;
  };

  const plansError = (error: { message?: string; code?: string }) => {
    const code = Object.keys(PLANS_ERRORS).find((c) => (error.message ?? "").includes(c));
    if (!code) return error;
    return Object.assign(new InputError(PLANS_ERRORS[code][0], PLANS_ERRORS[code][1]), { code });
  };
  // One of the allowed words, or the default when absent or empty; anything else is refused.
  const oneOf = (v: unknown, allowed: readonly string[], fallback: string | null, label: string) => {
    if (v === undefined || v === null || v === "") return fallback;
    if (typeof v !== "string" || !allowed.includes(v)) throw new InputError(`Unknown ${label}`);
    return v;
  };
  const pageFields = (p: Json) => {
    if (fields.search !== undefined && fields.search !== null && typeof fields.search !== "string") throw new InputError("The search must be text");
    const search = typeof fields.search === "string" ? fields.search.trim() : "";
    if (search.length > PLANS_SEARCH_MAX) throw new InputError(`Keep the search to ${PLANS_SEARCH_MAX} characters`);
    if (search) p.search = search;
    return Object.assign(p, pageAndSize(fields, PLANS_PAGE_SIZES));
  };
  const pageRead = async (fn: string, p: Json) => {
    const { data, error } = await needCaller().rpc(fn, { p });
    if (error?.code === "PGRST202") return { available: false };
    if (error) throw plansError(error);
    return { available: true, ...obj(data) };
  };

  // One page of business plans (or of the shared plans) with exact totals. A database without the function answers
  // { available: false }, so the screen can read business_plans_list and plans_list instead.
  const plansPage = async () => {
    const p: Json = { view: oneOf(fields.view, PLANS_VIEWS, "business", "view"), plan: oneOf(fields.plan, PLANS_PLAN_FILTERS, "any", "plan filter") };
    const tier = oneOf(fields.tier, PLANS_TIERS, null, "tier");
    if (tier) p.tier = tier;
    const subscription = oneOf(fields.subscription, PLANS_SUBSCRIPTIONS, null, "subscription status");
    if (subscription) p.subscription = subscription;
    return pageRead("zella_admin_plans_page", pageFields(p));
  };

  // One page of offers and promotions with exact totals.
  const offersPage = async () => {
    const p: Json = { status: oneOf(fields.status, OFFER_STATUSES, "all", "offer status") };
    const type = oneOf(fields.type, OFFER_TYPES, null, "offer type");
    if (type) p.type = type;
    return pageRead("zella_admin_offers_page", pageFields(p));
  };

  const pricingError = (error: { message?: string; code?: string }) => {
    const code = Object.keys(PRICING_ERRORS).find((c) => (error.message ?? "").includes(c));
    if (!code) return error;
    return Object.assign(new InputError(PRICING_ERRORS[code][0], PRICING_ERRORS[code][1]), { code });
  };
  const pricingCall = async (fn: string, args: Json) => {
    const { data, error } = await needCaller().rpc(fn, args);
    if (error?.code === "PGRST202") return { available: false };
    if (error) throw pricingError(error);
    return { available: true, ...obj(data) };
  };
  // The whole price list: plans, add-ons and packs, overage, automations (bounded by the catalog, one answer).
  const pricingCatalog = () => pricingCall("zella_admin_pricing_catalog", {});
  const businessPlanPricing = async () => await pricingCall("zella_admin_plan_pricing", { p_business_id: requireId(fields.businessId) });
  // P3: any admin with billing.manage may enter any percent; the key makes a retried save answer the first result.
  const planDiscountSave = async () => {
    const businessId = requireId(fields.businessId);
    const bp = fields.discountBp;
    if (typeof bp !== "number" || !Number.isInteger(bp) || bp < 0 || bp > DISCOUNT_BP_MAX) {
      throw new InputError("The discount must be a whole number of basis points from 0 to 10000 (0% to 100%)");
    }
    const key = typeof fields.idempotencyKey === "string" ? fields.idempotencyKey.trim() : "";
    if (!/^[A-Za-z0-9._:-]{8,100}$/.test(key)) throw new InputError("Reload the page and try again");
    const { data, error } = await needCaller().rpc("zella_admin_plan_discount_set", { p_business_id: businessId, p_percent_bp: bp, p_idempotency_key: key });
    // a write never answers "not available" as if it were fine: the discount was not saved
    if (error?.code === "PGRST202") throw Object.assign(new InputError(PRICING_NOT_INSTALLED, 503), { code: "NOT_INSTALLED" });
    if (error) throw pricingError(error);
    return obj(data);
  };

  // Every business's discount and price against the price list, one page with exact totals.
  const businessPricingPage = async () => {
    const p: Json = { show: oneOf(fields.show, DISCOUNT_SHOW, "all", "filter") };
    const { data, error } = await needCaller().rpc("zella_admin_business_pricing_page", { p: pageFields(p) });
    if (error?.code === "PGRST202") return { available: false };
    if (error) throw pricingError(error);
    return { available: true, ...obj(data) };
  };
  const effectivePlanPrice = async () => await pricingCall("zella_admin_effective_plan_price", { p_business_id: requireId(fields.businessId) });
  const discountPolicy = () => pricingCall("zella_admin_discount_policy", {});
  // a write never answers "not available" as if it were fine
  const pricingWrite = async (fn: string, args: Json) => {
    const { data, error } = await needCaller().rpc(fn, args);
    if (error?.code === "PGRST202") throw Object.assign(new InputError(PRICING_NOT_INSTALLED, 503), { code: "NOT_INSTALLED" });
    if (error) throw pricingError(error);
    return obj(data);
  };
  const discountPolicySave = async () => {
    const p: Json = {};
    for (const [field, key] of [["offerWithSetupDiscount", "offer_with_setup_discount"], ["setupCountsOnePerYear", "setup_counts_one_per_year"],
                                ["offerApprovalAtOffer", "offer_approval_at_offer"], ["foreverOffersAllowed", "forever_offers_allowed"]] as const) {
      if (fields[field] === undefined) continue;
      if (typeof fields[field] !== "boolean") throw new InputError("Each rule is on or off");
      p[key] = fields[field];
    }
    for (const [field, key, min, max] of [["approvalAboveBp", "approval_above_bp", 0, DISCOUNT_BP_MAX], ["approvalExpireDays", "approval_expire_days", 1, 90],
                                          ["adminDailyDiscountLimit", "admin_daily_discount_limit", 0, 1000]] as const) {
      if (fields[field] === undefined) continue;
      const n = fields[field];
      if (typeof n !== "number" || !Number.isInteger(n) || n < min || n > max) throw new InputError(`That number must be a whole number from ${min} to ${max}`);
      p[key] = n;
    }
    if (fields.yearlyOfferRule !== undefined) p.yearly_offer_rule = oneOf(fields.yearlyOfferRule, YEARLY_OFFER_RULES, null, "yearly offer rule");
    if (!Object.keys(p).length) throw new InputError("Nothing to change");
    return await pricingWrite("zella_admin_discount_policy_save", { p });
  };
  const discountDecide = async () => {
    const id = requireId(fields.approvalId, "approval");
    const decision = oneOf(fields.decision, DISCOUNT_DECISIONS, null, "decision");
    if (!decision) throw new InputError("Choose approve or decline");
    if (fields.note !== undefined && fields.note !== null && typeof fields.note !== "string") throw new InputError("The note must be text");
    const note = typeof fields.note === "string" ? fields.note.trim() : "";
    if (note.length > DISCOUNT_NOTE_MAX) throw new InputError(`Keep the note to ${DISCOUNT_NOTE_MAX} characters`);
    return await pricingWrite("zella_admin_discount_decide", { p_id: id, p_decision: decision, p_note: note || null });
  };

  // sql/zella_discount_controls.sql: report, claims, codes, plan change preview, support's view
  const discountReport = () => pricingCall("zella_admin_discount_report", {});
  const offerClaimsPage = async () => {
    const p: Json = { offer_id: requireId(fields.offerId, "offer"), status: oneOf(fields.status, OFFER_CLAIM_STATUSES, "all", "claim status"),
      ...pageAndSize(fields, PLANS_PAGE_SIZES) };
    return await pricingCall("zella_admin_offer_claims_page", { p });
  };
  const offerCodeGenerate = async () => await pricingWrite("zella_admin_offer_code_generate", { p_offer_id: requireId(fields.offerId, "offer") });
  const offerCodeSwitch = async () => {
    const offerId = requireId(fields.offerId, "offer");
    if (typeof fields.enabled !== "boolean") throw new InputError("Say whether the code is on or off");
    const note = typeof fields.note === "string" ? fields.note.trim() : "";
    if (!fields.enabled && (note.length < 5 || note.length > DISCOUNT_NOTE_MAX)) throw new InputError("Say why the code is being turned off, in 5 to 500 characters");
    return await pricingWrite("zella_admin_offer_code_switch", { p_offer_id: offerId, p_enabled: fields.enabled, p_note: note || null });
  };
  const planChangePreview = async () => {
    const businessId = requireId(fields.businessId);
    const tier = oneOf(fields.tier, PREVIEW_TIERS, null, "plan");
    const interval = oneOf(fields.interval, PREVIEW_INTERVALS, null, "billing interval");
    if (!tier || !interval) throw new InputError("Choose the plan and how often it's billed");
    return await pricingCall("zella_admin_plan_change_preview", { p_business_id: businessId, p_tier: tier, p_interval: interval });
  };
  const businessBillingView = async () => await pricingCall("zella_admin_business_billing_view", { p_business_id: requireId(fields.businessId) });

  // sql/zella_pricing_versions.sql: the owner edits the price list (O5)
  const versionOf = (v: unknown) => {
    if (typeof v !== "string" || !/^v[0-9]{1,4}$/.test(v)) throw new InputError("Choose a price list version");
    return v;
  };
  const pricingReview = async () => await pricingCall("zella_admin_pricing_review", { p_version: versionOf(fields.version) });
  const pricingHistory = () => pricingCall("zella_admin_pricing_history", {});
  const pricingDraftCreate = async () => {
    const note = typeof fields.note === "string" ? fields.note.trim() : "";
    if (note.length > DISCOUNT_NOTE_MAX) throw new InputError(`Keep the note to ${DISCOUNT_NOTE_MAX} characters`);
    return await pricingWrite("zella_admin_pricing_draft_create", { p_note: note || null });
  };
  const pricingDraftSave = async () => {
    const plans = obj(fields.plans);
    if (!Object.keys(plans).length) throw new InputError("Nothing to change");
    return await pricingWrite("zella_admin_pricing_draft_save", { p_version: versionOf(fields.version), p: { plans } });
  };
  const pricingDraftDiscard = async () => await pricingWrite("zella_admin_pricing_draft_discard", { p_version: versionOf(fields.version) });
  const pricingPublish = async () => {
    const version = versionOf(fields.version);
    const scope = oneOf(fields.scope, PRICE_SCOPES, "new_only", "publish scope");
    let when: string | null = null;
    if (fields.scheduledFor !== undefined && fields.scheduledFor !== null) {
      const t = typeof fields.scheduledFor === "string" ? Date.parse(fields.scheduledFor) : NaN;
      if (!Number.isFinite(t)) throw new InputError("Choose a valid date and time");
      when = new Date(t).toISOString();
    }
    // publication is bound to what was reviewed (owner decision, 4 Dec 2026): the review's hash, checked again by the database
    if (typeof fields.reviewHash !== "string" || !/^[0-9a-f]{32}$/.test(fields.reviewHash)) throw new InputError("Review the draft before publishing it");
    return await pricingWrite("zella_admin_pricing_publish", { p_version: version, p_scope: scope, p_scheduled_for: when,
      p_confirm: typeof fields.confirm === "string" ? fields.confirm : null, p_review_hash: fields.reviewHash });
  };
  const pricingRestore = async () => await pricingWrite("zella_admin_pricing_restore", { p_version: versionOf(fields.version), p_confirm: typeof fields.confirm === "string" ? fields.confirm : null });

  // R1: approvers
  const customPlanDecide = async () => {
    const id = requireId(fields.requestId, "request");
    const decision = oneOf(fields.decision, DISCOUNT_DECISIONS, null, "decision");
    if (!decision) throw new InputError("Choose approve or decline");
    const note = typeof fields.note === "string" ? fields.note.trim() : "";
    if (note.length > DISCOUNT_NOTE_MAX) throw new InputError(`Keep the note to ${DISCOUNT_NOTE_MAX} characters`);
    // the approver's written reason (owner, 4 Dec 2026, option A): sent only when written, 500 characters at most;
    // the database decides whether one is needed (CUSTOM_REASON_REQUIRED) and keeps it with who wrote it
    if (fields.reason !== undefined && fields.reason !== null && typeof fields.reason !== "string") throw new InputError("The reason must be text");
    const reason = typeof fields.reason === "string" ? fields.reason.trim() : "";
    // counted in characters, as the database's length() counts them, never UTF-16 units (CodeAnt on #227)
    if ([...reason].length > CUSTOM_REASON_MAX) throw new InputError(`Keep the reason to ${CUSTOM_REASON_MAX} characters`);
    return await pricingWrite("zella_admin_custom_plan_decide", reason
      ? { p_id: id, p_decision: decision, p_note: note || null, p_reason: reason }
      : { p_id: id, p_decision: decision, p_note: note || null });
  };
  const approvalsPage = async () => await pricingCall("zella_admin_approvals_page", { p: pageAndSize(fields, PLANS_PAGE_SIZES) });
  const approverGrant = async () => {
    const userId = requireId(fields.userId, "admin");
    if (typeof fields.approver !== "boolean") throw new InputError("Say whether this admin may approve");
    const note = typeof fields.note === "string" ? fields.note.trim() : "";
    if (note.length > DISCOUNT_NOTE_MAX) throw new InputError(`Keep the note to ${DISCOUNT_NOTE_MAX} characters`);
    return await pricingWrite("zella_admin_approver_grant", { p_user_id: userId, p_grant: fields.approver, p_note: note || null });
  };

  // ---- Add-ons. A list of { code, quantity } with nothing else in it (SEC-13), plus { numbers } on extra_phone_number;
  // min is 1 for a full list, 0 for changes.
  const addonItems = (v: unknown, min: number, label: string) => {
    if (!Array.isArray(v) || v.length > ADDONS_MAX_ITEMS) throw new InputError(`${label} must be a list of at most ${ADDONS_MAX_ITEMS} add-ons`);
    const seen = new Set<string>();
    return v.map((item) => {
      const o = obj(item);
      const keys = Object.keys(o);
      const { code, quantity, numbers } = o as { code?: unknown; quantity?: unknown; numbers?: unknown };
      if (keys.some((k) => !["code", "quantity", "numbers"].includes(k)) || typeof code !== "string" || !ADDON_CODE_RE.test(code) || seen.has(code) ||
          typeof quantity !== "number" || !Number.isInteger(quantity) || quantity < min || quantity > ADDON_QUANTITY_MAX) {
        throw new InputError(`Each add-on needs only a code and a whole quantity from ${min} to ${ADDON_QUANTITY_MAX}, each code once`);
      }
      seen.add(code);
      if (numbers === undefined) return { code, quantity };
      if (code !== "extra_phone_number" || !Array.isArray(numbers) || numbers.length > ADDON_NUMBERS_MAX ||
          numbers.some((n) => typeof n !== "string" || n.length > 20) || new Set(numbers).size !== numbers.length) {
        throw new InputError(`Phone numbers go only with extra phone numbers: at most ${ADDON_NUMBERS_MAX}, each once`);
      }
      return { code, quantity, numbers };
    });
  };
  const addonKey = () => {
    const key = typeof fields.idempotencyKey === "string" ? fields.idempotencyKey.trim() : "";
    if (!/^[A-Za-z0-9._:-]{8,100}$/.test(key)) throw new InputError("Reload the page and try again");
    return key;
  };
  const addonError = (error: { message?: string; details?: string | null }) => {
    const message = (error.message ?? "").trim();
    const code = Object.keys(ADDON_ERRORS).find((c) => message === c) ?? Object.keys(ADDON_ERRORS).find((c) => message.includes(c));
    if (!code) return error;
    const addon = typeof error.details === "string" && ADDON_CODE_RE.test(error.details) ? error.details : null;
    return Object.assign(new InputError(ADDON_ERRORS[code][0], ADDON_ERRORS[code][1]), { code, ...(addon ? { addon } : {}) });
  };
  const addonWrite = async (fn: string, args: Json) => {
    const { data, error } = await needCaller().rpc(fn, args);
    // a write never answers "not available" as if it were fine: nothing was saved
    if (error?.code === "PGRST202") throw Object.assign(new InputError(ADDONS_NOT_INSTALLED, 503), { code: "NOT_INSTALLED" });
    if (error) throw addonError(error);
    return obj(data);
  };
  // the quote: a business's saved add-ons, or with `addons` a draft of every add-on as it would be (nothing written)
  const businessAddonsQuote = async () => {
    const args: Json = { p_business_id: requireId(fields.businessId) };
    if (fields.addons !== undefined && fields.addons !== null) args.p_selection = addonItems(fields.addons, 1, "addons");
    const { data, error } = await needCaller().rpc("zella_admin_addons_quote", args);
    if (error?.code === "PGRST202") return { available: false };
    if (error) throw addonError(error);
    return { available: true, ...obj(data) };
  };
  // the setup wizard's Add ons step: every add-on the business wants ([] = none); the database records the step
  const setupSaveAddons = async () => addonWrite("zella_admin_setup_save_addons", {
    p_business_id: requireId(fields.businessId), p_addons: addonItems(fields.addons, 1, "addons"), p_idempotency_key: addonKey(),
  });
  // the business page: only the add-ons named change (quantity 0 stops one), with the business's request as the reason
  const businessAddonsSet = async () => {
    const businessId = requireId(fields.businessId);
    const changes = addonItems(fields.changes, 0, "changes");
    if (changes.length === 0) throw new InputError("Choose at least one add-on to change");
    const reason = typeof fields.reason === "string" ? fields.reason.trim() : "";
    if (reason.length < ADDON_REASON[0] || reason.length > ADDON_REASON[1]) throw Object.assign(new InputError(ADDON_ERRORS.REASON_REQUIRED[0]), { code: "REASON_REQUIRED" });
    return addonWrite("zella_admin_business_addons_set", { p_business_id: businessId, p_changes: changes, p_reason: reason, p_idempotency_key: addonKey() });
  };

  const since = () => new Date(Date.now() - Math.min(365, Math.max(1, Number(fields.days) || 30)) * 864e5).toISOString();
  const spamMissing = (e: { code?: string; message?: string } | null) => missingTable(e);

  const spamAdminOverview = async () => {
    const from = since();
    const { data: rows, error } = await admin.from("spam_incidents").select("business_id, channel, status, risk_level, action, occurrences").gte("first_seen_at", from).limit(20000);
    if (error) { if (spamMissing(error)) return { available: false }; throw error; }
    const count = (f: (r: Json) => boolean) => (rows ?? []).filter(f).length;
    const byBiz = new Map<string, { total: number; high: number; open: number }>();
    for (const r of rows ?? []) {
      const b = byBiz.get(r.business_id) ?? { total: 0, high: 0, open: 0 };
      b.total += 1; if (r.risk_level === "high") b.high += 1; if (["new", "under_review", "escalated"].includes(r.status)) b.open += 1;
      byBiz.set(r.business_id, b);
    }
    const [{ data: businesses, error: bErr }, { data: settings, error: sErr }, { data: alerts, error: aErr }] = await Promise.all([
      admin.from("businesses").select("id, name, onboarding_status, suspended_at, cancelled_at"),
      admin.from("spam_settings").select("business_id, enabled, call_screening, updated_at"),
      admin.from("platform_alerts").select("id, kind, title, detail, business_id, occurrences, last_seen_at, status").in("kind", ["spam_flood", "call_volume_spike"]).neq("status", "resolved").order("last_seen_at", { ascending: false }).limit(50),
    ]);
    if (bErr) throw bErr;
    if (sErr) throw sErr;
    if (aErr) throw aErr;
    const names = new Map((businesses ?? []).map((b) => [b.id, b.name]));
    const settingBy = new Map((settings ?? []).map((x) => [x.business_id, x]));
    const live = (businesses ?? []).filter((b) => !b.cancelled_at);
    const confirmed = count((r) => r.status === "confirmed_spam");
    const fp = count((r) => r.status === "false_positive");
    return {
      available: true,
      totals: {
        incidents: rows?.length ?? 0, open: count((r) => ["new", "under_review", "escalated"].includes(r.status as string)), high: count((r) => r.risk_level === "high"),
        confirmed, false_positive: fp, blocked: count((r) => ["blocked", "restricted", "screened"].includes(r.action as string)),
        occurrences: (rows ?? []).reduce((n, r) => n + (r.occurrences ?? 0), 0),
        accuracy: confirmed + fp ? Math.round((confirmed / (confirmed + fp)) * 100) : null,
      },
      by_channel: Object.fromEntries(["call", "sms", "email", "booking", "web", "other"].map((c) => [c, count((r) => r.channel === c)])),
      top: [...byBiz.entries()].sort((a, b) => b[1].total - a[1].total).slice(0, 10).map(([id, v]) => ({ business_id: id, name: names.get(id) ?? "Deleted business", ...v })),
      coverage: live.map((b) => {
        const st = settingBy.get(b.id);
        return { business_id: b.id, name: b.name, status: b.onboarding_status, suspended: Boolean(b.suspended_at),
                 protection: st ? (st.enabled ? "on" : "off") : "default_on", call_screening: st?.call_screening ?? "flag", updated_at: st?.updated_at ?? null };
      }),
      alerts: (alerts ?? []).map((a) => ({ ...a, business_name: a.business_id ? names.get(a.business_id) ?? null : null })),
      policy: obj((await admin.from("platform_settings").select("value").eq("key", "spam_defaults").maybeSingle()).data?.value),
      automation: await spamAutomation(from),
    };
  };

  // The Spam Response workflow: is it on, what's waiting, when the dispatcher last called it. Counts only.
  const spamAutomation = async (from: string) => {
    const keys = ["spam_workflow_live", "spam_ai_live", "spam_ai_model", "spam_ai_monthly_limit", "n8n_base_url"];
    const [{ data: settings }, { data: queue, error: qErr }, { data: dispatch }] = await Promise.all([
      admin.from("platform_settings").select("key, value").in("key", keys),
      admin.from("spam_incidents").select("workflow_status, workflow_result").gte("first_seen_at", from).neq("workflow_status", "not_needed").limit(20000),
      admin.from("n8n_dispatch_state").select("last_triggered_at, triggers_total, consecutive_same").eq("workflow", "spam-response").maybeSingle(),
    ]);
    if (qErr) return { available: false };   // the workflow columns come with the current zella_spam_protection.sql
    const v = new Map((settings ?? []).map((x) => [x.key, x.value]));
    const by = (st: string) => (queue ?? []).filter((r) => r.workflow_status === st).length;
    return {
      available: true,
      live: v.get("spam_workflow_live") === true, ai_live: v.get("spam_ai_live") === true,
      ai_model: typeof v.get("spam_ai_model") === "string" ? v.get("spam_ai_model") : null,
      ai_monthly_limit: Number(v.get("spam_ai_monthly_limit") ?? 200),
      n8n_connected: typeof v.get("n8n_base_url") === "string" && Boolean(v.get("n8n_base_url")),
      queue: { pending: by("pending"), processing: by("processing"), done: by("done"), failed: by("failed"),
               ai_reviewed: (queue ?? []).filter((r) => obj(r.workflow_result).ai).length,
               fallback: (queue ?? []).filter((r) => obj(r.workflow_result).fallback_notified === true).length },
      last_run: dispatch?.last_triggered_at ?? null, runs_total: dispatch?.triggers_total ?? 0,
    };
  };

  const spamAdminAutomationSave = async () => {
    const input = obj(fields.automation);
    const { data: cur, error } = await admin.from("platform_settings").select("key, value").in("key", ["spam_workflow_live", "spam_ai_live", "spam_ai_monthly_limit"]);
    if (error) throw error;
    const before = Object.fromEntries((cur ?? []).map((x) => [x.key, x.value]));
    const next: Json = {};
    // Live switches must be real true/false values: anything else is refused, never read as "off".
    for (const [field, key] of [["live", "spam_workflow_live"], ["ai_live", "spam_ai_live"]] as const) {
      if (!(field in input)) continue;
      if (typeof input[field] !== "boolean") throw new InputError(`${field} must be true or false`);
      next[key] = input[field];
    }
    // Switching one ON sends real alerts or data to an outside service for every business. Owner decision R2: that
    // needs two people, so it is asked for and approved from Live switches (safety.ts, sql/zella_live_switches.sql,
    // whose guard refuses this write too). Switching off stays open to platform.configure, with an optional reason.
    const turningOn = (next.spam_workflow_live === true && before.spam_workflow_live !== true) || (next.spam_ai_live === true && before.spam_ai_live !== true);
    const reason = text(fields.reason, 300);
    if (turningOn) throw new InputError("Turning this on needs two people. Ask for it in Settings > Live switches, and an owner or an approving admin approves it.", 409);
    if ("ai_monthly_limit" in input) {
      const n = Math.round(Number(input.ai_monthly_limit));
      if (!Number.isFinite(n) || n < 0 || n > 10000) throw new InputError("AI reviews per business per month must be between 0 and 10000");
      next.spam_ai_monthly_limit = n;
    }
    if (!Object.keys(next).length) throw new InputError("Nothing to change");
    // A switch already in the state asked for is not written: the database guard refuses any write of true to a live
    // switch, even one that is on already, and that would undo the rest of this save too.
    for (const key of ["spam_workflow_live", "spam_ai_live"]) if (key in next && next[key] === before[key]) delete next[key];
    if (Object.keys(next).length) {
      const now = new Date().toISOString();
      const { error: upError } = await admin.from("platform_settings").upsert(Object.entries(next).map(([key, value]) => ({ key, value, updated_at: now })), { onConflict: "key" });
      if (upError) throw upError;
    }
    return { before, after: next, reason: reason || null };
  };

  const spamAdminIncidents = async () => {
    const page = Math.max(0, Math.floor(Number(fields.page) || 0));
    let q = admin.from("spam_incidents").select("id, business_id, channel, sender, risk_score, risk_level, reasons, action, status, occurrences, first_seen_at, last_seen_at", { count: "exact" })
      .gte("last_seen_at", since()).order("last_seen_at", { ascending: false }).range(page * 50, page * 50 + 49);
    const businessId = text(fields.businessId, 64);
    if (businessId) q = q.eq("business_id", requireId(businessId));
    for (const [key, allowed] of [["channel", ["call", "sms", "email", "booking", "web", "other"]], ["status", ["new", "under_review", "confirmed_spam", "false_positive", "resolved", "escalated"]], ["risk_level", ["high", "medium", "low"]]] as const) {
      const v = text(fields[key], 20);
      if (v) { if (!(allowed as readonly string[]).includes(v)) throw new InputError(`Unknown ${key}`); q = q.eq(key, v); }
    }
    const { data, error, count } = await q;
    if (error) { if (spamMissing(error)) return { available: false, rows: [], total: 0 }; throw error; }
    const ids = [...new Set((data ?? []).map((r) => r.business_id))];
    const { data: names } = ids.length ? await admin.from("businesses").select("id, name").in("id", ids) : { data: [] };
    const byId = new Map((names ?? []).map((b) => [b.id, b.name]));
    return { available: true, total: count ?? 0, page,
      rows: (data ?? []).map((r) => ({ ...r, sender: mask(r.sender), business_name: byId.get(r.business_id) ?? "Deleted business" })) };
  };

  const spamAdminIncident = async () => {
    const id = requireId(fields.incidentId, "incident");
    const [{ data: inc, error }, { data: events, error: evError }] = await Promise.all([
      admin.from("spam_incidents").select("id, business_id, channel, sender, risk_score, risk_level, reasons, action, status, occurrences, first_seen_at, last_seen_at").eq("id", id).maybeSingle(),
      admin.from("spam_incident_events").select("kind, actor, from_status, to_status, note, detail, created_at").eq("incident_id", id).order("created_at").limit(200),
    ]);
    if (error) throw error;
    if (evError) throw evError;
    if (!inc) throw new InputError("Incident not found", 404);
    // Notes are the business's own; platform admins see that a note exists, not what it says.
    return { incident: { ...inc, sender: mask(inc.sender) },
      events: (events ?? []).map((e) => ({ kind: e.kind, from_status: e.from_status, to_status: e.to_status, has_note: Boolean(e.note), by_team: Boolean(e.actor), created_at: e.created_at,
        detail: e.kind === "listed" || e.kind === "unlisted" ? { list: obj(e.detail).list, channel: obj(e.detail).channel } : {} })) };
  };

  const spamAdminPolicySave = async () => {
    const input = obj(fields.policy);
    const { data: cur, error } = await admin.from("platform_settings").select("value").eq("key", "spam_defaults").maybeSingle();
    if (error) throw error;
    const before = obj(cur?.value);
    const next: Json = { ...before };
    for (const [k, [lo, hi]] of Object.entries(SPAM_POLICY_LIMITS)) {
      if (!(k in input)) continue;
      const n = Math.round(Number(input[k]));
      if (!Number.isFinite(n) || n < lo || n > hi) throw new InputError(`${k.replace(/_/g, " ")} must be between ${lo} and ${hi}`);
      next[k] = n;
    }
    if (Number(next.medium_score) >= Number(next.high_score)) throw new InputError("The medium risk score must be below the high risk score");
    const { error: upError } = await admin.from("platform_settings").upsert({ key: "spam_defaults", value: next, updated_at: new Date().toISOString() }, { onConflict: "key" });
    if (upError) throw upError;
    return { before, after: next };
  };

  const spamAdminRuleAdd = async () => {
    const raw = text(fields.value, 254).toLowerCase();
    const channel = text(fields.channel, 10);
    if (!["call", "sms", "email", "booking", "all"].includes(channel)) throw new InputError("Choose a channel");
    const parsed = blockValue(raw);
    if (!parsed) throw new InputError("Enter a phone number, an email address or a domain");
    const type = parsed.value_type; const value = parsed.value;
    if ((type === "phone" && channel === "email") || (type !== "phone" && ["call", "sms"].includes(channel))) throw new InputError("Phone numbers go with calls or texts, and addresses with email");
    const reason = text(fields.reason, 300);
    if (!reason) throw new InputError("Give a reason: platform rules affect every business");
    const hours = fields.hours ? Math.round(Number(fields.hours)) : null;
    if (hours !== null && (!Number.isFinite(hours) || hours < 1 || hours > 8760)) throw new InputError("Duration must be 1 hour to 1 year");
    const { data, error } = await admin.from("spam_list_entries").insert({
      business_id: null, list: "block", channel, value_type: type, value, reason, source: "manual", created_by: kitUser,
      expires_at: hours ? new Date(Date.now() + hours * 3600e3).toISOString() : null,
    }).select("id, channel, value_type, value, reason, expires_at, created_at").single();
    if (error) { if (/duplicate|unique/i.test(error.message)) throw new InputError("That rule already exists", 409); throw error; }
    return { rule: data };
  };

  // Block everywhere from an incident (owner, 20 Dec 2026): the full sender is read here and never sent to the browser;
  // the rule comes back with its value masked. Idempotent: a live rule for the sender on this channel or every channel
  // is returned as it is (existing: true, no audit row); an expired one is ended and a new one added.
  const spamAdminIncidentBlock = async () => {
    const id = requireId(fields.incidentId, "incident");
    const reason = text(fields.reason, 300);
    if (reason.length < 3) throw new InputError("Give a reason (3 to 300 characters): platform rules affect every business");
    const hours = fields.hours ? Math.round(Number(fields.hours)) : null;
    if (hours !== null && (!Number.isFinite(hours) || hours < 1 || hours > 8760)) throw new InputError("Duration must be 1 hour to 1 year");
    const { data: inc, error } = await admin.from("spam_incidents").select("id, channel, sender").eq("id", id).maybeSingle();
    if (error) throw error;
    if (!inc) throw new InputError("Incident not found", 404);
    const t = incidentBlockTarget(inc.channel, inc.sender);
    if (!t) throw new InputError("This incident has no sender that can be blocked. Nothing was changed.", 409);
    const cols = "id, channel, value_type, value, reason, expires_at, created_at";
    const shown = (r: Json) => ({ ...r, value: mask(String(r.value)) });
    const live = async () => {
      const { data, error: e } = await admin.from("spam_list_entries").select(cols).is("business_id", null).eq("list", "block")
        .eq("value_type", t.value_type).eq("value", t.value).in("channel", [...new Set([t.channel, "all"])]).is("removed_at", null);
      if (e) throw e;
      const rows = (data ?? []) as Json[];
      const now = Date.now();
      return { active: rows.find((r) => !r.expires_at || Date.parse(String(r.expires_at)) > now) ?? null,
        expired: rows.filter((r) => r.channel === t.channel && r.expires_at && Date.parse(String(r.expires_at)) <= now) };
    };
    const before = await live();
    if (before.active) return { rule: shown(before.active), existing: true, incident_id: id };
    for (const old of before.expired) {
      const { error: e } = await admin.from("spam_list_entries").update({ removed_at: new Date().toISOString(), removed_by: kitUser }).eq("id", old.id).is("removed_at", null);
      if (e) throw e;
    }
    const { data, error: insError } = await admin.from("spam_list_entries").insert({
      business_id: null, list: "block", channel: t.channel, value_type: t.value_type, value: t.value, reason, source: "incident", incident_id: id,
      created_by: kitUser, expires_at: hours ? new Date(Date.now() + hours * 3600e3).toISOString() : null,
    }).select(cols).single();
    if (insError) {
      // another admin blocked the same sender at the same moment: theirs stands
      if (/duplicate|unique/i.test(insError.message)) { const again = await live(); if (again.active) return { rule: shown(again.active), existing: true, incident_id: id }; }
      throw insError;
    }
    return { rule: shown(data as Json), existing: false, incident_id: id };
  };

  const spamAdminRuleRemove = async () => {
    const id = requireId(fields.ruleId, "rule");
    const { data, error } = await admin.from("spam_list_entries").update({ removed_at: new Date().toISOString(), removed_by: kitUser })
      .eq("id", id).is("business_id", null).is("removed_at", null).select("id, channel, value_type").maybeSingle();
    if (error) throw error;
    if (!data) throw new InputError("Rule not found (business lists can only be changed by that business)", 404);
    return { rule: data };
  };

  const spamAdminRules = async () => {
    const { data, error } = await admin.from("spam_list_entries").select("id, channel, value_type, value, reason, source, expires_at, created_at").is("business_id", null).is("removed_at", null).order("created_at", { ascending: false }).limit(500);
    if (error) { if (spamMissing(error)) return { available: false, rules: [] }; throw error; }
    // a rule made from an incident keeps its sender partly hidden, as the incident does
    return { available: true, rules: (data ?? []).map(({ source, ...r }) => ({ ...r, value: source === "incident" ? mask(r.value) : r.value, from_incident: source === "incident" })) };
  };

  const handlers: Record<string, () => Promise<unknown>> = {
    spam_admin_overview: spamAdminOverview,
    spam_admin_incidents: spamAdminIncidents,
    spam_admin_incident: spamAdminIncident,
    spam_admin_policy_save: spamAdminPolicySave,
    spam_admin_rule_add: spamAdminRuleAdd,
    spam_admin_rule_remove: spamAdminRuleRemove,
    spam_admin_incident_block: spamAdminIncidentBlock,
    spam_admin_rules: spamAdminRules,
    spam_admin_automation_save: spamAdminAutomationSave,
    industry_records_get: industryRecordsGet,
    industry_records_save: industryRecordsSave,
    business_records_get: businessRecordsGet,
    business_records_save: businessRecordsSave,
    documents_queue: documentsQueue,
    documents_page: documentsPage,
    document_decide: documentDecide,
    plans_page: plansPage,
    offers_page: offersPage,
    pricing_catalog: pricingCatalog,
    business_plan_pricing: businessPlanPricing,
    plan_discount_save: planDiscountSave,   // zella_admin_plan_discount_set writes billing.plan_discount_set itself
    business_pricing_page: businessPricingPage,
    effective_plan_price: effectivePlanPrice,
    discount_policy: discountPolicy,
    discount_policy_save: discountPolicySave,   // zella_admin_discount_policy_save writes billing.discount_policy_saved itself
    discount_decide: discountDecide,            // zella_admin_discount_decide writes billing.discount_approval_decided itself
    custom_plan_decide: customPlanDecide,       // zella_admin_custom_plan_decide writes billing.custom_plan_decided itself
    approvals_page: approvalsPage,
    approver_grant: approverGrant,              // zella_admin_approver_grant writes admins.approver_granted or _revoked itself
    discount_report: discountReport,
    offer_claims_page: offerClaimsPage,
    offer_code_generate: offerCodeGenerate,     // audited by the offer terms trigger (offer.terms_changed)
    offer_code_switch: offerCodeSwitch,         // zella_admin_offer_code_switch writes offer.code_disabled or offer.code_enabled itself
    plan_change_preview: planChangePreview,
    business_billing_view: businessBillingView, // zella_admin_business_billing_view writes support.billing_viewed itself
    pricing_review: pricingReview,
    pricing_history: pricingHistory,
    pricing_draft_create: pricingDraftCreate,   // each price list step writes its own pricing.* audit row in the database
    pricing_draft_save: pricingDraftSave,
    pricing_draft_discard: pricingDraftDiscard,
    pricing_publish: pricingPublish,
    pricing_restore: pricingRestore,
    business_addons_quote: businessAddonsQuote,
    setup_save_addons: setupSaveAddons,     // the database writes billing.addons_setup_saved and the saved step itself
    business_addons_set: businessAddonsSet, // the database writes billing.addons_changed itself
  };

  const audited: Record<string, (r: Json) => Json> = {
    industry_records_save: (r) => ({ action: r.created ? "industry.records_created" : "industry.records_updated", entity_type: "industry", entity_id: r.industryId, old_data: { preset: r.presetKey, types: r.before }, new_data: { preset: r.presetKey, types: r.after } }),
    spam_admin_policy_save: (r) => ({ action: "platform.spam_policy_updated", entity_type: "platform_setting", old_data: r.before as Json, new_data: r.after as Json }),
    spam_admin_rule_add: (r) => ({ action: "platform.spam_rule_added", entity_type: "spam_list_entry", entity_id: obj(r.rule).id, new_data: { channel: obj(r.rule).channel, type: obj(r.rule).value_type, reason: obj(r.rule).reason, expires_at: obj(r.rule).expires_at } }),
    spam_admin_automation_save: (r) => ({ action: "platform.spam_automation_updated", entity_type: "platform_setting", old_data: r.before as Json, new_data: { ...(r.after as Json), reason: r.reason ?? null } as Json }),
    // a second Block everywhere that found the rule already there changed nothing, so it writes no audit row
    spam_admin_incident_block: (r) => (r.existing ? null : { action: "platform.spam_incident_blocked", entity_type: "spam_list_entry", entity_id: obj(r.rule).id,
      new_data: { incident_id: r.incident_id, channel: obj(r.rule).channel, type: obj(r.rule).value_type, reason: obj(r.rule).reason, expires_at: obj(r.rule).expires_at } }) as Json,
    spam_admin_rule_remove: (r) => ({ action: "platform.spam_rule_removed", entity_type: "spam_list_entry", entity_id: obj(r.rule).id, old_data: { channel: obj(r.rule).channel, type: obj(r.rule).value_type } }),
    business_records_save: (r) => ({ action: "business.record_types_updated", business_id: r.businessId, entity_type: "business", entity_id: r.businessId, new_data: { changes: r.changes } }),
  };

  return { handlers, audited };
}
