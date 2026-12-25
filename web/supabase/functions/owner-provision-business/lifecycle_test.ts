import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DRAFT_ABANDON_DAYS_DEFAULT, LIFECYCLE_PERMISSIONS, draftAges, latestAuditAt, lifecycleHandlers, trackSetup, type LifecycleKit } from "./lifecycle.ts";
import { PERMISSIONS } from "./settings.ts";
import { ONBOARDING_PERMISSIONS } from "./onboarding.ts";
import { PLATFORM_PERMISSIONS } from "./platform.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit: LifecycleKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v) => { const id = String(v ?? ""); if (!/^[0-9a-f-]{36}$/.test(id)) throw new InputError("A valid business is required"); return id; }, InputError,
};
type Call = { fn: string; args: Record<string, unknown> };
const rpcAdmin = (answer: (call: Call) => { data: unknown; error: unknown }, calls: Call[]) =>
  ({ rpc: async (fn: string, args: Record<string, unknown>) => { const c = { fn, args }; calls.push(c); return answer(c); } }) as unknown as SupabaseClient;
const KEY = "c1000000-0000-0000-0000-000000000001";
const BIZ = "b1000000-0000-0000-0000-000000000001";

Deno.test("every lifecycle action has a permission, and none shadows an existing action", () => {
  for (const [action, permission] of Object.entries(LIFECYCLE_PERMISSIONS)) {
    assertEquals(typeof permission, "string");
    assertEquals(action in PERMISSIONS || action in ONBOARDING_PERMISSIONS || action in PLATFORM_PERMISSIONS, false, action);
  }
  const handlers = lifecycleHandlers(rpcAdmin(() => ({ data: null, error: null }), []), {}, kit).handlers;
  assertEquals(Object.keys(handlers).sort(), Object.keys(LIFECYCLE_PERMISSIONS).sort());
  assertEquals(LIFECYCLE_PERMISSIONS.setup_check_duplicates, "businesses.manage");
});

// The first setup save makes the draft inside zella_setup_save_business (one transaction with its marker and audit row):
// with the wizard's creation key, or without one (an older wizard) through the one argument draft function.
// tests/setup_saves/run.sh checks both, and that a retry with the same key returns the same business unchanged.

Deno.test("setup_check_duplicates lists matches and keeps only known match kinds", async () => {
  const calls: Call[] = [];
  const admin = rpcAdmin(() => ({
    data: [{ id: BIZ, name: "Glow Dental", onboarding_status: "business_info", is_active: false, created_at: "2026-11-01T00:00:00Z", matched: ["name", "website", "<script>"] }],
    error: null,
  }), calls);
  const run = lifecycleHandlers(admin, { creationKey: KEY, business: { name: " Glow Dental ", phone: "555 201 3344", website: "glow.example" } }, kit).handlers.setup_check_duplicates;
  assertEquals(await run(), {
    checked: true,
    duplicates: [{ id: BIZ, name: "Glow Dental", onboardingStatus: "business_info", isActive: false, createdAt: "2026-11-01T00:00:00Z", matched: ["name", "website"] }],
  });
  assertEquals(calls[0], { fn: "zella_business_duplicates", args: { p_name: "Glow Dental", p_phone: "555 201 3344", p_website: "glow.example", p_exclude: null, p_creation_key: KEY } });
});

Deno.test("setup_check_duplicates: an answer that isn't a list is an unchecked result, never no duplicates", async () => {
  for (const data of [null, {}, "x"]) {
    const r = await lifecycleHandlers(rpcAdmin(() => ({ data, error: null }), []), { business: { name: "Glow" } }, kit).handlers.setup_check_duplicates();
    assertEquals(r, { duplicates: [], checked: false });
  }
});

Deno.test("setup_check_duplicates leaves the business itself out, refuses a bad id, and is empty before the migration", async () => {
  const calls: Call[] = [];
  const missing = rpcAdmin(() => ({ data: null, error: { code: "PGRST202", message: "missing" } }), calls);
  const handlers = (f: Record<string, unknown>) => lifecycleHandlers(missing, f, kit).handlers;
  assertEquals(await handlers({ business: { name: "Glow" }, businessId: BIZ }).setup_check_duplicates(), { duplicates: [], checked: false });
  assertEquals(calls[0].args.p_exclude, BIZ);
  await assertRejects(() => handlers({ business: { name: "Glow" }, businessId: "not-an-id" }).setup_check_duplicates(), InputError, "valid business");
  await assertRejects(() => handlers({ business: { name: "Glow" }, creationKey: "1; drop" }).setup_check_duplicates(), InputError, "creation key");
  calls.length = 0;
  assertEquals(await handlers({ business: {} }).setup_check_duplicates(), { duplicates: [], checked: false });
  assertEquals(calls.length, 0);
  const failing = rpcAdmin(() => ({ data: null, error: new Error("database down") }), []);
  await assertRejects(() => lifecycleHandlers(failing, { business: { name: "Glow" } }, kit).handlers.setup_check_duplicates(), Error, "database down");
});

type Removed = string[][];
const deleteAdmin = (answer: { data: unknown; error: unknown }, calls: Call[], removed: Removed, removeError: unknown = null) => ({
  rpc: async (fn: string, args: Record<string, unknown>) => { calls.push({ fn, args }); return answer; },
  storage: { from: (bucket: string) => ({ remove: async (paths: string[]) => { removed.push([bucket, ...paths]); return { error: removeError }; } }) },
}) as unknown as SupabaseClient;
const okDelete = { data: { business_id: BIZ, name: "Glow", paths: [`${BIZ}/owner_identity/a.pdf`, `${BIZ}/x/b.png`, "other-business/c.pdf"] }, error: null };
const deleteFields = { businessId: BIZ, confirmName: "Glow", reason: "Made by mistake" };

Deno.test("business_delete_draft: only a Zella Voice owner or super admin, before any database call", async () => {
  for (const role of [null, "read_only_admin", "support_admin", "platform_operations", "billing_admin", "security_admin"]) {
    const calls: Call[] = [];
    const err = await assertRejects(() => lifecycleHandlers(deleteAdmin(okDelete, calls, []), deleteFields, kit, "user", role).handlers.business_delete_draft(), InputError);
    assertEquals((err as InputError).status, 403);
    assertEquals(calls.length, 0);
  }
});

Deno.test("business_delete_draft needs the typed name and a reason", async () => {
  for (const f of [{ ...deleteFields, confirmName: " " }, { ...deleteFields, reason: "x" }]) {
    const calls: Call[] = [];
    await assertRejects(() => lifecycleHandlers(deleteAdmin(okDelete, calls, []), f, kit, "user", "zella_owner").handlers.business_delete_draft(), InputError);
    assertEquals(calls.length, 0);
  }
});

Deno.test("business_delete_draft passes the actor, removes only that business's files, and reports what is left", async () => {
  for (const role of ["zella_owner", "super_admin"]) {
    const calls: Call[] = []; const removed: Removed = [];
    const r = await lifecycleHandlers(deleteAdmin(okDelete, calls, removed), deleteFields, kit, "actor", role).handlers.business_delete_draft();
    assertEquals(calls[0], { fn: "zella_delete_draft_business", args: { p_business_id: BIZ, p_actor: "actor", p_confirm_name: "Glow", p_reason: "Made by mistake" } });
    assertEquals(removed, [["business-documents", `${BIZ}/owner_identity/a.pdf`, `${BIZ}/x/b.png`]]);
    assertEquals(r, { businessId: BIZ, name: "Glow", deleted: true, filesRemoved: 2, filesLeft: 0 });
  }
  const removed: Removed = [];
  const r = await lifecycleHandlers(deleteAdmin(okDelete, [], removed, new Error("storage down")), deleteFields, kit, "actor", "zella_owner").handlers.business_delete_draft();
  assertEquals((r as Record<string, unknown>).filesLeft, 2);
});

Deno.test("business_delete_draft removes its files in the other buckets too, only its own and only in known buckets", async () => {
  const calls: Call[] = []; const removed: Removed = [];
  const data = { ...okDelete.data, other_files: [`brand-assets/${BIZ}/logo.png`, `record-files/${BIZ}/r/1.pdf`, "brand-assets/other-business/logo.png", `voice-samples/${BIZ}/x.mp3`] };
  const r = await lifecycleHandlers(deleteAdmin({ data, error: null }, calls, removed), deleteFields, kit, "actor", "zella_owner").handlers.business_delete_draft();
  assertEquals(removed, [["business-documents", `${BIZ}/owner_identity/a.pdf`, `${BIZ}/x/b.png`], ["record-files", `${BIZ}/r/1.pdf`], ["brand-assets", `${BIZ}/logo.png`]]);
  assertEquals(r, { businessId: BIZ, name: "Glow", deleted: true, filesRemoved: 4, filesLeft: 0 });
  // storage refuses: everything left is counted
  const left = await lifecycleHandlers(deleteAdmin({ data, error: null }, [], [], new Error("down")), deleteFields, kit, "actor", "zella_owner").handlers.business_delete_draft();
  assertEquals((left as Record<string, unknown>).filesLeft, 4);
});

Deno.test("business_delete_draft explains why a business is not a draft, and keeps database errors", async () => {
  const cases: [string, number, string][] = [
    ["NOT_A_DRAFT: calls,phone_numbers", 409, "it has calls, it has phone numbers"],
    ["NOT_A_DRAFT: legal_hold,billing", 409, "it is on a legal hold, it has billing records"],
    ["NOT_A_DRAFT: email_code_unclassified,email_being_sent", 409, "it has an email of a kind Zella Voice hasn't placed yet (tell the Zella Voice developer), an email to it is being sent right now (try again in 10 minutes)"],
    ["EMAIL_BEING_SENT", 409, "being sent right now, so nothing was deleted"],
    ["NOT_A_DRAFT: number_being_bought,work_in_progress", 409, "a phone number is being bought for it (try again once the order is finished), Zella Voice is sending or saving something for it right now (try again in 45 minutes)"],
    ["NOT_A_DRAFT: email_domain_being_removed", 409, "its email domain is still being removed at the email provider (try again tomorrow)"], ["EMAIL_DOMAIN_BEING_REMOVED", 409, "still being removed at the email provider, so nothing was deleted"],
    ["NUMBER_BEING_BOUGHT", 409, "is being bought for this business, so nothing was deleted"], ["WORK_IN_PROGRESS", 409, "right now, so nothing was deleted"],
    ["NOT_A_DRAFT: calls,legal_hold,purge_list_incomplete,assistant_active", 409, "it has calls, it is on a legal hold, Zella Voice stores a new kind of data that deleting a business doesn't cover yet (tell the Zella Voice developer), its receptionist still answers calls"],
    ["PURGE_LIST_INCOMPLETE: new_table", 409, "nothing was deleted"],
    ["NAME_MISMATCH", 400, "doesn't match"], ["NOT_FOUND", 404, "not found"], ["NOT_ALLOWED", 403, "super admin"],
    ["BUSY: an invitation for this business is being accepted right now", 409, "Try again"],
  ];
  for (const [message, status, words] of cases) {
    const err = await assertRejects(() => lifecycleHandlers(deleteAdmin({ data: null, error: { message } }, [], []), deleteFields, kit, "actor", "zella_owner").handlers.business_delete_draft(), InputError);
    assertEquals((err as InputError).status, status);
    assertEquals(err.message.includes(words), true, err.message);
  }
  await assertRejects(() => lifecycleHandlers(deleteAdmin({ data: null, error: new Error("database down") }, [], []), deleteFields, kit, "actor", "zella_owner").handlers.business_delete_draft(), Error, "database down");
});

// A small stand in for the tables draftAges reads: platform_settings, audit_logs and platform_alerts.
// what zella_latest_audit_at answers for these audit rows: each business's newest time
const latestFrom = (audit: { business_id: string; created_at: string }[], ids: string[]) =>
  ids.map((id) => ({ business_id: id, latest: audit.filter((a) => a.business_id === id).map((a) => a.created_at).sort().at(-1) ?? null }));

function agesAdmin(opts: { setting?: unknown; audit?: { business_id: string; created_at: string }[]; raised?: string[]; alertFails?: boolean; drafts?: Record<string, unknown>[] }) {
  const alerts: Record<string, unknown>[] = [];
  const admin = {
    from: (table: string) => {
      const q: Record<string, unknown> = {};
      const chain = {
        select: () => chain, eq: (k: string, v: unknown) => { q[k] = v; return chain; }, in: () => chain, order: () => chain,
        maybeSingle: async () => ({ data: opts.setting === undefined ? null : { value: opts.setting }, error: null }),
        limit: async () => ({ data: (opts.audit ?? []).filter((a) => !q.business_id || a.business_id === q.business_id).sort((x, y) => y.created_at.localeCompare(x.created_at)), error: null }),
        is: () => chain, neq: () => chain,
        range: async (from: number) => ({ data: table === "businesses" && from === 0 ? (opts.drafts ?? []) : [], error: null }),
        then: (resolve: (v: unknown) => void) => resolve(table === "platform_alerts"
          ? (opts.alertFails ? { data: null, error: new Error("alerts down") } : { data: (opts.raised ?? []).map((business_id) => ({ business_id })), error: null })
          : { data: [], error: null }),
      };
      return chain;
    },
    rpc: async (fn: string, args: Record<string, unknown>) => {
      if (fn === "zella_latest_audit_at") return { data: latestFrom(opts.audit ?? [], args.p_business_ids as string[]), error: null };
      alerts.push({ fn, ...args }); return { data: null, error: null };
    },
  } as unknown as SupabaseClient;
  return { admin, alerts };
}
const NOW = Date.parse("2026-11-16T12:00:00Z");
const daysAgo = (d: number) => new Date(NOW - d * 86_400_000).toISOString();
const A = "a1000000-0000-0000-0000-000000000001", B = "a1000000-0000-0000-0000-000000000002", C = "a1000000-0000-0000-0000-000000000003";

Deno.test("draftAges: a draft untouched for 30 days is Abandoned, a recent audit entry counts as a change", async () => {
  const rows = [
    { id: A, name: "Old Draft", created_at: daysAgo(60), updated_at: daysAgo(45) },
    { id: B, name: "Saved Lately", created_at: daysAgo(60), updated_at: daysAgo(45) },
    { id: C, name: "New Draft", created_at: daysAgo(2), updated_at: daysAgo(2) },
  ];
  const { admin, alerts } = agesAdmin({ audit: [{ business_id: B, created_at: daysAgo(3) }, { business_id: A, created_at: daysAgo(40) }] });
  const { days, ages } = await draftAges(admin, rows, NOW);
  assertEquals(days, DRAFT_ABANDON_DAYS_DEFAULT);
  assertEquals(DRAFT_ABANDON_DAYS_DEFAULT, 30);
  assertEquals([ages.get(A)?.abandoned, ages.get(B)?.abandoned, ages.get(C)?.abandoned], [true, false, false]);
  assertEquals(ages.get(A)?.lastActivityAt, daysAgo(40));
  assertEquals(ages.get(B)?.lastActivityAt, daysAgo(3));
  assertEquals(alerts.length, 1);
  assertEquals(alerts[0].p_kind, "draft_abandoned");
  assertEquals(alerts[0].p_business_id, A);
  assertEquals(alerts[0].p_dedupe_key, `draft_abandoned:${A}`);
});

Deno.test("draftAges: alerts once ever per business, and the setting changes the days within limits", async () => {
  const rows = [{ id: A, name: "Old Draft", created_at: daysAgo(60), updated_at: daysAgo(20) }];
  const once = agesAdmin({ raised: [A], setting: 14 });
  const r = await draftAges(once.admin, rows, NOW);
  assertEquals([r.days, r.ages.get(A)?.abandoned, once.alerts.length], [14, true, 0]);
  for (const bad of [3, 1000, "soon", null]) {
    const x = agesAdmin({ setting: bad });
    assertEquals((await draftAges(x.admin, rows, NOW)).days, 30);
  }
  const fails = agesAdmin({ alertFails: true, setting: 14 });
  assertEquals((await draftAges(fails.admin, rows, NOW)).ages.get(A)?.abandoned, true);   // the page still loads
  assertEquals((await draftAges(agesAdmin({}).admin, [], NOW)).ages.size, 0);
});

Deno.test("privacy_overview lists cancelled businesses with their retention date and which are past it (BIZ-13c)", async () => {
  const { settingsHandlers } = await import("./settings.ts");
  const past = new Date(Date.now() - 86_400_000).toISOString(), later = new Date(Date.now() + 86_400_000 * 20).toISOString();
  const seen: string[] = [];
  const admin = {
    from: (table: string) => {
      const chain: Record<string, unknown> = {};
      const result = () => table === "businesses"
        ? { data: [{ id: A, name: "Old Co", cancelled_at: past, retention_until: past }, { id: B, name: "New Co", cancelled_at: past, retention_until: later }, { id: C, name: "No Date Co", cancelled_at: past, retention_until: null }], error: null }
        : { data: [], error: null };
      for (const m of ["select", "eq", "order", "limit", "in", "is"]) chain[m] = () => chain;
      chain.not = (col: string, op: string, v: unknown) => { seen.push(`${col} ${op} ${v}`); return chain; };
      chain.maybeSingle = async () => ({ data: null, error: null });
      chain.then = (resolve: (v: unknown) => void) => resolve(result());
      return chain;
    },
  } as unknown as SupabaseClient;
  const kitS = { ...kit, validTimezone: () => true, EMAIL_RE: /@/, UUID_RE: /./ };
  const r = await settingsHandlers(admin, {}, { userId: "u", role: "zella_owner", platformOwner: true, aal: "aal2", mfa: true }, kitS).handlers.privacy_overview() as Record<string, unknown>;
  assertEquals(seen, ["cancelled_at is null"]);
  assertEquals(r.retentionDays, 90);
  assertEquals(r.retentionSetting, "default");
  assertEquals((r.cancelled as { name: string; past_retention: boolean }[]).map((b) => [b.name, b.past_retention]), [["Old Co", true], ["New Co", false], ["No Date Co", false]]);
});

// A table stand in: every query on a table answers with that table's rows (or error); calls are recorded.
function tables(data: Record<string, unknown>, rpc: (fn: string, args: Record<string, unknown>) => { data: unknown; error: unknown } = () => ({ data: null, error: null })) {
  const calls: { table?: string; fn?: string; args?: Record<string, unknown> }[] = [];
  const admin = {
    from: (table: string) => {
      calls.push({ table });
      const answer = () => { const d = data[table]; return d instanceof Error || (d && typeof d === "object" && "code" in (d as object)) ? { data: null, error: d } : { data: d ?? null, error: null }; };
      const chain: Record<string, unknown> = {};
      for (const m of ["select", "eq", "neq", "in", "is", "order", "limit", "not"]) chain[m] = () => chain;
      // a page read: the table's rows on the first page, then nothing (as a short last page)
      chain.range = async (from: number) => { const r = answer(); return from === 0 || r.error ? r : { data: [], error: null }; };
      chain.maybeSingle = async () => { const r = answer(); return { ...r, data: Array.isArray(r.data) ? r.data[0] ?? null : r.data }; };
      chain.then = (resolve: (v: unknown) => void) => resolve(answer());
      return chain;
    },
    rpc: async (fn: string, args: Record<string, unknown>) => {
      calls.push({ fn, args });
      // zella_latest_audit_at answers from the audit_logs rows given, unless the test answers it itself
      if (fn === "zella_latest_audit_at") return { data: latestFrom((data.audit_logs ?? []) as { business_id: string; created_at: string }[], args.p_business_ids as string[]), error: null };
      return rpc(fn, args);
    },
  } as unknown as SupabaseClient;
  return { admin, calls };
}

Deno.test("documents_missing lists drafts and live businesses that miss the photo ID (a registration is optional, D-296), with the last request", async () => {
  const { admin } = tables({
    business_verification_documents: [
      { business_id: A, kind: "business_registration", status: "verified" }, { business_id: A, kind: "owner_identity", status: "pending_review" },
      { business_id: B, kind: "business_registration", status: "rejected" },
    ],
    businesses: [
      { id: A, name: "Complete Co", onboarding_status: "active", is_active: true, created_at: daysAgo(9) },
      { id: B, name: "Live Co", onboarding_status: "active", is_active: true, created_at: daysAgo(8) },
      { id: C, name: "Draft Co", onboarding_status: "owner_setup", is_active: false, created_at: daysAgo(1) },
    ],
    audit_logs: [{ business_id: B, created_at: daysAgo(2) }],
  });
  const r = await lifecycleHandlers(admin, {}, kit).handlers.documents_missing() as { rows: Record<string, unknown>[]; cooldownHours: number };
  assertEquals(r.rows.map((x) => [x.name, x.live, x.missing, x.last_requested_at]), [
    ["Live Co", true, ["owner_identity"], daysAgo(2)],
    ["Draft Co", false, ["owner_identity"], null],
  ]);
  assertEquals(r.cooldownHours, 24);
  const none = tables({ business_verification_documents: { code: "42P01", message: "relation does not exist" } });
  assertEquals(await lifecycleHandlers(none.admin, {}, kit).handlers.documents_missing(), { available: false, rows: [], required: ["owner_identity"] });
});

// before sql/zella_document_requests.sql: the database answers that zella_request_documents isn't there
const beforeAtomic = (other: (fn: string) => { data: unknown; error: unknown }) => (fn: string) =>
  fn === "zella_request_documents" ? { data: null, error: { code: "PGRST202", message: "Could not find the function" } } : other(fn);

Deno.test("document_request queues S4 to the owner and is audited; it waits out the cooldown and refuses when nothing is missing", async () => {
  const base = { businesses: [{ id: A, name: "Draft Co", email: "front@draft.test", cancelled_at: null }], business_verification_documents: [], business_invitations: [{ email: "Owner@Draft.test" }], audit_logs: [] };
  const { admin, calls } = tables(base, beforeAtomic(() => ({ data: "email-1", error: null })));
  const h = lifecycleHandlers(admin, { businessId: A }, kit);
  const r = await h.handlers.document_request() as Record<string, unknown>;
  assertEquals([r.email, r.emailId, r.to, r.missing], ["queued", "email-1", "o…@draft.test", ["owner_identity"]]);
  const q = calls.find((c) => c.fn === "zella_queue_platform_email")!.args!;
  assertEquals([q.p_code, q.p_to, q.p_mandatory, String(q.p_dedupe_key).startsWith(`email:S4:${A}:`)], ["S4", "owner@draft.test", true, true]);
  assertEquals(String(q.p_html).includes("Draft Co"), true);
  // the key follows the last request, so two at once (or a retry after the audit failed) queue the email once
  assertEquals(q.p_dedupe_key, `email:S4:${A}:after:first`);
  const old = new Date(Date.now() - 30 * 3_600_000).toISOString();
  const again = tables({ ...base, audit_logs: [{ business_id: A, created_at: old }] }, beforeAtomic(() => ({ data: "email-2", error: null })));
  await lifecycleHandlers(again.admin, { businessId: A }, kit).handlers.document_request();
  const twice = tables({ ...base, audit_logs: [{ business_id: A, created_at: old }] }, beforeAtomic(() => ({ data: "email-2", error: null })));
  await lifecycleHandlers(twice.admin, { businessId: A }, kit).handlers.document_request();
  const keys = [again, twice].map((w) => w.calls.find((c) => c.fn === "zella_queue_platform_email")!.args!.p_dedupe_key);
  assertEquals(keys, [`email:S4:${A}:after:${old}`, `email:S4:${A}:after:${old}`]);
  assertEquals(h.audited.document_request(r), { action: "business.documents_requested", business_id: A, entity_type: "business", entity_id: A, new_data: { missing: r.missing, email: "queued", email_id: "email-1" } });

  const recent = tables({ ...base, audit_logs: [{ business_id: A, created_at: new Date(Date.now() - 3_600_000).toISOString() }] }, beforeAtomic(() => ({ data: null, error: null })));
  const err = await assertRejects(() => lifecycleHandlers(recent.admin, { businessId: A }, kit).handlers.document_request(), InputError);
  assertEquals((err as InputError).status, 429);
  assertEquals(recent.calls.some((c) => c.fn === "zella_queue_platform_email"), false, "nothing queued");

  const complete = tables({ ...base, business_verification_documents: [{ kind: "business_registration", status: "verified" }, { kind: "owner_identity", status: "pending_review" }] });
  assertEquals(((await assertRejects(() => lifecycleHandlers(complete.admin, { businessId: A }, kit).handlers.document_request(), InputError)) as InputError).status, 409);
  const gone = tables({ ...base, businesses: [{ id: A, name: "Gone", cancelled_at: daysAgo(1) }] });
  assertEquals(((await assertRejects(() => lifecycleHandlers(gone.admin, { businessId: A }, kit).handlers.document_request(), InputError)) as InputError).status, 404);
  await assertRejects(() => lifecycleHandlers(admin, { businessId: "nope" }, kit).handlers.document_request(), InputError, "valid business");
});

Deno.test("document_request: S4 carries the legal postal address once set, and an invitation not yet accepted is not called the owner", async () => {
  const base = { businesses: [{ id: A, name: "Draft Co", email: "front@draft.test", cancelled_at: null }], business_verification_documents: [], audit_logs: [],
    business_invitations: [{ email: "Owner@Draft.test", status: "sent" }], platform_settings: [{ key: "legal_postal_address", value: "1 Example Street, Chicago, IL 60606" }] };
  const { admin, calls } = tables(base, beforeAtomic(() => ({ data: "email-1", error: null })));
  await lifecycleHandlers(admin, { businessId: A }, kit).handlers.document_request();
  const text = String(calls.find((c) => c.fn === "zella_queue_platform_email")!.args!.p_text);
  assertEquals(text.includes("Zella\u00A0Voice LLC, 1 Example Street, Chicago, IL 60606."), true, text);
  assertEquals(text.includes("Sent to owner@draft.test, invited to Draft Co."), true, text);
  const accepted = tables({ ...base, business_invitations: [{ email: "Owner@Draft.test", status: "accepted" }], platform_settings: [] }, beforeAtomic(() => ({ data: "email-1", error: null })));
  await lifecycleHandlers(accepted.admin, { businessId: A }, kit).handlers.document_request();
  const t2 = String(accepted.calls.find((c) => c.fn === "zella_queue_platform_email")!.args!.p_text);
  assertEquals([t2.includes("Sent to owner@draft.test, the owner of Draft Co."), /LLC, /.test(t2)], [true, false], t2);
});

Deno.test("document_request without the outbox is still recorded, and says email isn't installed", async () => {
  const { admin } = tables({ businesses: [{ id: A, name: "Draft Co", email: "front@draft.test", cancelled_at: null }], business_verification_documents: [], business_invitations: [], audit_logs: [] },
    () => ({ data: null, error: { code: "PGRST202", message: "Could not find the function" } }));
  const r = await lifecycleHandlers(admin, { businessId: A }, kit).handlers.document_request() as Record<string, unknown>;
  assertEquals([r.email, r.emailId, r.to], ["not_installed", null, "f…@draft.test"]);
  const noAddress = tables({ businesses: [{ id: A, name: "Draft Co", email: null, cancelled_at: null }], business_verification_documents: [], business_invitations: [], audit_logs: [] }, beforeAtomic(() => ({ data: null, error: null })));
  assertEquals(((await lifecycleHandlers(noAddress.admin, { businessId: A }, kit).handlers.document_request()) as Record<string, unknown>).email, "no_address");
});

Deno.test("document_request with sql/zella_document_requests.sql: one database step that audits itself; TOO_SOON in words", async () => {
  const base = { businesses: [{ id: A, name: "Draft Co", email: "front@draft.test", cancelled_at: null }], business_verification_documents: [], business_invitations: [{ email: "Owner@Draft.test" }], audit_logs: [] };
  const { admin, calls } = tables(base, (fn) => fn === "zella_request_documents" ? { data: { email: "queued", email_id: "e9", previous: null }, error: null } : { data: null, error: { message: "not expected" } });
  const h = lifecycleHandlers(admin, { businessId: A }, kit, "admin-1");
  const r = await h.handlers.document_request() as Record<string, unknown>;
  assertEquals([r.email, r.emailId, r.to, r.auditedInDatabase], ["queued", "e9", "o…@draft.test", true]);
  const call = calls.find((c) => c.fn === "zella_request_documents")!.args!;
  assertEquals([call.p_business, call.p_actor, call.p_to, call.p_missing, call.p_cooldown_hours, String(call.p_html).includes("Draft Co")], [A, "admin-1", "owner@draft.test", ["owner_identity"], 24, true]);
  assertEquals(calls.some((c) => c.fn === "zella_queue_platform_email"), false, "queued by the database step itself");
  assertEquals(h.audited.document_request(r), null, "audited in the same transaction, never twice");
  const soon = tables(base, () => ({ data: null, error: { code: "P0001", message: "TOO_SOON", details: "2026-11-19 00:10" } }));
  const err = await assertRejects(() => lifecycleHandlers(soon.admin, { businessId: A }, kit, "admin-1").handlers.document_request(), InputError, "Documents were already requested Nov 19, 2026 at 12:10 AM UTC. Ask again after 24 hours.");
  assertEquals((err as InputError).status, 429);
});

// SET-ONB-RETRY part 1: what trackSetup records
// The step rows as the database has them, one per step. Without opts.db the attempt functions aren't installed
// (PGRST202: the earlier way, with a pending mark's own updated_at); with it they are, and the stand in answers as
// zella_provisioning_begin and _end do (an end applies only to the attempt's own pending mark).
function trackAdmin(prior: { status: string; error: string | null } | null = null, opts: { db?: boolean } = {}) {
  const log: string[] = [];
  const state: { rows: Record<string, Record<string, unknown> | null>; marks: number; ends: Record<string, unknown>[] } = { rows: { modules: prior, integrations: prior, finish: prior }, marks: 0, ends: [] };
  const admin = {
    rpc: async (fn: string, a: Record<string, unknown>) => {
      const step = String(a.p_step);
      if (fn === "zella_provisioning_begin") {
        if (!opts.db) return { data: null, error: { code: "PGRST202", message: "missing" } };
        const before = state.rows[step];
        const attempt = `att${++state.marks}`;
        state.rows[step] = { status: "pending", error: null, updated_at: `t${state.marks}`, attempt_id: attempt };
        log.push(`begin:${step}`);
        return { data: { attempt, before_status: before?.status ?? null, before_error: before?.error ?? null }, error: null };
      }
      if (fn === "zella_provisioning_end") {
        state.ends.push(a);
        const row = state.rows[step];
        if (!row || row.attempt_id !== a.p_attempt || row.status !== "pending") { log.push(`end ignored:${step}:${a.p_outcome}`); return { data: false, error: null }; }
        state.rows[step] = a.p_outcome === "restore" ? (a.p_before_status ? { status: a.p_before_status, error: a.p_before_error } : null) : { status: a.p_outcome, error: a.p_error ?? null };
        log.push(`end:${step}:${a.p_outcome}`);
        return { data: true, error: null };
      }
      log.push(`${fn}:${a.p_step}:${a.p_status}${a.p_error ? `:${a.p_error}` : ""}`);
      state.rows[step] = { status: a.p_status, error: a.p_error ?? null, updated_at: `t${++state.marks}` };
      return { data: null, error: null };
    },
    from: () => {
      const chain: Record<string, unknown> = {};
      // a write applies (and is logged) only if the row matches its status and updated_at filters, as in the database
      const where: Record<string, unknown> = {}; let write: (() => void) | null = null;
      const row = () => state.rows[String(where.step)] ?? null;
      chain.select = () => chain;
      chain.eq = (k: string, v: unknown) => { where[k] = v; return chain; };
      const matches = () => ["status", "updated_at"].every((k) => !(k in where) || row()?.[k] === where[k]);
      chain.maybeSingle = async () => ({ data: row(), error: null });
      chain.update = (v: Record<string, unknown>) => { write = () => { log.push(`restore:${v.status}`); state.rows[String(where.step)] = { ...row(), ...v }; }; return chain; };
      chain.delete = () => { write = () => { log.push("delete pending"); state.rows[String(where.step)] = null; }; return chain; };
      chain.then = (resolve: (v: unknown) => void) => { if (write && matches()) write(); resolve({ data: null, error: null }); };
      return chain;
    },
  } as unknown as SupabaseClient;
  return { admin, log, state };
}

Deno.test("trackSetup with the attempt functions: the outcome goes to the attempt's own mark, a stale one is ignored", async () => {
  const ok = trackAdmin({ status: "failed", error: "old" }, { db: true });
  await trackSetup(ok.admin, "setup_save_modules", { businessId: A }, async () => ({ businessId: A }));
  assertEquals(ok.log, ["begin:modules", "end:modules:done"]);
  const refused = trackAdmin({ status: "failed", error: "old" }, { db: true });
  await assertRejects(() => trackSetup(refused.admin, "setup_save_modules", { businessId: A }, async () => { throw new InputError("Pick a module", 400); }), InputError);
  assertEquals([refused.log, refused.state.rows.modules], [["begin:modules", "end:modules:restore"], { status: "failed", error: "old" }]);
  assertEquals([refused.state.ends[0].p_before_status, refused.state.ends[0].p_before_error], ["failed", "old"]);
  // a newer attempt begins while this one runs: this one's late failure, refusal and success are all ignored
  for (const outcome of ["failed", "restore", "done"] as const) {
    const w = trackAdmin(null, { db: true });
    const p = trackSetup(w.admin, "setup_save_modules", { businessId: A }, async () => {
      w.state.rows.modules = { status: "pending", attempt_id: "newer" };
      if (outcome === "failed") throw new Error("database down");
      if (outcome === "restore") throw new InputError("Pick a module", 400);
      return { businessId: A };
    });
    if (outcome === "done") await p; else await assertRejects(() => p);
    assertEquals(w.log, ["begin:modules", `end ignored:modules:${outcome === "done" ? "done" : outcome}`]);
    assertEquals(w.state.rows.modules, { status: "pending", attempt_id: "newer" });
  }
});

Deno.test("trackSetup: an older attempt that ends late never overwrites what a newer attempt recorded", async () => {
  const refused = trackAdmin({ status: "failed", error: "old" });
  await assertRejects(() => trackSetup(refused.admin, "setup_save_modules", { businessId: A }, async () => {
    refused.state.rows.modules = { status: "done", error: null, updated_at: "newer" };   // another attempt finished meanwhile
    throw new InputError("Pick a module", 400);
  }), InputError);
  assertEquals(refused.log.includes("restore:failed"), false);
  const failed = trackAdmin();
  await assertRejects(() => trackSetup(failed.admin, "setup_save_modules", { businessId: A }, async () => {
    failed.state.rows.modules = { status: "done", error: null, updated_at: "newer" };
    throw new Error("database down");
  }), Error, "database down");
  assertEquals(failed.log, ["zella_track_provisioning:modules:pending"]);
});

Deno.test("trackSetup: each setup save is recorded pending, then done", async () => {
  for (const [action, step] of [["setup_save_modules", "modules"], ["setup_save_receptionist", "receptionist"], ["setup_save_operations", "operations"], ["setup_save_automations", "automations"]]) {
    const { admin, log } = trackAdmin();
    assertEquals(await trackSetup(admin, action, { businessId: A }, async () => ({ businessId: A, ok: 1 })), { businessId: A, ok: 1 });
    assertEquals(log, [`zella_track_provisioning:${step}:pending`, `zella_track_provisioning:${step}:done`]);
  }
});

Deno.test("trackSetup: an unexpected error is a failed step; a refused input puts the step back", async () => {
  const failing = trackAdmin();
  await assertRejects(() => trackSetup(failing.admin, "setup_save_integrations", { businessId: A }, async () => { throw new Error("database down"); }), Error, "database down");
  assertEquals(failing.log, ["zella_track_provisioning:integrations:pending", "zella_track_provisioning:integrations:failed:database down"]);
  const refusedNew = trackAdmin();
  await assertRejects(() => trackSetup(refusedNew.admin, "setup_save_modules", { businessId: A }, async () => { throw new InputError("Pick a module", 400); }), InputError);
  assertEquals(refusedNew.log, ["zella_track_provisioning:modules:pending", "delete pending"]);
  const refusedOld = trackAdmin({ status: "failed", error: "earlier" });
  await assertRejects(() => trackSetup(refusedOld.admin, "setup_save_modules", { businessId: A }, async () => { throw new InputError("Pick a module", 400); }), InputError);
  assertEquals(refusedOld.log, ["zella_track_provisioning:modules:pending", "restore:failed"]);
});

Deno.test("trackSetup: a new draft is recorded once it exists; other actions are not tracked", async () => {
  const created = trackAdmin();
  await trackSetup(created.admin, "setup_save_business", {}, async () => ({ businessId: B, created: true }));
  assertEquals(created.log, ["zella_track_provisioning:business:done"]);
  const other = trackAdmin();
  await trackSetup(other.admin, "business_detail", { businessId: A }, async () => ({}));
  assertEquals(other.log, []);
});

// CodeAnt on #704 (index.ts setup_finish): with invitation emails off the invitation is saved, not emailed (D-145), so
// the owner invitation step is never recorded as done; the finish itself is done (the workspace is active)
Deno.test("trackSetup: finishing with invitation emails off never marks the owner invitation step done", async () => {
  const held = trackAdmin();
  await trackSetup(held.admin, "setup_finish", { businessId: A }, async () => ({ businessId: A, completed: true, invitationStatus: "pending", emailsOff: true }));
  assertEquals(held.log, ["zella_track_provisioning:finish:pending", "zella_track_provisioning:finish:done"]);
});

// CodeAnt on #704 (P2): an invitation that had failed earlier keeps status "failed" while emails are off; this finish
// sent nothing and failed nothing, so the finish is done and the invitation step is left as it was
Deno.test("trackSetup: emails off with an invitation that failed earlier records the finish done, not failed", async () => {
  const held = trackAdmin();
  await trackSetup(held.admin, "setup_finish", { businessId: A }, async () => ({ businessId: A, completed: true, invitationStatus: "failed", emailsOff: true }));
  assertEquals(held.log, ["zella_track_provisioning:finish:pending", "zella_track_provisioning:finish:done"]);
});

Deno.test("trackSetup: finishing records the owner invitation email as its own step", async () => {
  const ok = trackAdmin();
  await trackSetup(ok.admin, "setup_finish", { businessId: A }, async () => ({ businessId: A, completed: true, invitationStatus: "sent" }));
  assertEquals(ok.log, ["zella_track_provisioning:finish:pending", "zella_track_provisioning:owner_invitation:done", "zella_track_provisioning:finish:done"]);
  const bad = trackAdmin();
  await trackSetup(bad.admin, "setup_finish", { businessId: A }, async () => ({ businessId: A, completed: false, invitationStatus: "failed", invitationError: "mail provider refused" }));
  assertEquals(bad.log, ["zella_track_provisioning:finish:pending", "zella_track_provisioning:owner_invitation:failed:mail provider refused", "zella_track_provisioning:finish:failed:The owner invitation email failed"]);
  const closed = trackAdmin();
  await trackSetup(closed.admin, "setup_finish", { businessId: A }, async () => ({ businessId: A, completed: false, invitationStatus: "closed" }));
  assertEquals(closed.log, ["zella_track_provisioning:finish:pending", "delete pending"]);
});

Deno.test("trackSetup: a recording failure never changes the save's answer", async () => {
  const admin = { rpc: async () => { throw new Error("rpc down"); }, from: () => { throw new Error("table down"); } } as unknown as SupabaseClient;
  assertEquals(await trackSetup(admin, "setup_save_modules", { businessId: A }, async () => ({ businessId: A })), { businessId: A });
});

Deno.test("trackSetup: a refusal answered with 503 (setup can't finish yet) is not a failed step either", async () => {
  const { admin, log } = trackAdmin();
  await assertRejects(() => trackSetup(admin, "setup_finish", { businessId: A }, async () => { throw new InputError("The plan could not be checked", 503); }), InputError);
  assertEquals(log, ["zella_track_provisioning:finish:pending", "delete pending"]);
});

Deno.test("retry_step: only internal steps, with the admin as actor; database answers in words", async () => {
  const calls: Call[] = [];
  const ok = rpcAdmin(() => ({ data: { status: "done", added: 2, note: null }, error: null }), calls);
  assertEquals(await lifecycleHandlers(ok, { businessId: A, step: "modules" }, kit, "actor", "support_admin").handlers.retry_step(),
    { businessId: A, step: "modules", status: "done", added: 2, note: null });
  assertEquals(calls[0], { fn: "zella_retry_provisioning", args: { p_business: A, p_step: "modules", p_actor: "actor" } });
  for (const [step, words] of [["owner_invitation", "Send owner invite"], ["finish", "Continue setup"], ["integrations", "Continue setup"]]) {
    const c: Call[] = [];
    await assertRejects(() => lifecycleHandlers(rpcAdmin(() => ({ data: null, error: null }), c), { businessId: A, step }, kit, "actor").handlers.retry_step(), InputError, words);
    assertEquals(c.length, 0);
  }
  for (const [message, code, status] of [["NOT_FOUND", "P0001", 404], ["CANCELLED", "P0001", 409], ["missing", "PGRST202", 503]] as const) {
    const err = await assertRejects(() => lifecycleHandlers(rpcAdmin(() => ({ data: null, error: { message, code } }), []), { businessId: A, step: "receptionist" }, kit, "actor").handlers.retry_step(), InputError);
    assertEquals((err as InputError).status, status);
  }
  await assertRejects(() => lifecycleHandlers(ok, { businessId: "x", step: "modules" }, kit).handlers.retry_step(), InputError, "valid business");
});

// D-88, D-175: only the business's owner asks for an export, in the business app, and nobody here approves it
Deno.test("exports: no Zella Voice admin can ask for one or decide on one", () => {
  for (const name of ["export_request", "export_decide"]) {
    assertEquals(name in LIFECYCLE_PERMISSIONS, false, `${name} must not be an admin action`);
    for (const role of ["zella_owner", "super_admin", "support_admin", null]) {
      assertEquals(name in lifecycleHandlers(rpcAdmin(() => ({ data: null, error: null }), []), {}, kit, "u", role).handlers, false, `${name} ${role}`);
    }
  }
});

Deno.test("export_status: who asked and when, never the reason, the contents or where the files are (D-88)", async () => {
  const job = { id: A, business_id: B, business_name: "Glow Dental", status: "requested", requested_by: "owner-of-b", request_reason: "Asked by the business owner",
    progress: { parts: [`${A}/tables/calls/0001.json`] }, manifest_path: `${A}/manifest.json`, created_at: "2026-12-04T10:00:00Z" };
  const admin = { from: () => { const c: Record<string, unknown> = {}; for (const m of ["select", "order", "limit"]) c[m] = () => c;
    c.then = (r: (v: unknown) => unknown) => r({ data: [job], error: null }); return c; } } as unknown as SupabaseClient;
  const out = await lifecycleHandlers(admin, {}, kit, "zv-owner", "zella_owner").handlers.export_status() as { jobs: Record<string, unknown>[] };
  const text = JSON.stringify(out);
  assertEquals(["request_reason", "manifest", "tables/calls"].some((x) => text.includes(x)), false, text);
  assertEquals([out.jobs[0].business_name, out.jobs[0].created_at, out.jobs[0].asked_by], ["Glow Dental", "2026-12-04T10:00:00Z", "The business's owner"]);
});

// Review of 25 Dec 2026 (#269): the reason typed when an export was rejected is free text from before owners asked for
// their own exports, so it can name a person or a stored file. The list never returns it, as it never returns the
// reason for asking; who decided and when stay (D-88, PRV-7).
Deno.test("export_status: the reason typed with a decision is never returned", async () => {
  const job = { id: A, business_id: B, business_name: "Glow Dental", status: "rejected", requested_by: "admin-1", request_reason: "Support ticket 12",
    decided_by: "zv-owner", decided_at: "2026-12-04T11:00:00Z", decision_reason: "Rejected: it holds 9f/customers/ana-lopez-passport.jpg", created_at: "2026-12-04T10:00:00Z" };
  const admin = { from: () => { const c: Record<string, unknown> = {}; for (const m of ["select", "order", "limit"]) c[m] = () => c;
    c.then = (r: (v: unknown) => unknown) => r({ data: [job], error: null }); return c; } } as unknown as SupabaseClient;
  const out = await lifecycleHandlers(admin, {}, kit, "someone-else", "read_only_admin").handlers.export_status() as { jobs: Record<string, unknown>[] };
  const text = JSON.stringify(out);
  assertEquals(["decision_reason", "passport", "Rejected:"].some((x) => text.includes(x)), false, text);
  assertEquals([out.jobs[0].status, out.jobs[0].decided_by, out.jobs[0].decided_at], ["rejected", "zv-owner", "2026-12-04T11:00:00Z"]);
});

// Owner decision, 4 Dec 2026: a business's export is its own; Zella Voice staff never open or download it, whatever
// their role, and whoever asked for it. No admin action reads or signs the export bucket.
Deno.test("exports: no Zella Voice admin can download an export or sign a link to its files", async () => {
  const future = new Date(Date.now() + 3 * 86_400_000).toISOString();
  const job = { id: A, business_id: B, status: "ready", requested_by: "admin-1", progress: { parts: [`${A}/tables/calls.json`] }, manifest_path: `${A}/manifest.json`, expires_at: future };
  const signed: unknown[] = [];
  const mk = () => ({
    from: () => { const c: Record<string, unknown> = {}; for (const m of ["select", "eq", "order", "limit"]) c[m] = () => c; c.maybeSingle = async () => ({ data: job, error: null }); c.then = (r: (v: unknown) => unknown) => r({ data: [job], error: null }); return c; },
    rpc: async () => ({ data: "ok", error: null }),
    storage: { from: (bucket: string) => ({ createSignedUrls: async (...a: unknown[]) => { signed.push([bucket, ...a]); return { data: [], error: null }; },
      createSignedUrl: async (...a: unknown[]) => { signed.push([bucket, ...a]); return { data: null, error: null }; },
      download: async (...a: unknown[]) => { signed.push([bucket, ...a]); return { data: null, error: null }; } }) },
  }) as unknown as SupabaseClient;
  assertEquals("export_download" in LIFECYCLE_PERMISSIONS, false, "export_download must not be an admin action");
  for (const [user, role] of [["admin-1", "support_admin"], ["owner-9", "zella_owner"], ["admin-1", "zella_owner"], ["x", "super_admin"], ["x", "billing_admin"], ["x", "read_only_admin"]]) {
    const h = lifecycleHandlers(mk(), { id: A }, kit, user, role);
    assertEquals("export_download" in h.handlers, false, `${role} has a download action`);
    for (const name of Object.keys(h.handlers).filter((n) => n.startsWith("export_"))) {
      await h.handlers[name]().catch(() => null);   // every remaining export action, as every role
    }
  }
  assertEquals(signed.filter((x) => (x as unknown[])[0] === "business-exports"), [], "an admin action touched the export bucket");
  // the status list says how far an export got and until when, never where its files are
  const status = await lifecycleHandlers(mk(), {}, kit, "owner-9", "zella_owner").handlers.export_status() as { jobs: Record<string, unknown>[] };
  assertEquals(JSON.stringify(status).includes("tables/calls.json") || JSON.stringify(status).includes("manifest"), false, JSON.stringify(status));
});

// The worker's failure text can name a stored file ("file read failed (500): <path>"); the status list keeps what went
// wrong and leaves the file's path out (CodeAnt, PR #258; PRV-7, BE-5).
Deno.test("export_status: a failure that names a stored file is shown without the file's path", async () => {
  const rows = [
    { id: A, business_id: B, status: "approved", last_error: "file read failed (500): 9f/customers/ana-lopez-passport.jpg" },
    { id: B, business_id: B, status: "failed", last_error: "file upload failed: 9f/customers/ana-lopez-passport.jpg" },
    { id: C, business_id: B, status: "failed", last_error: "file read failed: 9f/customers/ana-lopez-passport.jpg" },
    { id: "d", business_id: B, status: "approved", last_error: "calls: upload failed" },
  ];
  const admin = { from: () => { const c: Record<string, unknown> = {}; for (const m of ["select", "eq", "order", "limit"]) c[m] = () => c; c.then = (r: (v: unknown) => unknown) => r({ data: rows, error: null }); return c; } } as unknown as SupabaseClient;
  const status = await lifecycleHandlers(admin, {}, kit, "owner-9", "zella_owner").handlers.export_status() as { jobs: Record<string, unknown>[] };
  assertEquals(JSON.stringify(status).includes("passport"), false, JSON.stringify(status));
  assertEquals(status.jobs.map((j) => j.last_error), ["A stored file couldn't be read (500).", "A stored file couldn't be copied.", "A stored file couldn't be read.", "calls: upload failed"]);
});

Deno.test("draftAges with everyDraft also checks drafts the page doesn't show, and alerts an old abandoned one", async () => {
  const shown = [{ id: B, name: "New Draft", created_at: daysAgo(2), updated_at: daysAgo(1) }];
  const { admin, alerts } = agesAdmin({ drafts: [shown[0], { id: C, name: "Old Hidden Draft", created_at: daysAgo(90), updated_at: daysAgo(80) }] });
  const { ages } = await draftAges(admin, shown, NOW, { everyDraft: true });
  assertEquals([ages.get(B)?.abandoned, ages.get(C)?.abandoned], [false, true]);
  assertEquals(alerts.map((a) => a.p_business_id), [C]);
  const plain = agesAdmin({ drafts: [{ id: C, name: "Old Hidden Draft", created_at: daysAgo(90), updated_at: daysAgo(80) }] });
  assertEquals((await draftAges(plain.admin, shown, NOW)).ages.has(C), false, "without everyDraft only the rows given");
});

Deno.test("documents_missing reads every business, 1000 at a time, so the oldest is never left out", async () => {
  const many = Array.from({ length: 1001 }, (_, i) => ({ id: `b${String(i).padStart(5, "0")}`, name: `Business ${i}`, onboarding_status: "owner_setup", is_active: false, created_at: daysAgo(i) }));
  const pages: number[] = [];
  const admin = {
    from: (table: string) => {
      const chain: Record<string, unknown> = {};
      for (const m of ["select", "eq", "neq", "in", "is", "order", "limit", "not"]) chain[m] = () => chain;
      chain.range = async (from: number, to: number) => {
        if (table === "businesses") pages.push(from);
        return { data: table === "businesses" ? many.slice(from, to + 1) : [], error: null };
      };
      chain.then = (resolve: (v: unknown) => void) => resolve({ data: [], error: null });
      return chain;
    },
    rpc: async () => ({ data: null, error: null }),
  } as unknown as SupabaseClient;
  const r = await lifecycleHandlers(admin, {}, kit).handlers.documents_missing() as { rows: { id: string }[] };
  assertEquals(pages, [0, 1000]);
  assertEquals(r.rows.length, 1001);
  assertEquals(r.rows.at(-1)!.id, "b01000");
});

Deno.test("latestAuditAt: one batched read per 500 businesses, the newest per business, and one by one before the migration", async () => {
  const ids = Array.from({ length: 501 }, (_, i) => `b${i}`);
  const calls: number[] = [];
  const admin = { rpc: async (_fn: string, a: Record<string, unknown>) => { const part = a.p_business_ids as string[]; calls.push(part.length);
    return { data: part.map((id) => ({ business_id: id, latest: id === "b500" ? "2026-11-18T00:00:00Z" : null })), error: null }; } } as unknown as SupabaseClient;
  const got = await latestAuditAt(admin, ids, "business.documents_requested");
  assertEquals([calls, [...got.entries()]], [[500, 1], [["b500", "2026-11-18T00:00:00Z"]]]);
  const old = tables({ audit_logs: [{ business_id: A, created_at: "2026-11-17T00:00:00Z" }] }, () => ({ data: null, error: null }));
  const legacy = { ...old.admin, rpc: async () => ({ data: null, error: { code: "PGRST202", message: "missing" } }) } as unknown as SupabaseClient;
  assertEquals([...(await latestAuditAt(legacy, [A])).entries()], [[A, "2026-11-17T00:00:00Z"]]);
  const down = { rpc: async () => ({ data: null, error: { code: "57014", message: "timeout" } }) } as unknown as SupabaseClient;
  await assertRejects(() => latestAuditAt(down, [A]));
});

Deno.test("the industry launch gate's refusals become words; other errors are left alone", async () => {
  const { INDUSTRY_GATE_WORDS, industryGateWords } = await import("./lifecycle.ts");
  assertEquals(industryGateWords({ message: "INDUSTRY_NOT_LAUNCHED" }), INDUSTRY_GATE_WORDS.INDUSTRY_NOT_LAUNCHED);
  assertEquals(industryGateWords({ message: "PILOT_REASON_REQUIRED" }), INDUSTRY_GATE_WORDS.PILOT_REASON_REQUIRED);
  assertEquals(industryGateWords({ message: "INDUSTRY_NOT_FOUND" }), null);
  assertEquals(industryGateWords(null), null);
  for (const words of Object.values(INDUSTRY_GATE_WORDS)) assertEquals(/Nothing was saved\.$/.test(words), true);
});

// #182 4794949660: the early on/off automations save (early: true) doesn't move setup progress, so it records no step
// either: Automations is never marked done before its own save
Deno.test("trackSetup records nothing for the early automations save; the step's own save is recorded", async () => {
  const early = trackAdmin(null, { db: true });
  await trackSetup(early.admin, "setup_save_automations", { businessId: A, early: true }, async () => ({ businessId: A }));
  assertEquals(early.state.marks, 0);
  assertEquals(early.state.ends, []);
  const real = trackAdmin(null, { db: true });
  await trackSetup(real.admin, "setup_save_automations", { businessId: A, early: false }, async () => ({ businessId: A }));
  assertEquals(real.state.marks, 1);
});

// CodeAnt P2 (#258): the worker now sends file errors without the path; the status words are the same
Deno.test("exportFailureText reads file errors with or without a path", async () => {
  const { exportFailureText } = await import("./lifecycle.ts");
  assertEquals(exportFailureText("file read failed (500)"), "A stored file couldn't be read (500).");
  assertEquals(exportFailureText("file read failed"), "A stored file couldn't be read.");
  assertEquals(exportFailureText("file upload failed"), "A stored file couldn't be copied.");
  assertEquals(exportFailureText("file read failed (404): b1/x.jpg"), "A stored file couldn't be read (404).");
  assertEquals(exportFailureText("Error: file read failed (404): b1/ana lopez.jpg"), "A stored file couldn't be read (404).");
});

// CodeAnt, critical (#258): a job that failed before the worker removed addresses still has one in last_error, so the
// status list removes it too (_shared/path_free_error.ts, the worker's own rule)
Deno.test("export_status: any other failure is shown without a stored file's address", async () => {
  const rows = [
    { id: A, business_id: B, status: "failed", last_error: "error sending request for url (https://ref.supabase.co/storage/v1/object/business-documents/9f/scan(1)passport.jpg): connection reset" },
    { id: B, business_id: B, status: "failed", last_error: "object 9f/customers/maria ana lopez passport.jpg is locked" },
    { id: C, business_id: B, status: "failed", last_error: null },
  ];
  const admin = { from: () => { const c: Record<string, unknown> = {}; for (const m of ["select", "eq", "order", "limit"]) c[m] = () => c; c.then = (r: (v: unknown) => unknown) => r({ data: rows, error: null }); return c; } } as unknown as SupabaseClient;
  const status = await lifecycleHandlers(admin, {}, kit, "owner-9", "zella_owner").handlers.export_status() as { jobs: Record<string, unknown>[] };
  assertEquals(status.jobs.map((j) => j.last_error), ["error sending request for url ([address removed]): connection reset", "object [address removed]", null]);
});

// CodeAnt nitpick on #837: the texting registration save is a setup step too, so a failed save shows in provisioning
// failure tracking like the others
Deno.test("trackSetup records the texting registration save as its own step", async () => {
  const ok = trackAdmin(null, { db: true });
  await trackSetup(ok.admin, "setup_save_texting", { businessId: A }, async () => ({ businessId: A, requestStatus: "draft" }));
  assertEquals(ok.log, ["begin:texting", "end:texting:done"]);
  const bad = trackAdmin(null, { db: true });
  await assertRejects(() => trackSetup(bad.admin, "setup_save_texting", { businessId: A }, async () => { throw new Error("database down"); }));
  assertEquals(bad.log, ["begin:texting", "end:texting:failed"]);
});
