// Create Business wizard: operations, team and verification documents.
//
// Every action here runs after index.ts has verified the caller's sign-in, their platform role and the permission
// listed in ONBOARDING_PERMISSIONS (checked in the database by zella_admin_can). Business ids come from the request
// but every read and write is scoped to that one business; files are only reachable through short-lived links made
// here, never through the storage bucket directly.

import type { SupabaseClient } from "@supabase/supabase-js";
// Only used inside handlers, so the two modules importing each other is safe (platform.ts imports this one too).
import { DOCUMENT_CHECKS, DOCUMENT_ERRORS, DOCUMENT_NOT_INSTALLED, DOCUMENT_REASON_MAX } from "./platform.ts";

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
  // a setup save: its database function, as the admin, in one transaction (setup_saves.ts, sql/zella_setup_saves.sql)
  save: (action: string, args: Json) => Promise<Json>;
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
// Only the owner's photo ID is required; a business registration is optional (owner, 14 Dec 2026, D-296).
export const REQUIRED_DOCUMENTS = ["owner_identity"] as const;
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

// Opening hours as the wizard sends them ({ mon: { closed, open, close, extra } }), checked, in two shapes:
// table rows for business_hours (weekday 0 = Sunday) and the knowledge-base form the AI reads. extra: the day's later
// ranges, after a break (owner, 14 Dec 2026, step 5); each is its own row, so bookings and the AI receptionist's
// instructions (zella_brain_prompt_base lists every row) see the break. At most 3 ranges a day, in order, no overlap.
export const MAX_RANGES_A_DAY = 3;
export function cleanHours(input: Json, kit: OnboardingKit) {
  const rows: { weekday: number; opens: string; closes: string }[] = [];
  const kb: Json = {};
  for (const [weekday, day] of DAYS.entries()) {
    const h = kit.obj(input[day]);
    if (kit.bool(h.closed, false)) { kb[day] = { closed: true }; continue; }
    const open = kit.text(h.open, 5);
    const close = kit.text(h.close, 5);
    if (!open && !close) { kb[day] = { not_set: true }; continue; }
    const extra = Array.isArray(h.extra) ? h.extra.map((r) => kit.obj(r)) : [];
    if (extra.length + 1 > MAX_RANGES_A_DAY) throw new kit.InputError(`On ${day} there can be at most ${MAX_RANGES_A_DAY} time ranges`);
    const ranges = [{ open, close }, ...extra.map((r) => ({ open: kit.text(r.open, 5), close: kit.text(r.close, 5) }))];
    let last = "";
    for (const r of ranges) {
      if (!TIME_RE.test(r.open) || !TIME_RE.test(r.close)) throw new kit.InputError(`Enter both opening and closing times for ${day}`);
      if (r.close <= r.open) throw new kit.InputError(`On ${day} the closing time must be after the opening time`);
      if (last && r.open < last) throw new kit.InputError(`On ${day} the hours overlap: each range must start after the one before it ends`);
      last = r.close;
      rows.push({ weekday, opens: r.open, closes: r.close });
    }
    kb[day] = ranges.length > 1 ? { closed: false, open, close, ranges } : { closed: false, open, close };
  }
  return { rows, kb };
}

// The columns the wizard shows for one document; never file_path (files open only through document_view).
const DOCUMENT_COLUMNS = "id, kind, file_name, mime_type, size_bytes, status, review_note, created_at, reviewed_at";
const shownDocument = (row: Json) => Object.fromEntries(DOCUMENT_COLUMNS.split(", ").map((k) => [k, row[k] ?? null]));
const REVIEW_STATUSES = ["pending_review", "verified", "rejected"] as const;

// Spam protection chosen during setup: one row per business in spam_settings (the same row the CRM's Spam protection
// settings edit). Values are clamped to the database's own limits; unknown keys are ignored. Used by the spam save and
// by the Phone save, which writes them with its choices in one transaction (owner decision, 4 Dec 2026).
export function cleanSpam(input: Json, bool: (v: unknown, fallback?: boolean) => boolean) {
  const int = (v: unknown, lo: number, hi: number, d: number) => { const n = Math.round(Number(v)); return Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : d; };
  return {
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
  };
}

// caller: the admin's own client (index.ts callerClient), for database functions that check the admin themselves.
export function onboardingHandlers(admin: SupabaseClient, fields: Json, userId: string, kit: OnboardingKit, caller?: SupabaseClient) {
  const { text, bool, obj, requireId, InputError } = kit;

  const saveOperations = async () => {
    const businessId = requireId(fields.businessId);
    if (!fields.operations || typeof fields.operations !== "object" || Array.isArray(fields.operations)) throw new InputError("Enter operations");
    const input = obj(fields.operations);
    const { rows, kb: hoursKb } = cleanHours(obj(input.hours), kit);

    // the services as typed (only a row left wholly empty is skipped): the database decides, and says why
    // (sql/zella_operations_save_rules.sql: a name, at most 100, no two the same, length limits), never cut short here.
    // A list past the request's bound is refused whole in the database's own words (SERVICES_TOO_MANY), never cut to its
    // first rows (CodeAnt on #852).
    // services sent but not a list, or a booking sent but not an object, is a malformed request: refused, nothing saved,
    // never read as no services or the default booking (CodeAnt on #852); absent or null stays "none sent"
    const invalid = (words: string) => Object.assign(new InputError(words), { code: "INVALID_INPUT" });
    if (input.services != null && !Array.isArray(input.services)) throw invalid("The services couldn't be read. Nothing was saved.");
    if (input.booking != null && (typeof input.booking !== "object" || Array.isArray(input.booking))) throw invalid("The booking choices couldn't be read. Nothing was saved.");
    const rawServices = Array.isArray(input.services) ? input.services : [];
    if (rawServices.length > 1000) throw new InputError("A business can list up to 100 services. Remove some to save. Nothing was saved.");
    // Each kept with its place on the screen's list, so a refusal names the screen's row though empty rows were skipped;
    // a service that isn't an object goes as sent, so the database refuses it (SERVICE_NAME_REQUIRED) and nothing is
    // saved, never dropped on the way (CodeAnt on #852).
    const kept: { entry: unknown; at: number }[] = [];
    rawServices.forEach((item, at) => {
      if (item === null || typeof item !== "object" || Array.isArray(item)) { kept.push({ entry: item ?? null, at }); return; }
      const s = obj(item);
      // a field that isn't text ({ price: 123 }) is refused here, naming the screen's row: never skipped as a blank row, and
      // never sent on, since the database reads a number as its digits and would keep it (CodeAnt on #852)
      if (["name", "description", "price", "duration"].some((k) => s[k] !== undefined && s[k] !== null && typeof s[k] !== "string")) {
        throw Object.assign(invalid("A service's details couldn't be read. Nothing was saved."), { service: at });
      }
      const entry = { name: text(s.name, 2000), description: text(s.description, 5000), price: text(s.price, 2000), duration: text(s.duration, 2000) };
      if (entry.name || entry.description || entry.price || entry.duration) kept.push({ entry, at });
    });
    const services = kept.map((k) => k.entry);

    // Industry questions arrive as [{ key, label, value }]; only short, plain facts are kept.
    const details = (Array.isArray(input.details) ? input.details : []).slice(0, 30).map((item) => {
      const d = obj(item);
      const raw = d.value;
      const value = typeof raw === "boolean" ? raw : typeof raw === "number" && Number.isFinite(raw) ? raw : text(raw, 500);
      return { key: text(d.key, 40), label: text(d.label, 80), value };
    }).filter((d) => KEY_RE.test(d.key) && d.label && d.value !== "" && d.value !== null);

    const booking = obj(input.booking);
    // a choice not given takes the step's default; one given is passed on as it is, and the database refuses one the
    // step doesn't offer (BOOKING_INVALID, sql/zella_operations_save_rules.sql) instead of it being swapped here
    // only a number, or a number written as digits, is a choice; anything else (a list, an object, true, a word) is
    // passed on as -1, which the database refuses, never read as 0 the way Number([]) would (CodeAnt on #852)
    // only a choice not sent at all takes the default: one sent as null or empty is malformed and refused (-1), never
    // swapped for the default (CodeAnt on #852)
    const minutes = (v: unknown, fallback: number) => {
      if (v === undefined) return fallback;
      if (v === null || v === "") return -1;
      if (typeof v === "number") return Number.isFinite(v) ? v : -1;
      return typeof v === "string" && /^\d{1,4}$/.test(v.trim()) ? Number(v.trim()) : -1;
    };
    const bookingRules = bool(input.appointments, true) ? {
      default_minutes: minutes(booking.defaultMinutes, 30),
      buffer_minutes: minutes(booking.bufferMinutes, 0),
      min_notice_hours: minutes(booking.minNoticeHours, 2),
      max_days_ahead: minutes(booking.maxDaysAhead, 60),
      // 0 = exact times; otherwise callers are offered arrival windows of this length (sql/zella_arrival_windows.sql)
      arrival_window_minutes: minutes(booking.arrivalWindowMinutes, 0),
    } : null;
    const about = text(input.about, 10000);
    const area = details.find((d) => d.key === "service_area" || d.key === "areas_covered");

    // hours, the business's description, its setup answers and what the receptionist knows (merged, so the receptionist
    // step's own answers stay): one database transaction, which refuses a business without a receptionist first
    try {
      return await kit.save("setup_save_operations", { p_business_id: businessId, p_input: {
      hours: rows,
      setup: { details, booking: bookingRules, appointments: bookingRules !== null },
      about,
      knowledge: {
        about, hours: hoursKb, services,
        service_area: area ? String(area.value) : "",
        business_details: details.map((d) => ({ label: d.label, value: typeof d.value === "boolean" ? (d.value ? "Yes" : "No") : String(d.value) })),
      },
      booking: bookingRules,
    } });
    } catch (e) {
      // the database names the refused service's place in what was sent; the screen gets its place in its own list
      const service = (e as { service?: unknown }).service;
      if (typeof service === "number") {
        const sent = kept[service];
        if (sent) (e as { service?: number }).service = sent.at; else delete (e as { service?: unknown }).service;
      }
      throw e;
    }
  };

  const saveTeam = async () => {
    const businessId = requireId(fields.businessId);
    if (!Array.isArray(fields.team) || fields.team.length > 50) throw new InputError("Enter a team list of at most 50 members");
    // the ids of the active members the screen loaded: the save switches off only those left off the list, so a member
    // added in the CRM after the screen loaded stays on (CodeAnt on #840). Absent is none (nobody is switched off).
    // Every active member the screen loaded, so more than the team list's 50 too (up to the read's KNOWN_LIMIT).
    const knownIn = fields.known === undefined || fields.known === null ? [] : fields.known;
    if (!Array.isArray(knownIn) || knownIn.length > KNOWN_LIMIT
        || !knownIn.every((id) => typeof id === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))) {
      throw new InputError("Reload the page and try again. Nothing was saved.");
    }
    const known = knownIn as string[];
    // Each person's name, role, phone and email follow the staff rule in the database (sql/zella_team_save_rules.sql,
    // D-308: the same rule for the CRM); nothing is cut short here, so a name or role that is too long is refused, never
    // shortened. A person with no name is left out; "at" keeps each sent person's place in the screen's list, so a
    // refusal names the person to fix.
    const people = fields.team.map((item, at) => {
      const s = obj(item);
      // the client key the wizard gave a new member, so a retry of it is the same member (never matched by name and email).
      // The email goes on as sent: the screen tidies a changed one and keeps one saved before the rule exactly as saved.
      const key = text(s.key, 64);
      if (key && !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(key)) throw new InputError("Reload the page and try again. Nothing was saved.");
      // name, role, phone and email go on exactly as the screen sent them, spaces too, never cut short: a field saved
      // before the rule and kept unchanged must reach the database unchanged, however long (cut, the database would see
      // it as changed and refuse the whole save), and the screen tidies only what changed (CodeAnt on #840). The request
      // itself is bounded (readJsonLimited, 1 MB, index.ts), and the database refuses a new or changed value too long.
      const asSent = (v: unknown) => (typeof v === "string" ? v : "");
      return { at, entry: { id: text(s.id, 64), key, name: asSent(s.name), title: asSent(s.title), phone: asSent(s.phone), email: asSent(s.email) } };
    // left out only when the database leaves it out: its trim takes spaces, tabs, new lines, returns, form feeds and
    // vertical tabs (sql/zella_team_save_rules.sql), not every Unicode space as JS trim() does, or a member named with a
    // non-breaking space would be left out while known, and switched off (CodeAnt on #840)
    }).filter((p) => /[^ \t\n\r\f\v]/.test(p.entry.name));

    // New members work the business's opening hours until their own are set in the CRM; a member removed here is switched
    // off, never deleted, so past bookings keep their name. One database transaction (sql/zella_setup_saves.sql).
    try {
      return await kit.save("setup_save_team", { p_business_id: businessId, p_input: { team: people.map((p) => p.entry), known, colors: STAFF_COLORS, days: DAYS } });
    } catch (e) {
      // the database names the refused entry's place in what was sent; the screen gets its place in the screen's list
      const member = (e as { member?: unknown }).member;
      if (typeof member === "number") {
        const sent = people[member];
        if (sent) (e as { member?: number }).member = sent.at; else delete (e as { member?: unknown }).member;
      }
      throw e;
    }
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

  // missing: what a document that no longer exists throws (the review answers DOCUMENT_ERRORS' coded NOT_FOUND)
  const documentRow = async (columns = "id, business_id, kind, file_path, status", missing = () => new InputError("Document not found", 404)) => {
    const id = requireId(fields.documentId, "document");
    const { data, error } = await admin.from("business_verification_documents").select(columns).eq("id", id).maybeSingle();
    if (error) throw error;
    if (!data) throw missing();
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

    const doc = await documentRow(`business_id, ${DOCUMENT_COLUMNS}`, () => refusal("NOT_FOUND"));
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
    // Without sql/zella_admin_documents.sql nothing is decided: the edge never writes a decision itself, so the status,
    // reviewer, checklist and audit row are written only together, in that function's one transaction. A decision whose
    // audit failed rolled back with it, so sending the same request again is safe (owner decision on PR #167).
    if (error.code === "PGRST202") throw Object.assign(new InputError(DOCUMENT_NOT_INSTALLED, 503), { code: "NOT_INSTALLED" });
    throw documentError(error);
  };

  // Spam protection on its own (an older wizard's second Phone call): cleanSpam, then the spam save.
  const saveSpam = async () => {
    const businessId = requireId(fields.businessId);
    return await kit.save("setup_save_spam", { p_business_id: businessId, p_input: cleanSpam(obj(fields.spam), bool) });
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

  // Audit entries, from each action's result. File contents and paths are never logged. The setup saves write their
  // own in their database transaction (sql/zella_setup_saves.sql).
  const audited: Record<string, (r: Json) => Json> = {
    setup_document_confirm: (r) => ({ action: "business.document_uploaded", business_id: r.businessId, entity_type: "verification_document", entity_id: obj(r.document).id, new_data: { kind: obj(r.document).kind, file_name: obj(r.document).file_name } }),
    document_view: (r) => ({ action: "business.document_viewed", business_id: r.businessId, entity_type: "verification_document", entity_id: r.documentId, new_data: { kind: r.kind } }),
    // decided only by zella_admin_document_decide: the database wrote the audit row with the decision (never a second row here)
    document_review: () => null as unknown as Json,
  };

  return { handlers, audited };
}

// The most active members the setup read loads, and so the most ids the team save takes as "known"
// (sql/zella_team_save_rules.sql refuses more). A business can have more active members than the team list's 50 (added
// in the CRM); past this bound the read says so (teamMore) and the screen asks for the CRM instead (CodeAnt on #840).
export const KNOWN_LIMIT = 1000;

// What loadSetup adds for the wizard: documents, team, saved operations. A missing documents table (update not
// applied yet) is reported, not treated as an error.
export async function loadOnboarding(admin: SupabaseClient, businessId: string, setupData: Json) {
  const [docs, staff] = await Promise.all([
    admin.from("business_verification_documents")
      .select("id, kind, file_name, mime_type, size_bytes, status, review_note, created_at, reviewed_at")
      .eq("business_id", businessId).neq("status", "replaced").order("created_at", { ascending: false }),
    // the exact count says whether there are more: PostgREST answers at most max_rows rows (1000, config.toml) whatever
    // the limit asks for, so one row past the bound can't be read (CodeAnt on #840, 4935329898)
    admin.from("staff_members").select("id, name, title, phone, email", { count: "exact" }).eq("business_id", businessId).eq("is_active", true).order("sort_order").order("name").limit(KNOWN_LIMIT),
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
    team: (staff.data ?? []).slice(0, KNOWN_LIMIT),
    // more active members than the screen got (past KNOWN_LIMIT, or past a lower max_rows): the screen saves nothing
    teamMore: (staff.count ?? 0) > Math.min((staff.data ?? []).length, KNOWN_LIMIT),
    hours: hours ?? [],
    operations: (setupData.operations && typeof setupData.operations === "object") ? setupData.operations : null,
    spamAvailable: !spam.error,
    spam: spam.error ? null : spam.data,
  };
}

// Finishing Create Business needs no document (D-296): the owner verifies their photo ID after the invitation, in their
// own setup, and the business can't go live before it is verified (zella_activation_checks). The read stays, so a
// documents table that can't be read is still reported (available: false); it never stops the finish (CodeAnt on #832).
export async function documentsReady(admin: SupabaseClient, businessId: string) {
  const { error } = await admin.from("business_verification_documents")
    .select("kind, status").eq("business_id", businessId).neq("status", "replaced");
  return { ready: true, missing: [] as string[], available: !error };
}

// The required kinds a business still needs: none uploaded, or only rejected ones (replaced rows left out first).
// Shared with the Verification page's Missing documents list (lifecycle.ts, UI-11).
export function missingDocuments(docs: { kind: string; status: string }[]): string[] {
  const ok = new Set(docs.filter((d) => d.status !== "rejected" && d.status !== "replaced").map((d) => d.kind));
  return REQUIRED_DOCUMENTS.filter((k) => !ok.has(k));
}
