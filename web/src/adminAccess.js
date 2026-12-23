// Users & access: what the page says after an admin's access changes (ACC-18).

// After a removal or role change, owner-provision-business signs the person out on every device and returns how many
// sessions ended (sessionsEnded), or null with sessionsWarning when that failed.
export function signedOutText(result) {
  const n = result?.sessionsEnded;
  if (n === null || n === undefined) return result?.sessionsWarning ?? "";
  if (n === 0) return "They had no signed in devices.";
  return `They were signed out on ${n === 1 ? "1 device" : `${n} devices`}.`;
}

export const SIGNED_OUT_EVERYWHERE = "They will be signed out on every device.";

// ACC-19: granting or changing admin access needs an authenticator code entered in the last 5 minutes. The server
// answers FRESH_CODE_REQUIRED; Users & access asks for a new code (verifyMfaCode in mfa.js issues a session with a
// new code time) and runs the same change again.
export const needsFreshCode = (err) => err?.code === "FRESH_CODE_REQUIRED";

// ACC-15: why the server refused an admin request, in words.
const REFUSAL_REASONS = {
  NOT_ADMIN: "Not a Zella Voice admin",
  MFA_REQUIRED: "Two step sign in code not entered",
  MFA_SETUP_REQUIRED: "Two step sign in not set up",
  NOT_PERMITTED: "Their role doesn't allow it",
};
export function refusalReason(r) {
  const base = REFUSAL_REASONS[r?.code] ?? "Refused";
  return r?.code === "NOT_PERMITTED" && r.permission ? `${base} (${r.permission})` : base;
}

// ACC-12: the Action filter lists every audit action in the shared list (web/supabase/functions/_shared/catalog.json),
// by label; the page's labels come from the same list, falling back to ownerFormat.js.
export function auditActionOptions(catalog) {
  return Object.entries(catalog?.audit_actions ?? {}).map(([value, label]) => ({ value, label })).sort((a, b) => a.label.localeCompare(b.label));
}

// The filters to send: empty ones are left out.
export function auditQuery(f) {
  return Object.fromEntries(Object.entries(f ?? {}).map(([k, v]) => [k, typeof v === "string" ? v.trim() : v]).filter(([, v]) => v));
}

// OPS-25: business hours in words ("3.5 business hours", "Under an hour").
export function businessHoursText(h) {
  if (h === null || h === undefined || !Number.isFinite(h)) return "";
  if (h < 1) return "under a business hour";
  const n = Math.round(h * 10) / 10;
  return `${n} business ${n === 1 ? "hour" : "hours"}`;
}

// Audit logs (owner approved kit mock-up, 20 Dec 2026): the record type filter is a list in words, never a raw table
// name. A plural name is the table the database's own audit trigger records (a system record, hidden unless "Show
// system changes" is on); a singular name is a record an admin action names.
export const RECORD_TYPES = [
  ["business", "Business"], ["business_invitation", "Invitation"], ["ai_agent", "AI receptionist"], ["industry", "Industry"],
  ["platform_setting", "Platform setting"], ["platform_admin", "Zella Voice admin"], ["mfa_factor", "Authenticator"],
  ["pricing_catalog", "Price list"], ["scheduled_job", "Scheduled job"], ["user", "Person"], ["audit_logs", "Audit log export"],
  ["businesses", "Business (system record)"], ["platform_settings", "Platform setting (system record)"],
  ["automations", "Automations (system record)"], ["ai_agents", "AI receptionist (system record)"],
  ["business_modules", "Modules (system record)"],
];
const RECORD_WORDS = Object.fromEntries(RECORD_TYPES);
// A record type in words; one not in the list is spelled out from its name (never shown raw with underscores).
export function recordTypeLabel(type) {
  if (!type) return "";
  if (Object.hasOwn(RECORD_WORDS, type)) return RECORD_WORDS[type];
  const t = String(type).replace(/_/g, " ");
  return t.charAt(0).toUpperCase() + t.slice(1);
}
// The automatic records the database's audit trigger writes (privileged_insert, _update, _delete): they name the
// table and fields, never the values.
export const isSystemRecord = (action) => /^privileged_(insert|update|delete)$/.test(String(action ?? ""));
// Who made an audit entry, one rule for the whole entry panel: a person when the entry has one (a system record can,
// from zella_request_actor), the database otherwise; and whether the database's audit trigger wrote it (a system record)
// An automatic approval (D-356) shows the words the server sends for it, whether or not its row has a person.
export const entryWho = (log) => ({ person: Boolean(log?.user_id) || log?.new_data?.actor === "zella_voice_automatic_approval", recordedByDatabase: isSystemRecord(log?.action) });
// How many filters are on, for the phone's Filters button (the system switch counts when it is on).
export function filtersOn(f) {
  return Object.entries(f ?? {}).filter(([k, v]) => (k === "system" ? v === true : typeof v === "string" ? v.trim() : v)).length;
}
