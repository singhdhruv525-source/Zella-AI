// Create Business wizard: operations, team and verification documents.
//
// Every action here runs after index.ts has verified the caller's sign-in, their platform role and the permission
// listed in ONBOARDING_PERMISSIONS (checked in the database by zella_admin_can). Business ids come from the request
// but every read and write is scoped to that one business; files are only reachable through short-lived links made
// here, never through the storage bucket directly.

import type { SupabaseClient } from "@supabase/supabase-js";
// Only used inside handlers, so the two modules importing each other is safe (platform.ts imports this one too).
import { DOCUMENT_CHECKS, DOCUMENT_ERRORS, DOCUMENT_REASON_MAX } from "./platform.ts";

type Json = Record<string, unknown>;

export type OnboardingKit = {
  text: (v: unknown, max?: number) => string;
  bool: (v: unknown, fallback?: boolean) => boolean;
  obj: (v: unknown) => Json;
  requireId: (v: unknown, label?: string) => string;
  optionalPhone: (v: unknown, label: string) => string;
  getBusiness: (admin: SupabaseClient, businessId: string) => Promise<Json>;
  getReceptionist: (admin: SupabaseClient, businessId: string) => Promise<{ agent: Json; config: Json | null }>;
  advance: (admin: SupabaseClient, businessId: string, status: string) => Promise<void>;
  mergeSetupData: (admin: SupabaseClient, businessId: string, key: string, value: unknown) => Promise<void>;
  InputError: new (message: string, status?: number) => Error;
  EMAIL_RE: RegExp;
  UUID_RE: RegExp;
};

export const ONBOARDING_PERMISSIONS: Record<string, string> = {
  setup_save_operations: "businesses.manage",
  setup_save_team: "businesses.manage",
  setup_document_upload_url: "businesses.manage",
  setup_document_confirm: "businesses.manage",
  document_view: "businesses.manage",
  document_review: "businesses.manage",
  setup_save_spam: "businesses.manage",
};

export const DOCUMENT_BUCKET = "business-documents";
const DOCUMENT_KINDS = ["business_registration", "owner_identity", "tax_registration", "professional_license"] as const;
export const REQUIRED_DOCUMENTS = ["business_registration", "owner_identity"] as const;
const DOCUMENT_TYPES: Record<string, string> = {
  "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/heic": "heic",
};
const MAX_BYTES = 10 * 1024 * 1024;

const DAYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"] as const; // index = business_hours.weekday
const TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;
const KEY_RE = /^[a-z][a-z0-9_]{0,39}$/;
const STAFF_COLORS = ["#8a5a3c", "#3c6e8a", "#5a8a3c", "#8a3c6e", "#6e5a8a", "#8a7a3c"];

// The documents table arrives with sql/zella_onboarding.sql; until then the wizard says so instead of failing.
export function missingTable(error: { code?: string; message?: string } | null) {
  return Boolean(error && (error.code === "42P01" || error.code === "PGRST205" || /does not exist|could not find the table/i.test(error.message ?? "")));
}

// Opening hours as the wizard sends them ({ mon: { closed, open, close } }), checked, in two shapes:
// table rows for business_hours (weekday 0 = Sunday) and the knowledge-base form the AI reads.
export function cleanHours(input: Json, kit: OnboardingKit) {
  const rows: { weekday: number; opens: string; closes: string }[] = [];
  const kb: Json = {};
  for (const [weekday, day] of DAYS.entries()) {
    const h = kit.obj(input[day]);
    if (kit.bool(h.closed, false)) { kb[day] = { closed: true }; continue; }
    const open = kit.text(h.open, 5);
    const close = kit.text(h.close, 5);
    if (!open && !close) { kb[day] = { not_set: true }; continue; }
    if (!TIME_RE.test(open) || !TIME_RE.test(close)) throw new kit.InputError(`Enter both opening and closing times for ${day}`);
    if (close <= open) throw new kit.InputError(`On ${day} the closing time must be after the opening time`);
    rows.push({ weekday, opens: open, closes: close });
    kb[day] = { closed: false, open, close };
  }
  return { rows, kb };
}

// The columns the wizard shows for one document; never file_path (files open only through document_view).
const DOCUMENT_COLUMNS = "id, kind, file_name, mime_type, size_bytes, status, review_note, created_at, reviewed_at";
const shownDocument = (row: Json) => Object.fromEntries(DOCUMENT_COLUMNS.split(", ").map((k) => [k, row[k] ?? null]));
const REVIEW_STATUSES = ["pending_review", "verified", "rejected"] as const;
const REASON_MIN = 10;   // zella_admin_document_decide's REASON_REQUIRED: 10 to 500 characters

// caller: the admin's own client (index.ts callerClient), for database functions that check the admin themselves.
export function onboardingHandlers(admin: SupabaseClient, fields: Json, userId: string, kit: OnboardingKit, caller?: SupabaseClient) {
  const { text, bool, obj, requireId, InputError } = kit;

  const saveOperations = async () => {
    const businessId = requireId(fields.businessId);
    const business = await kit.getBusiness(admin, businessId);
    // the receptionist is checked first: a business without one is refused before anything is written
    const { agent, config } = await kit.getReceptionist(admin, businessId);
    if (!fields.operations || typeof fields.operations !== "object" || Array.isArray(fields.operations)) throw new InputError("Enter operations");
    const input = obj(fields.operations);
    const { rows, kb: hoursKb } = cleanHours(obj(input.hours), kit);

    const services = (Array.isArray(input.services) ? input.services : []).slice(0, 100).map((item) => {
      const s = obj(item);
      return { name: text(s.name, 120), description: text(s.description, 600), price: text(s.price, 60), duration: text(s.duration, 60) };
    }).filter((s) => s.name);

    // Industry questions arrive as [{ key, label, value }]; only short, plain facts are kept.
    const details = (Array.isArray(input.details) ? input.details : []).slice(0, 30).map((item) => {
      const d = obj(item);
      const raw = d.value;
      const value = typeof raw === "boolean" ? raw : typeof raw === "number" && Number.isFinite(raw) ? raw : text(raw, 500);
      return { key: text(d.key, 40), label: text(d.label, 80), value };
    }).filter((d) => KEY_RE.test(d.key) && d.label && d.value !== "" && d.value !== null);

    const booking = obj(input.booking);
    const minutes = (v: unknown, lo: number, hi: number, fallback: number | null) => {
      const n = Number(v);
      return Number.isFinite(n) && n >= lo && n <= hi ? Math.round(n) : fallback;
    };
    const bookingRules = bool(input.appointments, true) ? {
      default_minutes: minutes(booking.defaultMinutes, 5, 480, 30),
      buffer_minutes: minutes(booking.bufferMinutes, 0, 120, 0),
      min_notice_hours: minutes(booking.minNoticeHours, 0, 168, 2),
      max_days_ahead: minutes(booking.maxDaysAhead, 1, 365, 60),
      // 0 = exact times; otherwise callers are offered arrival windows of this length (sql/zella_arrival_windows.sql)
      arrival_window_minutes: [0, 60, 120, 180, 240].includes(Number(booking.arrivalWindowMinutes)) ? Number(booking.arrivalWindowMinutes) : 0,
    } : null;
    const about = text(input.about, 3000);
    const area = details.find((d) => d.key === "service_area" || d.key === "areas_covered");

    // 1. Opening hours: the table the open/closed check, after-hours replies and bookings read.
    // In one transaction (sql/zella_replace_business_hours.sql), so a failed insert can't leave no hours.
    const { error: hoursError } = await admin.rpc("zella_replace_business_hours", { p_business_id: businessId, p_hours: rows });
    if (hoursError?.code === "PGRST202") {
      // the database update isn't applied yet: the previous delete-then-insert, as before
      const { error: delError } = await admin.from("business_hours").delete().eq("business_id", businessId);
      if (delError) throw delError;
      if (rows.length) {
        const { error } = await admin.from("business_hours").insert(rows.map((r) => ({ ...r, business_id: businessId })));
        if (error) throw error;
      }
    } else if (hoursError) throw hoursError;

    // 2. The business record and its setup answers.
    const { error: bizError } = await admin.from("businesses")
      .update({ description: about || null, updated_at: new Date().toISOString() }).eq("id", businessId);
    if (bizError) throw bizError;
    await kit.mergeSetupData(admin, businessId, "operations", { details, booking: bookingRules, appointments: bookingRules !== null });

    // 3. What the AI receptionist knows: merged, so the receptionist step's own answers stay.
    const knowledge = {
      ...obj(config?.knowledge_base),
      about, hours: hoursKb, services,
      service_area: area ? String(area.value) : "",
      business_details: details.map((d) => ({ label: d.label, value: typeof d.value === "boolean" ? (d.value ? "Yes" : "No") : String(d.value) })),
    };
    const appointmentRules = { ...obj(config?.appointment_rules), ...(bookingRules ?? {}), takes_bookings: bookingRules !== null };
    const values = { knowledge_base: knowledge, appointment_rules: appointmentRules, updated_at: new Date().toISOString() };
    const { error: cfgError } = config
      ? await admin.from("ai_agent_configs").update(values).eq("id", config.id as string)
      : await admin.from("ai_agent_configs").insert({ agent_id: agent.id, business_context: { business_name: business.name, industry_id: business.industry_id, timezone: business.timezone }, ...values });
    if (cfgError) throw cfgError;

    await kit.advance(admin, businessId, "industry_setup");
    return { businessId, hours: rows.length, services: services.length, details: details.length };
  };

  const saveTeam = async () => {
    const businessId = requireId(fields.businessId);
    await kit.getBusiness(admin, businessId);
    if (!Array.isArray(fields.team) || fields.team.length > 50) throw new InputError("Enter a team list of at most 50 members");
    const input = fields.team.map((item) => {
      const s = obj(item);
      const email = text(s.email, 254).toLowerCase();
      if (email && !kit.EMAIL_RE.test(email)) throw new InputError(`Enter a valid email for ${text(s.name, 80) || "each team member"}`);
      return { id: text(s.id, 64), name: text(s.name, 120), title: text(s.title, 80), phone: kit.optionalPhone(s.phone, "team member phone"), email };
    }).filter((s) => s.name);

    // New team members work the business's opening hours until their own are set in the CRM.
    const { data: hourRows, error: hoursError } = await admin.from("business_hours").select("weekday, opens, closes").eq("business_id", businessId);
    if (hoursError) throw hoursError;
    const working: Json = {};
    for (const [weekday, day] of DAYS.entries()) {
      const h = (hourRows ?? []).filter((r) => r.weekday === weekday).sort((a, b) => String(a.opens).localeCompare(String(b.opens)));
      working[day] = h.length
        ? { on: true, start: String(h[0].opens).slice(0, 5), end: String(h[h.length - 1].closes).slice(0, 5) }
        : { on: false };
    }

    const { data: current, error: currentError } = await admin.from("staff_members").select("id").eq("business_id", businessId).eq("is_active", true);
    if (currentError) throw currentError;
    const known = new Set((current ?? []).map((r) => r.id));
    const kept = new Set<string>();
    const now = new Date().toISOString();
    let added = 0;
    for (const [n, s] of input.entries()) {
      const row = { name: s.name, title: s.title || null, phone: s.phone || null, email: s.email || null, sort_order: n, updated_at: now };
      if (s.id && known.has(s.id)) {
        kept.add(s.id);
        const { error } = await admin.from("staff_members").update(row).eq("id", s.id).eq("business_id", businessId);
        if (error) throw error;
      } else {
        const { error } = await admin.from("staff_members").insert({
          ...row, business_id: businessId, is_active: true, color: STAFF_COLORS[n % STAFF_COLORS.length], working_hours: hourRows?.length ? working : {},
        });
        if (error) throw error;
        added += 1;
      }
    }
    // Removed in the wizard: switched off, never deleted, so past bookings keep their name.
    const removed = [...known].filter((id) => !kept.has(id));
    if (removed.length) {
      const { error } = await admin.from("staff_members").update({ is_active: false, updated_at: now }).in("id", removed).eq("business_id", businessId);
      if (error) throw error;
    }
    return { businessId, team: input.length, added, removed: removed.length };
  };

  const kindOf = (v: unknown) => {
    const kind = text(v, 40);
    if (!DOCUMENT_KINDS.includes(kind as typeof DOCUMENT_KINDS[number])) throw new InputError("Choose a document type");
    return kind;
  };
  const fileOf = () => {
    const mime = text(fields.mimeType, 60).toLowerCase();
    const ext = DOCUMENT_TYPES[mime];
    if (!ext) throw new InputError("Upload a PDF, JPG, PNG, WEBP or HEIC file");
    const size = Number(fields.size);
    if (!Number.isFinite(size) || size < 1 || size > MAX_BYTES) throw new InputError("Files must be 10 MB or smaller");
    const name = text(fields.fileName, 200).replace(/[\u0000-\u001f\\/]/g, "_") || `document.${ext}`;
    return { mime, ext, size: Math.round(size), name };
  };

  const documentUploadUrl = async () => {
    const businessId = requireId(fields.businessId);
    await kit.getBusiness(admin, businessId);
    const kind = kindOf(fields.kind);
    const file = fileOf();
    const path = `${businessId}/${kind}/${crypto.randomUUID()}.${file.ext}`;
    const { data, error } = await admin.storage.from(DOCUMENT_BUCKET).createSignedUploadUrl(path);
    if (error) {
      if (/not found|bucket/i.test(error.message)) throw new InputError("Document storage isn't switched on yet. Ask the Zella Voice team.", 409);
      throw error;
    }
    return { path, token: data.token };
  };

  const documentConfirm = async () => {
    const businessId = requireId(fields.businessId);
    await kit.getBusiness(admin, businessId);
    const kind = kindOf(fields.kind);
    const file = fileOf();
    const path = text(fields.path, 300);
    // The path must be one this function issued for this business and kind.
    if (!new RegExp(`^${businessId}/${kind}/[0-9a-f-]{36}\\.(pdf|jpg|png|webp|heic)$`).test(path)) throw new InputError("That upload doesn't belong to this business");
    const folder = `${businessId}/${kind}`;
    const { data: found, error: listError } = await admin.storage.from(DOCUMENT_BUCKET).list(folder, { search: path.slice(folder.length + 1) });
    if (listError) throw listError;
    const stored = found?.find((o) => `${folder}/${o.name}` === path);
    if (!stored) throw new InputError("The file didn't finish uploading. Try again.");

    const size = stored.metadata?.size;
    const mime = stored.metadata?.mimetype;
    if (typeof size !== "number" || !Number.isSafeInteger(size) || size < 1 || size > MAX_BYTES || typeof mime !== "string" || !DOCUMENT_TYPES[mime] || size !== file.size || mime !== file.mime) throw new InputError("Uploaded file metadata does not match");
    const now = new Date().toISOString();
    // The new row first, then the older ones marked replaced: if the insert is refused (for example FILE_REMOVED, when
    // the orphan cleanup claimed this upload), the earlier document stays as it was, never left without one.
    const { data, error } = await admin.from("business_verification_documents").insert({
      business_id: businessId, kind, file_path: path, file_name: file.name, mime_type: mime, size_bytes: size, uploaded_by: userId,
    }).select("id, kind, file_name, mime_type, size_bytes, status, review_note, created_at, reviewed_at").single();
    if (error) {
      if (String(error.message ?? "").includes("FILE_REMOVED")) throw new InputError("That upload was removed because it wasn't confirmed in time. Upload the document again.", 409);
      throw error;
    }
    const { error: oldError } = await admin.from("business_verification_documents")
      .update({ status: "replaced", updated_at: now }).eq("business_id", businessId).eq("kind", kind).neq("status", "replaced").neq("id", (data as { id: string }).id);
    if (oldError) throw oldError;
    return { businessId, document: data };
  };

  const documentRow = async (columns = "id, business_id, kind, file_path, status") => {
    const id = requireId(fields.documentId, "document");
    const { data, error } = await admin.from("business_verification_documents").select(columns).eq("id", id).maybeSingle();
    if (error) throw error;
    if (!data) throw new InputError("Document not found", 404);
    return data as unknown as Json;
  };

  const documentView = async () => {
    const doc = await documentRow();
    const { data, error } = await admin.storage.from(DOCUMENT_BUCKET).createSignedUrl(doc.file_path as string, 60);
    if (error) throw error;
    return { url: data.signedUrl, documentId: doc.id, businessId: doc.business_id, kind: doc.kind };
  };

  // A database refusal (or the same rule checked here) in words, with its stable code kept (DB-12).
  const refusal = (code: string) => Object.assign(new InputError(DOCUMENT_ERRORS[code][0], DOCUMENT_ERRORS[code][1]), { code });
  const documentError = (error: { message?: string }) => {
    const code = Object.keys(DOCUMENT_ERRORS).find((c) => (error.message ?? "").includes(c));
    return code ? refusal(code) : error;
  };

  // I8: verify or reject one document, from the wizard's owner step. Request { documentId, status: verified | rejected,
  // note, expectedStatus?, checks? }; answer { businessId, before, document } as before (DB-6). It decides through the
  // Verification desk's guarded function, zella_admin_document_decide, as the admin themselves: only while the document
  // still has the status the admin saw (expectedStatus; an older web app doesn't send it, so the status read just now
  // is used), verifying needs the three checks (CHECKS_INCOMPLETE: an older web app sends none, so its Mark verified is
  // refused), rejecting a reason of 10 to 500 characters, and the database writes the audit row in the same transaction.
  const documentReview = async () => {
    const status = text(fields.status, 20);
    if (!["verified", "rejected"].includes(status)) throw new InputError("Choose verified or rejected");
    const given = fields.expectedStatus;
    let expected: string | null = null;
    if (given !== undefined && given !== null && given !== "") {
      expected = typeof given === "string" ? given : "";
      if (!(REVIEW_STATUSES as readonly string[]).includes(expected)) throw new InputError("Reload the document and try again");
    }
    if (fields.note !== undefined && fields.note !== null && typeof fields.note !== "string") throw new InputError("The reason must be text");
    const note = typeof fields.note === "string" ? fields.note.trim() : "";
    if (note.length > DOCUMENT_REASON_MAX) throw new InputError(`Keep the reason to ${DOCUMENT_REASON_MAX} characters`);
    const raw = fields.checks ?? {};
    if (typeof raw !== "object" || Array.isArray(raw)) throw new InputError("The checklist wasn't valid");
    const checks: Json = {};
    for (const [k, v] of Object.entries(raw as Json)) {
      if (!(DOCUMENT_CHECKS as readonly string[]).includes(k) || typeof v !== "boolean") throw new InputError("The checklist wasn't valid");
      checks[k] = v;
    }

    const doc = await documentRow(`business_id, ${DOCUMENT_COLUMNS}`);
    if (expected === null && doc.status === "replaced") throw refusal("REPLACED");
    const seen = expected ?? String(doc.status);
    const businessId = doc.business_id;
    const shown = shownDocument(doc);

    if (!caller) throw new InputError("Not available", 500);
    const { data, error } = await caller.rpc("zella_admin_document_decide", {
      p_document_id: doc.id, p_decision: status === "verified" ? "verify" : "reject", p_reason: note || null, p_checks: checks, p_expected_status: seen,
    });
    if (!error) {
      const d = obj(data);
      return {
        businessId, before: d.before ?? seen, guarded: true,
        document: { ...shown, status: d.status, review_note: d.review_note ?? null, review_checks: d.review_checks ?? null, reviewed_at: d.reviewed_at ?? null },
      };
    }
    if (error.code !== "PGRST202") throw documentError(error);

    // Before sql/zella_admin_documents.sql is applied: the same rules here, a write only while the status is still the
    // one seen, and the edge's audit row as before. Removed once the database function is everywhere (DB-6 contract).
    if (status === "verified" && !DOCUMENT_CHECKS.every((k) => checks[k] === true)) throw refusal("CHECKS_INCOMPLETE");
    if (status === "rejected" && note.length < REASON_MIN) throw refusal("REASON_REQUIRED");
    if (doc.status === "replaced") throw refusal("REPLACED");
    if (doc.status !== seen) throw refusal("STALE");
    if (seen === status) throw refusal("NO_CHANGE");
    const now = new Date().toISOString();
    const { data: after, error: writeError } = await admin.from("business_verification_documents")
      .update({ status, review_note: status === "rejected" ? note : null, reviewed_by: userId, reviewed_at: now, updated_at: now })
      .eq("id", doc.id as string).eq("status", seen).select(DOCUMENT_COLUMNS).maybeSingle();
    if (writeError) throw writeError;
    if (!after) throw refusal("STALE");
    return { businessId, before: seen, document: shownDocument(after as unknown as Json) };
  };

  // Spam protection chosen during setup: one row per business in spam_settings (the same row the CRM's Spam
  // protection settings edit). Values are clamped to the database's own limits; unknown keys are ignored.
  const saveSpam = async () => {
    const businessId = requireId(fields.businessId);
    await kit.getBusiness(admin, businessId);
    const input = obj(fields.spam);
    const int = (v: unknown, lo: number, hi: number, d: number) => { const n = Math.round(Number(v)); return Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : d; };
    const row = {
      business_id: businessId,
      enabled: bool(input.enabled, true),
      call_screening: input.call_screening === "screen" ? "screen" : "flag",
      ai_spam_handling: input.ai_spam_handling === "take_message" ? "take_message" : "end_politely",
      repeat_call_limit: int(input.repeat_call_limit, 2, 50, 5),
      repeat_window_minutes: int(input.repeat_window_minutes, 5, 1440, 60),
      sms_monitoring: bool(input.sms_monitoring, true),
      sms_flood_limit: int(input.sms_flood_limit, 3, 200, 10),
      email_monitoring: bool(input.email_monitoring, true),
      email_flood_limit: int(input.email_flood_limit, 3, 200, 10),
      booking_protection: bool(input.booking_protection, true),
      booking_daily_limit: int(input.booking_daily_limit, 1, 20, 3),
      auto_restrict: bool(input.auto_restrict, true),
      notify_high_risk: bool(input.notify_high_risk, true),
      updated_at: new Date().toISOString(),
      updated_by: userId,
    };
    const { error } = await admin.from("spam_settings").upsert(row, { onConflict: "business_id" });
    if (error) {
      if (missingTable(error)) return { businessId, saved: false, reason: "not_set_up" };
      throw error;
    }
    const { business_id: _b, updated_at: _u, updated_by: _ub, ...settings } = row;
    return { businessId, saved: true, settings };
  };

  const handlers: Record<string, () => Promise<unknown>> = {
    setup_save_spam: saveSpam,
    setup_save_operations: saveOperations,
    setup_save_team: saveTeam,
    setup_document_upload_url: documentUploadUrl,
    setup_document_confirm: documentConfirm,
    document_view: documentView,
    document_review: documentReview,
  };

  // Audit entries, from each action's result. File contents and paths are never logged.
  const audited: Record<string, (r: Json) => Json> = {
    setup_save_operations: (r) => ({ action: "business.operations_updated", business_id: r.businessId, entity_type: "business", entity_id: r.businessId, new_data: { hours: r.hours, services: r.services, details: r.details } }),
    setup_save_team: (r) => ({ action: "business.team_updated", business_id: r.businessId, entity_type: "staff_member", new_data: { team: r.team, added: r.added, removed: r.removed } }),
    setup_document_confirm: (r) => ({ action: "business.document_uploaded", business_id: r.businessId, entity_type: "verification_document", entity_id: obj(r.document).id, new_data: { kind: obj(r.document).kind, file_name: obj(r.document).file_name } }),
    setup_save_spam: (r) => (r.saved ? { action: "spam.settings_updated", business_id: r.businessId, entity_type: "business", entity_id: r.businessId, new_data: r.settings } : null) as Json,
    document_view: (r) => ({ action: "business.document_viewed", business_id: r.businessId, entity_type: "verification_document", entity_id: r.documentId, new_data: { kind: r.kind } }),
    // decided by zella_admin_document_decide: the database wrote the audit row with the decision (no second row here)
    document_review: (r) => (r.guarded ? null : { action: "business.document_" + obj(r.document).status, business_id: r.businessId, entity_type: "verification_document", entity_id: obj(r.document).id, old_data: { status: r.before }, new_data: { status: obj(r.document).status, note: obj(r.document).review_note } }) as Json,
  };

  return { handlers, audited };
}

// What loadSetup adds for the wizard: documents, team, saved operations. A missing documents table (update not
// applied yet) is reported, not treated as an error.
export async function loadOnboarding(admin: SupabaseClient, businessId: string, setupData: Json) {
  const [docs, staff] = await Promise.all([
    admin.from("business_verification_documents")
      .select("id, kind, file_name, mime_type, size_bytes, status, review_note, created_at, reviewed_at")
      .eq("business_id", businessId).neq("status", "replaced").order("created_at", { ascending: false }),
    admin.from("staff_members").select("id, name, title, phone, email").eq("business_id", businessId).eq("is_active", true).order("sort_order").order("name"),
  ]);
  if (docs.error && !missingTable(docs.error)) throw docs.error;
  if (staff.error) throw staff.error;
  const spam = await admin.from("spam_settings").select("*").eq("business_id", businessId).maybeSingle();
  if (spam.error && !missingTable(spam.error)) throw spam.error;
  const { data: hours, error: hoursError } = await admin.from("business_hours").select("weekday, opens, closes").eq("business_id", businessId).order("weekday").order("opens");
  if (hoursError) throw hoursError;
  return {
    documentsAvailable: !docs.error,
    documents: docs.error ? [] : docs.data ?? [],
    team: staff.data ?? [],
    hours: hours ?? [],
    operations: (setupData.operations && typeof setupData.operations === "object") ? setupData.operations : null,
    spamAvailable: !spam.error,
    spam: spam.error ? null : spam.data,
  };
}

// Finishing needs both required documents uploaded and not rejected, once document storage exists.
export async function documentsReady(admin: SupabaseClient, businessId: string) {
  const { data, error } = await admin.from("business_verification_documents")
    .select("kind, status").eq("business_id", businessId).neq("status", "replaced");
  if (error) {
    if (missingTable(error)) return { ready: true, missing: [] as string[], available: false };
    throw error;
  }
  const missing = missingDocuments(data ?? []);
  return { ready: missing.length === 0, missing, available: true };
}

// The required kinds a business still needs: none uploaded, or only rejected ones (replaced rows left out first).
// Shared with the Verification page's Missing documents list (lifecycle.ts, UI-11).
export function missingDocuments(docs: { kind: string; status: string }[]): string[] {
  const ok = new Set(docs.filter((d) => d.status !== "rejected" && d.status !== "replaced").map((d) => d.kind));
  return REQUIRED_DOCUMENTS.filter((k) => !ok.has(k));
}
