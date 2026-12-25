// What a support ticket says reaches only an admin with support.manage (audit of 25 Dec 2026): the audit record (the Audit logs page, its export, a business's
// activity) and the platform alerts (alerts_list). One admin with one set of permissions at a time, and the whole answer is searched for the seeded words.
import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { accessHandlers } from "./access.ts";
import { adminPermissions, businessDetail, type DetailDeps } from "./detail.ts";
import { settingsHandlers } from "./settings.ts";
import { TICKET_WORDS_HIDDEN, TICKET_WORDS_PERMISSION, alertHoldsTicketWords, isTicketAudit, ticketAlertFor, ticketAuditFor } from "./ticket_words.ts";

// index.ts starts the server when it is run, never when it is imported
const { auditLogList, permissionFor } = await import("./index.ts");

const WORDS = /QUOKKA7|WOMBAT3|NUMBAT9|BILBY5|DINGO2/;   // what the made up tickets say
const BIZ = "7c500000-0000-4000-8000-0000000000a1";
const at = (n: number) => `2026-12-25T10:00:0${n}.000000+00:00`;
const AUDIT = [
  // a business's request, as zella_business_request writes it; an integration request's subject holds the start of its note
  { id: "7c500000-0000-4000-8000-000000000101", action: "business.request_issue", business_id: BIZ, user_id: "u1", entity_type: "support_ticket", entity_id: "t1", old_data: null, new_data: { subject: "Freezer broke QUOKKA7, call 555 010 4477" }, ip_address: null, user_agent: null, created_at: at(9) },
  { id: "7c500000-0000-4000-8000-000000000102", action: "business.request_feature", business_id: BIZ, user_id: "u1", entity_type: "support_ticket", entity_id: "t2", old_data: null, new_data: { subject: "Integration request: please connect WOMBAT3" }, ip_address: null, user_agent: null, created_at: at(8) },
  // a ticket an admin opened, and what an admin changed on one: no words in a change
  { id: "7c500000-0000-4000-8000-000000000103", action: "ticket.created", business_id: BIZ, user_id: "u9", entity_type: "support_ticket", entity_id: "t3", old_data: null, new_data: { subject: "Opened for them DINGO2" }, ip_address: "203.0.113.9", user_agent: "Test browser", created_at: at(7) },
  { id: "7c500000-0000-4000-8000-000000000104", action: "ticket.updated", business_id: BIZ, user_id: "u9", entity_type: "support_ticket", entity_id: "t3", old_data: null, new_data: { status: { from: "open", to: "in_progress" }, priority: { from: "normal", to: "urgent" }, assigned_to: { from: null, to: "7c500000-0000-4000-8000-000000000022" }, note_added: true, reply_added: true }, ip_address: null, user_agent: null, created_at: at(6) },
  // a field nobody has placed yet is hidden too, also in the values before
  { id: "7c500000-0000-4000-8000-000000000105", action: "ticket.updated", business_id: BIZ, user_id: "u9", entity_type: "support_ticket", entity_id: "t3", old_data: { summary: "Before NUMBAT9" }, new_data: { summary: "After NUMBAT9", status: "A sentence, not a status: BILBY5" }, ip_address: null, user_agent: null, created_at: at(5) },
  // nothing to do with a ticket: as stored for everyone who may read the audit record
  { id: "7c500000-0000-4000-8000-000000000106", action: "business.suspended", business_id: BIZ, user_id: "u9", entity_type: "business", entity_id: BIZ, old_data: { suspended_at: null }, new_data: { reason: "Asked by the owner", subject: "not a ticket" }, ip_address: null, user_agent: null, created_at: at(4) },
];
const ALERTS = [
  // from before sql/zella_ticket_subjects.sql: the start of the subject is in the detail
  { id: "a1", kind: "support_urgent_ticket", severity: "urgent", business_id: BIZ, title: "Urgent support request", detail: "Maple Test Salon: Old words BILBY5 before the change", meta: { ticket_id: "t0" }, status: "open", occurrences: 1 },
  { id: "a2", kind: "support_cancellation_request", severity: "urgent", business_id: BIZ, title: "A business asked to cancel", detail: "Maple Test Salon: Closing WOMBAT3", meta: {}, status: "open", occurrences: 1 },
  { id: "a3", kind: "support_plan_change_request", severity: "info", business_id: BIZ, title: "A business asked for a plan change", detail: "Maple Test Salon: More minutes NUMBAT9", meta: null, status: "open", occurrences: 1 },
  // after it: the business and the ticket's reference, marked as holding no words
  { id: "a4", kind: "support_urgent_ticket", severity: "urgent", business_id: BIZ, title: "Urgent support request", detail: "Maple Test Salon. Ticket ZV 7D020674, in Support.", meta: { ticket_id: "t1", words: "none" }, status: "open", occurrences: 1 },
  { id: "a5", kind: "provider_down", severity: "urgent", business_id: null, title: "Telnyx is not responding", detail: "Two checks in a row failed", meta: {}, status: "open", occurrences: 2 },
];

// every table answers with its rows whatever is asked of it; each read is recorded with the columns it asked for
function fake(rows: Record<string, unknown[]>) {
  const reads: { table: string; select?: string }[] = [];
  const rpcs: string[] = [];   // every database function asked for; each answers as one that is not there
  const client = {
    auth: { admin: { getUserById: (id: string) => Promise.resolve({ data: { user: { id, email: `${id}@people.test`, factors: [] } }, error: null }) } },
    rpc: (name: string) => { rpcs.push(name); return Promise.resolve({ data: null, error: { code: "PGRST202", message: "missing" } }); },
    from(table: string) {
      const read = { table, select: undefined as string | undefined };
      reads.push(read);
      let data = rows[table] ?? [];
      const result = () => ({ data, error: null, count: data.length });
      const chain: Record<string, unknown> = {
        select: (cols: string) => ((read.select = cols), chain),
        maybeSingle: () => Promise.resolve({ ...result(), data: data[0] ?? null }),
        then: (resolve: (v: unknown) => unknown) => resolve(result()),
        // "action in (...)" really narrows (business_detail's Support access list reads its own two actions)
        in: (col: string, list: unknown[]) => { if (col === "action") data = data.filter((r) => list.includes((r as Record<string, unknown>)[col])); return chain; },
      };
      for (const f of ["eq", "order", "limit", "is", "neq", "gte", "gt", "lt", "not", "or", "ilike", "range"]) chain[f] = () => chain;
      return chain;
    },
  };
  return { client: client as unknown as SupabaseClient, reads, rpcs };
}

// One admin, one set of permissions at a time. The role is a restricted one whose permissions are made up for the check, read as index.ts reads them.
const SETS: [string[], boolean][] = [
  [["businesses.view"], false], [["support.manage"], true], [["audit.view"], false], [["businesses.view", "audit.view"], false],
  [["businesses.view", "audit.view", "support.manage"], true], [[], false],
];
const canOf = (perms: string[]) => adminPermissions(fake({ platform_role_permissions: perms.map((permission) => ({ permission })) }).client, "support_admin");
const InputError = class extends Error { status: number; constructor(m: string, s = 400) { super(m); this.status = s; } };
const kit = { InputError, requireId: (v: unknown) => String(v), text: (v: unknown, max = 200) => (typeof v === "string" ? v.trim().slice(0, max) : ""), ticketAlertFor };
const text = (v: unknown) => JSON.stringify(v);

Deno.test("the permission is Support's own, and each read keeps the permission it had", () => {
  assertEquals(TICKET_WORDS_PERMISSION, "support.manage");
  assertEquals(permissionFor("tickets_list"), TICKET_WORDS_PERMISSION);
  assertEquals([permissionFor("audit_logs"), permissionFor("audit_export"), permissionFor("business_detail"), permissionFor("alerts_list")], ["audit.view", "audit.view", "businesses.view", "businesses.view"]);
});

Deno.test("audit_logs: a ticket's words only with support.manage, and the answer says when they were left out", async () => {
  for (const [perms, shown] of SETS) {
    const words = (await canOf(perms)).has(TICKET_WORDS_PERMISSION);
    assertEquals(words, shown, perms.join(" and ") || "no permission");
    // deno-lint-ignore no-explicit-any
    const out: any = await auditLogList(fake({ audit_logs: AUDIT, businesses: [{ id: BIZ, name: "Maple Test Salon" }], platform_admins: [] }).client, {}, "support_admin", words);
    assertEquals(WORDS.test(text(out)), shown, `${perms.join(" and ") || "no permission"}: ${text(out).match(WORDS)?.[0] ?? "no word"} in the answer`);
    assertEquals(out.ticketWordsShown, shown);
    assertEquals(out.logs.length, AUDIT.length, "every entry is still listed");
    // deno-lint-ignore no-explicit-any
    const by = Object.fromEntries(out.logs.map((l: any) => [l.id.slice(-3), l]));
    assertEquals(by["104"].new_data, AUDIT[3].new_data, "a change of status, priority or assignee holds no words and is as stored");
    assertFalse("ticket_words_hidden" in by["104"]);
    assertEquals(by["106"].new_data, AUDIT[5].new_data, "an entry that is not about a ticket is as stored");
    if (shown) { assertEquals(by["101"].new_data, AUDIT[0].new_data); assertFalse(out.logs.some((l: { ticket_words_hidden?: boolean }) => l.ticket_words_hidden)); continue; }
    for (const n of ["101", "102", "103"]) {
      assertEquals(by[n].new_data, { subject: TICKET_WORDS_HIDDEN }, "the field's name stays, what it says is left out");
      assertEquals(by[n].ticket_words_hidden, true);
    }
    assertEquals([by["105"].old_data, by["105"].new_data], [{ summary: TICKET_WORDS_HIDDEN }, { summary: TICKET_WORDS_HIDDEN, status: TICKET_WORDS_HIDDEN }]);
    assertEquals([by["103"].ip_address, by["103"].user_agent, by["103"].actor, by["103"].business_name], ["203.0.113.9", "Test browser", "u9@people.test", "Maple Test Salon"], "who, where and when are as before");
  }
});

Deno.test("audit_export: the file holds a ticket's words only with support.manage", async () => {
  for (const [perms, shown] of SETS) {
    const words = (await canOf(perms)).has(TICKET_WORDS_PERMISSION);
    // the export itself is for a Zella Voice owner or a super admin only (AUDIT_EXPORT_ROLES), who hold every permission today; the file follows the same
    // rule as the page all the same, so it stays right if that list is ever widened
    // deno-lint-ignore no-explicit-any
    const out: any = await accessHandlers(fake({ audit_logs: AUDIT, businesses: [{ id: BIZ, name: "Maple Test Salon" }] }).client, {}, "me", kit, "super_admin", null, () => Promise.resolve(words)).handlers.audit_export();
    assertEquals(WORDS.test(text(out)), shown, `${perms.join(" and ") || "no permission"}: ${text(out).match(WORDS)?.[0] ?? "no word"} in the file`);
    assertEquals(out.ticketWordsShown, shown);
    assertEquals(out.rows, AUDIT.length);
    assertEquals(out.csv.includes(TICKET_WORDS_HIDDEN), !shown, "the file says where words were left out");
    assertEquals(out.ticketWordsHiddenRows, shown ? 0 : 4, "and the answer in how many entries");
    assert(out.csv.includes("Asked by the owner"), "an entry that is not about a ticket is exported as stored");
  }
  // deno-lint-ignore no-explicit-any
  const out: any = await accessHandlers(fake({ audit_logs: AUDIT }).client, {}, "me", kit, "zella_owner").handlers.audit_export();
  assertFalse(WORDS.test(text(out)), "asked without saying who may see the words: left out (fails closed)");
  assertEquals(out.ticketWordsShown, false);
});

const deps: DetailDeps = { loadSetup: () => Promise.resolve({ business: { id: BIZ, industry_id: "ind", timezone: "America/New_York" }, modules: [], automations: [], receptionist: { agentId: "ag1", escalationRules: {} } }) };
Deno.test("business_detail: the activity list holds a ticket's words only with support.manage", async () => {
  for (const [perms, shown] of SETS) {
    const can = await canOf(perms);
    const db = fake({ industries: [{ id: "ind", name: "Salon" }], audit_logs: AUDIT });
    // deno-lint-ignore no-explicit-any
    const out: any = await businessDetail(db.client, BIZ, can, deps);
    const activity = can.has("audit.view");
    assertEquals(out.activity.length, activity ? AUDIT.length : 0, "the activity list itself needs audit.view, as before");
    assertEquals(WORDS.test(text(out.activity)), activity && shown, `${perms.join(" and ") || "no permission"}: ${text(out.activity).match(WORDS)?.[0] ?? "no word"} in the activity`);
    if (activity && !shown) {
      // deno-lint-ignore no-explicit-any
      const hidden = out.activity.filter((l: any) => l.ticket_words_hidden).map((l: any) => l.id.slice(-3));
      assertEquals(hidden, ["101", "102", "103", "105"]);
      assertEquals(out.activity[0].new_data, { subject: TICKET_WORDS_HIDDEN });
      assertEquals(out.activity[5].new_data, AUDIT[5].new_data);
    }
    // Support access (who opened the business and why) reads its own two actions, which are never about a ticket
    assertFalse(WORDS.test(text(out.supportAccess ?? [])));
    assertEquals(out.ticketSubjectsShown, shown, "the page's one answer for the ticket list and the activity");
    assertFalse("activityTicketWordsShown" in out);
    // the same rule decides whether the ticket list's subject column is read at all (#1021)
    assertEquals(/\bsubject\b/.test(db.reads.find((r) => r.table === "support_tickets")?.select ?? ""), shown);
  }
});

Deno.test("alerts_list: the detail of an alert that may hold a ticket's words only with support.manage", async () => {
  for (const [perms, shown] of SETS) {
    const words = (await canOf(perms)).has(TICKET_WORDS_PERMISSION);
    const { client, reads } = fake({ platform_alerts: ALERTS, businesses: [{ id: BIZ, name: "Maple Test Salon" }] });
    // deno-lint-ignore no-explicit-any
    const out: any = await settingsHandlers(client, {}, { userId: "me", role: "support_admin", platformOwner: false, aal: "aal2", mfa: true, ticketWords: () => Promise.resolve(words) }, kit as never).handlers.alerts_list();
    assertEquals(WORDS.test(text(out)), shown, `${perms.join(" and ") || "no permission"}: ${text(out).match(WORDS)?.[0] ?? "no word"} in the answer`);
    assertEquals(out.ticketWordsShown, shown);
    assertEquals(out.rows.length, ALERTS.length, "every alert is still listed");
    assert(/\bmeta\b/.test(reads.find((r) => r.table === "platform_alerts")?.select ?? ""), "meta is read to tell an alert that holds no words");
    assertFalse(out.rows.some((a: object) => "meta" in a), "and is never sent on");
    // deno-lint-ignore no-explicit-any
    const by = Object.fromEntries(out.rows.map((a: any) => [a.id, a]));
    assertEquals(by.a4.detail, ALERTS[3].detail, "an alert written since holds no words and is shown to everyone");
    assertEquals(by.a5.detail, ALERTS[4].detail, "an alert that is not about a ticket is as stored");
    assertEquals([by.a1.title, by.a1.business_name, by.a1.severity], ["Urgent support request", "Maple Test Salon", "urgent"], "what kind of request and which business are as before");
    for (const id of ["a1", "a2", "a3"]) {
      assertEquals(by[id].detail, shown ? ALERTS.find((a) => a.id === id)!.detail : TICKET_WORDS_HIDDEN);
      assertEquals(by[id].ticket_words_hidden, shown ? undefined : true);
    }
  }
  // deno-lint-ignore no-explicit-any
  const out: any = await settingsHandlers(fake({ platform_alerts: ALERTS }).client, {}, { userId: "me", role: "zella_owner", platformOwner: true, aal: "aal2", mfa: true }, kit as never).handlers.alerts_list();
  assertFalse(WORDS.test(text(out)), "asked without saying who may see the words: left out (fails closed)");
  // and without the rule itself nothing is sent at all
  const e = await settingsHandlers(fake({ platform_alerts: ALERTS }).client, {}, { userId: "me", role: "zella_owner", platformOwner: true, aal: "aal2", mfa: true, ticketWords: () => Promise.resolve(true) },
    { ...kit, ticketAlertFor: undefined } as never).handlers.alerts_list().catch((x) => x);
  assert(e instanceof Error && /ticketAlertFor/.test(e.message));
});

// The landing order is this function, then the web app, then sql/zella_ticket_subjects.sql. So it must be right against the database as it is before
// that file: no zella_alert_ticket_words, no zella_admin_alerts_left_out, the old trigger still writing the subject, and no alert marked as holding no words.
Deno.test("before sql/zella_ticket_subjects.sql: no read calls a function of that file, and an alert the old trigger writes today is one that may hold words", async () => {
  const NEW = ["zella_alert_ticket_words", "zella_admin_alerts_left_out"];
  const today = [   // as the trigger in production writes them: the subject in the detail, only the ticket's id in meta
    { id: "n1", kind: "support_urgent_ticket", severity: "urgent", business_id: BIZ, title: "Urgent support request", detail: "Maple Test Salon: Freezer broke QUOKKA7", meta: { ticket_id: "t9" }, status: "open", occurrences: 1 },
    { id: "n2", kind: "provider_down", severity: "urgent", business_id: null, title: "Telnyx is not responding", detail: "Two checks in a row failed", meta: {}, status: "open", occurrences: 1 },
  ];
  for (const words of [false, true]) {
    const db = fake({ platform_alerts: today, audit_logs: AUDIT, businesses: [{ id: BIZ, name: "Maple Test Salon" }], platform_admins: [], industries: [{ id: "ind", name: "Salon" }] });
    // deno-lint-ignore no-explicit-any
    const alerts: any = await settingsHandlers(db.client, {}, { userId: "me", role: "support_admin", platformOwner: false, aal: "aal2", mfa: true, ticketWords: () => Promise.resolve(words) }, kit as never).handlers.alerts_list();
    assertEquals(db.rpcs, [], "alerts_list calls no database function at all");
    assertEquals(alerts.rows.map((a: { detail: string }) => a.detail), [words ? today[0].detail : TICKET_WORDS_HIDDEN, today[1].detail]);
    assertEquals(WORDS.test(text(alerts)), words);
    await auditLogList(db.client, {}, "support_admin", words);
    await accessHandlers(db.client, {}, "me", kit, "super_admin", null, () => Promise.resolve(words)).handlers.audit_export();
    assertEquals(db.rpcs, [], "nor do the audit log and its export");
    await businessDetail(db.client, BIZ, new Set(words ? ["businesses.view", "audit.view", "support.manage"] : ["businesses.view", "audit.view"]), deps);
    assertEquals(db.rpcs.filter((n) => NEW.includes(n)), [], "a business's page calls its own functions, none of that file's");
  }
  for (const f of ["index.ts", "access.ts", "detail.ts", "settings.ts", "ticket_words.ts"]) {
    const src = await Deno.readTextFile(new URL(`./${f}`, import.meta.url));
    for (const n of NEW) assertFalse(new RegExp(`rpc\\(\\s*["']${n}["']`).test(src), `${f} must not call ${n}`);
  }
});

Deno.test("which audit rows and which alerts are about a ticket", () => {
  assert(isTicketAudit({ action: "business.request_cancellation", entity_type: "support_ticket" }));
  assert(isTicketAudit({ action: "business.request_feature", entity_type: null }), "by its action alone");
  assert(isTicketAudit({ action: "anything", entity_type: "support_ticket" }), "by its record alone");
  assert(isTicketAudit({ action: "ticket.created" }));
  assertFalse(isTicketAudit({ action: "business.requested_activation", entity_type: "business" }));
  assertFalse(isTicketAudit({ action: "support.access_opened", entity_type: "support_access_grant" }));
  // the same answers as the database's zella_alert_ticket_words (tests/ticket_subjects/run.sh has the same seven)
  assertEquals([["support_urgent_ticket", {}], ["support_cancellation_request", { ticket_id: "x" }], ["support_plan_change_request", null], ["support_urgent_ticket", { words: "none" }],
    ["provider_down", {}], [null, { words: "none" }], ["support_urgent_ticket", { words: "some" }]].map(([k, m]) => alertHoldsTicketWords(k, m)), [true, true, true, false, false, true, true]);
  // a row that is not an object where one is expected, and a row with nothing recorded
  assertEquals(ticketAuditFor({ action: "ticket.created", new_data: "DINGO2" }, false) as unknown, { action: "ticket.created", old_data: undefined, new_data: TICKET_WORDS_HIDDEN, ticket_words_hidden: true });
  assertEquals(ticketAuditFor({ action: "ticket.created", old_data: null, new_data: null }, false) as unknown, { action: "ticket.created", old_data: null, new_data: null });
  assertEquals(ticketAlertFor({ kind: "support_urgent_ticket", detail: "x BILBY5", meta: {} }, true) as unknown, { kind: "support_urgent_ticket", detail: "x BILBY5" });
});

Deno.test("index.ts asks once who may see a ticket's words and hands it to each read", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assert(src.includes('const ticketWords = async () => (await adminPermissions(adminClient, ownerRole ?? "")).has(TICKET_WORDS_PERMISSION);'), "from the same permission set business_detail gets");
  assert(src.includes("audit_logs: async () => auditLogList(adminClient, fields, ownerRole, await ticketWords()),"));
  assert(/settingsHandlers\(adminClient, fields, \{[^}]*ticketWords[^}]*\},\s*\{[^}]*\bticketAlertFor\b/.test(src), "alerts_list");
  assert(/accessHandlers\(adminClient, fields, user\.id, \{ InputError, requireId \}, ownerRole,\s*enrollmentProof === null \? null : enrollmentProof \+ FRESH_CODE_MAX_AGE_SECONDS, ticketWords\)/.test(src), "audit_export");
});
