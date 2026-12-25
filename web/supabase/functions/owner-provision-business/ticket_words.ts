// What a support ticket says is the business's own words (an integration request's subject holds the start of its note). Support shows a ticket only to an
// admin with support.manage, so every other read of those words asks for the same permission: the audit record (the Audit logs page, its export, a business's
// activity) and the platform alerts (alerts_list). Audit of 25 Dec 2026. Nothing stored is changed: the words are left out on reading, and the answer says so.
export const TICKET_WORDS_PERMISSION = "support.manage";
// what stands where the words were, so the list, the raw record, the export and a web app older than this all say why
export const TICKET_WORDS_HIDDEN = "Not shown. Needs Support access.";

type Data = Record<string, unknown> | null | undefined;
type AuditRow = { action?: unknown; entity_type?: unknown; old_data?: unknown; new_data?: unknown };

// An audit row about a ticket: a business's request (zella_business_request writes business.request_<kind> with the subject) and an admin's own ticket actions.
export function isTicketAudit(row: AuditRow): boolean {
  const action = typeof row.action === "string" ? row.action : "";
  return row.entity_type === "support_ticket" || action.startsWith("business.request_") || action.startsWith("ticket.");
}

// The fields of such a row that are never somebody's words: a status, a priority, a category, who it is assigned to, and that a note or a reply was added.
// Anything else (the subject today, whatever is added later) is left out: the list is what may be shown, so a new field is hidden until it is put here.
const PLAIN_FIELDS = new Set(["status", "priority", "category", "assigned_to", "note_added", "reply_added"]);
// a value that is a yes or no, a number, an id or one stored word, or a change from one of those to another
const plainValue = (v: unknown): boolean => v === null || typeof v === "boolean" || typeof v === "number" ||
  (typeof v === "string" && /^[a-z0-9_-]{0,40}$/i.test(v));
const plain = (v: unknown): boolean => plainValue(v) ||
  (typeof v === "object" && v !== null && !Array.isArray(v) && Object.keys(v).every((k) => ["from", "to"].includes(k)) && Object.values(v).every(plainValue));

function withoutWords(data: unknown): [unknown, boolean] {
  if (data === null || data === undefined) return [data, false];
  if (typeof data !== "object" || Array.isArray(data)) return [TICKET_WORDS_HIDDEN, true];
  let hidden = false;
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(data as Record<string, unknown>)) {
    if (PLAIN_FIELDS.has(k) && plain(v)) out[k] = v;
    else { out[k] = TICKET_WORDS_HIDDEN; hidden = true; }
  }
  return [out, hidden];
}

// One audit row for an admin: as stored when they have Support access or the row is not about a ticket; otherwise each field that may hold words says
// TICKET_WORDS_HIDDEN instead, and the row says ticket_words_hidden. The field names stay, so what changed is still on record for the reader.
export function ticketAuditFor<T extends object>(row: T, shown: boolean): T & { ticket_words_hidden?: true } {
  const r = row as AuditRow;
  if (shown || !isTicketAudit(r)) return row;
  const [oldData, a] = withoutWords(r.old_data), [newData, b] = withoutWords(r.new_data);
  return a || b ? { ...row, old_data: oldData as Data, new_data: newData as Data, ticket_words_hidden: true } : row;
}

// The alerts the ticket trigger raises. One written before sql/zella_ticket_subjects.sql holds the start of the ticket's subject in its detail; one written
// after it says meta.words = "none". The same rule as the database's zella_alert_ticket_words, which row security and the alert email use.
export const TICKET_ALERT_KINDS = ["support_urgent_ticket", "support_cancellation_request", "support_plan_change_request"];
export function alertHoldsTicketWords(kind: unknown, meta: unknown): boolean {
  if (typeof kind !== "string") return true;   // fails closed
  const words = meta && typeof meta === "object" ? (meta as Record<string, unknown>).words : undefined;
  return TICKET_ALERT_KINDS.includes(kind) && words !== "none";
}

// One alert for an admin: without Support access the detail of an alert that may hold a ticket's words is replaced, and the row says so. Nothing else of the
// alert is words (its title is fixed by its kind). `meta` is read only to decide and is never sent on.
// deno-lint-ignore no-explicit-any
export function ticketAlertFor<T extends Record<string, any>>(row: T, shown: boolean): Omit<T, "meta"> & { ticket_words_hidden?: true } {
  const { meta, ...rest } = row;
  if (shown || !alertHoldsTicketWords(row.kind, meta)) return rest;
  return { ...rest, detail: TICKET_WORDS_HIDDEN, ticket_words_hidden: true };
}
