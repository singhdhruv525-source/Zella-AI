// retention.ts with a stand in for the database: every guard refuses before the database is asked, and the
// database's own refusals keep their meaning and status. The SQL rules themselves are tested on the isolated
// database (tests/recording_policy, tests/data_retention, tests/business_purge).
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";
import { LEGAL_APPROVED_WORD, PURGE_SWITCH_WORD, RECORDING_ON_WORD, RETENTION_PERMISSIONS, retentionHandlers } from "./retention.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
export const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v) => { if (typeof v !== "string" || !/^[0-9a-f-]{36}$/.test(v)) throw new InputError("Missing id"); return v; }, InputError,
};
type Json = Record<string, unknown>;
export const BIZ = "b3000000-0000-0000-0000-000000000001";

// The database: records each call, answers with `answer` or refuses with an error message.
export function db(answer: (fn: string, args: Json) => { data?: unknown; error?: string } = () => ({ data: { ok: true } }),
  storage: (bucket: string, paths: string[]) => { data: { name: string }[] | null; error: { message: string } | null } = (_b, paths) => ({ data: paths.map((name) => ({ name })), error: null })) {
  const calls: [string, Json][] = [];
  const removed: [string, string[]][] = [];
  const admin = {
    storage: { from: (bucket: string) => ({ remove: (paths: string[]) => { removed.push([bucket, paths]); return Promise.resolve(storage(bucket, paths)); } }) },
    rpc: (fn: string, args: Json) => { calls.push([fn, args]); const a = answer(fn, args); return Promise.resolve({ data: a.data ?? null, error: a.error ? { message: a.error } : null }); },
    from: () => { throw new Error("retention.ts must not read tables directly"); },
  } as unknown as SupabaseClient;
  return { admin, calls, removed };
}
export const run = (d: ReturnType<typeof db>, action: string, fields: Json, role = "zella_owner") =>
  retentionHandlers(d.admin, fields, kit, "admin-user", role).handlers[action]();

Deno.test("recording actions each need the permission index.ts checks", () => {
  assertEquals([RETENTION_PERMISSIONS.recording_policy_get, RETENTION_PERMISSIONS.recording_policy_set, RETENTION_PERMISSIONS.recording_legal_set],
    ["businesses.view", "businesses.manage", "platform.configure"]);
});

Deno.test("switching a business's recording on needs the typed word; off doesn't", async () => {
  const d = db();
  await assertRejects(() => run(d, "recording_policy_set", { businessId: BIZ, on: true, reason: "Asked by owner" }), InputError, `Type ${RECORDING_ON_WORD}`);
  await assertRejects(() => run(d, "recording_policy_set", { businessId: BIZ, on: "true", reason: "Asked by owner", confirm: RECORDING_ON_WORD }), InputError);
  await assertRejects(() => run(d, "recording_policy_set", { businessId: "not-an-id", on: false, reason: "x" }), InputError);
  assertEquals(d.calls, []);
  await run(d, "recording_policy_set", { businessId: BIZ, on: false, reason: "Confirm off" });
  assertEquals(d.calls, [["zella_recording_policy_set", { p_actor: "admin-user", p_business: BIZ, p_on: false, p_reason: "Confirm off" }]]);
});

Deno.test("before legal review the database refuses recording on, and the refusal reaches the admin as 409", async () => {
  const d = db(() => ({ error: "RECORDING_NOT_APPROVED: recording stays off" }));
  const err = await assertRejects(() => run(d, "recording_policy_set", { businessId: BIZ, on: true, reason: "Asked by owner", confirm: RECORDING_ON_WORD }), InputError);
  assertEquals((err as InputError).status, 409);
});

Deno.test("only a Zella Voice owner records legal approval, with the typed word, before the database is asked", async () => {
  for (const role of ["super_admin", "platform_operations", "security_admin", "read_only_admin", ""]) {
    const d = db();
    const err = await assertRejects(() => run(d, "recording_legal_set", { approved: true, disclosure: "This call may be recorded.", reason: "Counsel", confirm: LEGAL_APPROVED_WORD }, role), InputError);
    assertEquals((err as InputError).status, 403); assertEquals(d.calls, []);
  }
  const d = db();
  await assertRejects(() => run(d, "recording_legal_set", { approved: true, disclosure: "This call may be recorded.", reason: "Counsel" }), InputError, `Type ${LEGAL_APPROVED_WORD}`);
  await assertRejects(() => run(d, "recording_legal_set", { approved: "yes", reason: "Counsel" }), InputError);
  assertEquals(d.calls, []);
  await run(d, "recording_legal_set", { approved: false, reason: "Withdrawn" });
  assertEquals(d.calls[0], ["zella_recording_legal_set", { p_actor: "admin-user", p_approved: false, p_disclosure: "", p_reason: "Withdrawn" }]);
});

Deno.test("the Spanish wording counsel approved goes beside the English one, with the same limit; left out, it stays as saved", async () => {
  // owner, 14 Dec 2026 ("Yes spanish as well"): sql/zella_recording_per_plan.sql, the five argument zella_recording_legal_set
  const d = db();
  await run(d, "recording_legal_set", { approved: true, disclosure: " This call may be recorded. ", disclosureEs: " Esta llamada puede ser grabada. ", reason: "Counsel", confirm: LEGAL_APPROVED_WORD });
  assertEquals(d.calls[0], ["zella_recording_legal_set", { p_actor: "admin-user", p_approved: true, p_disclosure: "This call may be recorded.",
    p_disclosure_es: "Esta llamada puede ser grabada.", p_reason: "Counsel" }]);
  await run(d, "recording_legal_set", { approved: true, disclosure: "x".repeat(600), disclosureEs: "y".repeat(600), reason: "Counsel", confirm: LEGAL_APPROVED_WORD });
  assertEquals([(d.calls[1][1].p_disclosure as string).length, (d.calls[1][1].p_disclosure_es as string).length], [500, 500]);
  await run(d, "recording_legal_set", { approved: true, disclosure: "Recorded.", disclosureEs: "", reason: "Counsel", confirm: LEGAL_APPROVED_WORD });
  assertEquals(d.calls[2][1].p_disclosure_es, "");
  // a caller that doesn't send it (an older screen) uses the four argument call, which leaves the Spanish wording alone
  await run(d, "recording_legal_set", { approved: true, disclosure: "Recorded.", reason: "Counsel", confirm: LEGAL_APPROVED_WORD });
  assertEquals("p_disclosure_es" in d.calls[3][1], false);
  // the same owner check and typed word as the English wording
  const r = db();
  await assertRejects(() => run(r, "recording_legal_set", { approved: true, disclosure: "Recorded.", disclosureEs: "Grabada.", reason: "Counsel" }), InputError, `Type ${LEGAL_APPROVED_WORD}`);
  const err = await assertRejects(() => run(r, "recording_legal_set", { approved: true, disclosure: "Recorded.", disclosureEs: "Grabada.", reason: "Counsel", confirm: LEGAL_APPROVED_WORD }, "super_admin"), InputError);
  assertEquals((err as InputError).status, 403); assertEquals(r.calls, []);
});

Deno.test("database refusals keep their status; anything unknown stays a server error", async () => {
  for (const [code, status] of [["NOT_ALLOWED", 403], ["OWNER_REQUIRED", 403], ["BUSINESS_NOT_FOUND", 404], ["DISCLOSURE_REQUIRED", 400], ["REASON_REQUIRED", 400]] as const) {
    const err = await assertRejects(() => run(db(() => ({ error: code })), "recording_policy_set", { businessId: BIZ, on: false, reason: "x" }), InputError);
    assertEquals((err as InputError).status, status);
  }
  const err = await assertRejects(() => run(db(() => ({ error: "connection reset" })), "recording_policy_get", {}));
  assertEquals(err instanceof InputError, false);
});

Deno.test("retention: the dry run and overview only read; an unknown kind of data is refused before the database", async () => {
  const d = db();
  await assertRejects(() => run(d, "retention_preview", { dataClass: "everything" }), InputError);
  assertEquals(d.calls, []);
  await run(d, "retention_preview", { dataClass: "call_recordings" }, "read_only_admin");
  await run(d, "retention_overview", {}, "read_only_admin");
  assertEquals(d.calls.map(([f]) => f), ["zella_retention_preview", "zella_retention_overview"]);
  assertEquals(d.calls[0][1], { p_actor: "admin-user", p_class: "call_recordings", p_limit: 25 });
});

Deno.test("retention: only a Zella Voice owner changes a period, the purge switch or releases a hold, before the database is asked", async () => {
  for (const role of ["super_admin", "security_admin", "platform_operations", "read_only_admin", ""]) {
    const d = db();
    for (const [action, fields] of [["retention_policy_set", { dataClass: "audit_logs", days: 2555, legalStatus: "pending_legal_review", reason: "x" }],
      ["retention_switch_set", { on: true, reason: "Ready", confirm: PURGE_SWITCH_WORD }], ["legal_hold_release", { id: BIZ, reason: "Done" }]] as [string, Json][]) {
      const err = await assertRejects(() => run(d, action, fields, role), InputError);
      assertEquals((err as InputError).status, 403);
    }
    assertEquals(d.calls, []);
  }
});

Deno.test("retention: approving a period or switching purges on needs the typed words; bad days are refused", async () => {
  const d = db();
  await assertRejects(() => run(d, "retention_policy_set", { dataClass: "audit_logs", days: 2555, legalStatus: "approved", reason: "Counsel" }), InputError, `Type ${LEGAL_APPROVED_WORD}`);
  await assertRejects(() => run(d, "retention_policy_set", { dataClass: "audit_logs", days: 0, legalStatus: "pending_legal_review", reason: "x" }), InputError);
  await assertRejects(() => run(d, "retention_policy_set", { dataClass: "audit_logs", days: 1.5, legalStatus: "pending_legal_review", reason: "x" }), InputError);
  await assertRejects(() => run(d, "retention_switch_set", { on: true, reason: "Ready" }), InputError, `Type ${PURGE_SWITCH_WORD}`);
  await assertRejects(() => run(d, "retention_switch_set", { on: "yes", reason: "Ready" }), InputError);
  assertEquals(d.calls, []);
  await run(d, "retention_switch_set", { on: false, reason: "Off again" });
  await run(d, "legal_hold_place", { businessId: BIZ, reason: "Counsel asked" }, "security_admin");
  assertEquals(d.calls.map(([f]) => f), ["zella_retention_switch_set", "zella_legal_hold_place"]);
});

Deno.test("retention: the switch guard and hold refusals keep their status", async () => {
  for (const [code, status] of [["RETENTION_SWITCH_OWNER_ONLY", 403], ["ALREADY_ON_HOLD", 409], ["UNKNOWN_CLASS", 400], ["NOT_FOUND", 404]] as const) {
    const err = await assertRejects(() => run(db(() => ({ error: code })), "legal_hold_place", { businessId: BIZ, reason: "Counsel" }, "security_admin"), InputError);
    assertEquals((err as InputError).status, status);
  }
});

Deno.test("purge runs: the typed confirmation is checked before the database, and a run that isn't documents never touches storage", async () => {
  const RUN = "c3000000-0000-0000-0000-000000000001";
  for (const confirm of ["", "purge 2", "PURGE", "PURGE two", "DELETE 2"]) {
    const d = db();
    await assertRejects(() => run(d, "retention_run_execute", { id: RUN, confirm }, "security_admin"), InputError, "Type exactly");
    assertEquals(d.calls, []);
  }
  const d = db(() => ({ data: { id: RUN, status: "done", removed_count: 3 } }));
  assertEquals(await run(d, "retention_run_execute", { id: RUN, confirm: "PURGE 3" }, "security_admin"), { id: RUN, status: "done", removed_count: 3 });
  assertEquals(d.calls, [["zella_retention_run_execute", { p_actor: "admin-user", p_run: RUN, p_confirm: "PURGE 3" }]]);
  assertEquals(d.removed, []);
});

Deno.test("purge runs: document files are removed from the documents bucket and recorded; a file storage no longer has counts as removed", async () => {
  const RUN = "c3000000-0000-0000-0000-000000000002";
  const answer = (fn: string) => ({ data: fn === "zella_retention_run_execute" ? { id: RUN, status: "files_pending", file_paths: ["b/a.pdf", "b/b.pdf", "b/c.pdf"] } : { id: RUN, status: "done" } });
  const all = db(answer);
  await run(all, "retention_run_execute", { id: RUN, confirm: "PURGE 3" }, "zella_owner");
  assertEquals(all.removed, [["business-documents", ["b/a.pdf", "b/b.pdf", "b/c.pdf"]]]);
  assertEquals(all.calls[1], ["zella_retention_run_files_done", { p_actor: "admin-user", p_run: RUN, p_removed: ["b/a.pdf", "b/b.pdf", "b/c.pdf"], p_error: null }]);
  const some = db(answer, (_b, paths) => ({ data: paths.filter((p) => p !== "b/b.pdf").map((name) => ({ name })), error: null }));
  await run(some, "retention_run_execute", { id: RUN, confirm: "PURGE 3" }, "zella_owner");
  assertEquals(some.calls[1][1].p_removed, ["b/a.pdf", "b/b.pdf", "b/c.pdf"]);
  assertEquals(some.calls[1][1].p_error, null);
  const broken = db(answer, () => ({ data: null, error: { message: "storage unavailable" } }));
  await run(broken, "retention_run_execute", { id: RUN, confirm: "PURGE 3" }, "zella_owner");
  assertEquals(broken.calls[1][1].p_removed, []);
  assertEquals(String(broken.calls[1][1].p_error).startsWith("Storage refused"), true);
});

Deno.test("purge runs: each guard the database checks reaches the admin with its meaning and status", async () => {
  for (const [code, status] of [["PURGE_SWITCHED_OFF", 409], ["APPROVER_REQUIRED", 403], ["NOT_APPROVED", 409], ["LEGAL_REVIEW_PENDING", 409], ["CONFIRM_MISMATCH", 400], ["ALREADY_APPROVED", 409], ["OWNER_REQUIRED", 403], ["NOT_ALLOWED", 403]] as const) {
    const d = db(() => ({ error: `${code}` }));
    const err = await assertRejects(() => run(d, "retention_run_execute", { id: "c3000000-0000-0000-0000-000000000003", confirm: "PURGE 1" }, "zella_owner"), InputError);
    assertEquals((err as InputError).status, status);
    assertEquals(d.removed, []);
  }
  assertEquals([RETENTION_PERMISSIONS.retention_run_execute, RETENTION_PERMISSIONS.retention_run_approve, RETENTION_PERMISSIONS.retention_runs], ["security.manage", "security.manage", "security.view"]);
});

Deno.test("business purge: the name is required before the database; files are removed per bucket and only from the three buckets", async () => {
  const RUN = "c3000000-0000-0000-0000-000000000009";
  const none = db();
  await assertRejects(() => run(none, "business_purge_execute", { id: RUN, confirmName: "" }, "zella_owner"), InputError, "Type the business");
  await assertRejects(() => run(none, "business_purge_request", { businessId: BIZ, exportOfferedAt: "not a date", exportOfferNote: "Emailed", reason: "Past" }, "security_admin"), InputError);
  assertEquals(none.calls, []);
  const d = db((fn) => ({ data: fn === "zella_business_purge_execute"
    ? { id: RUN, status: "files_pending", file_paths: ["business-documents/b/id.png", "brand-assets/b/logo.png", "elsewhere/b/x.png"] } : { id: RUN, status: "failed" } }));
  await run(d, "business_purge_execute", { id: RUN, confirmName: "Closed Test Salon" }, "zella_owner");
  assertEquals(d.calls[0], ["zella_business_purge_execute", { p_actor: "admin-user", p_run: RUN, p_confirm_name: "Closed Test Salon" }]);
  assertEquals(d.removed, [["business-documents", ["b/id.png"]], ["brand-assets", ["b/logo.png"]]]);
  assertEquals(d.calls[1][1].p_removed, ["business-documents/b/id.png", "brand-assets/b/logo.png"]);
  assertEquals(d.calls[1][1].p_error, "1 files are in no bucket a purge may use");
});

Deno.test("purge runs: a stopped file removal is retried from the files still listed, and the purge never runs again", async () => {
  const RUN = "c3000000-0000-0000-0000-000000000004";
  const d = db((fn) => ({ data: fn === "zella_retention_run_files_resume" ? ["b/b.pdf"] : { id: RUN, status: "done" } }));
  assertEquals(await run(d, "retention_run_files_retry", { id: RUN }, "security_admin"), { id: RUN, status: "done" });
  assertEquals(d.calls.map((c) => c[0]), ["zella_retention_run_files_resume", "zella_retention_run_files_done"]);
  assertEquals(d.removed, [["business-documents", ["b/b.pdf"]]]);
  assertEquals(d.calls[1][1], { p_actor: "admin-user", p_run: RUN, p_removed: ["b/b.pdf"], p_error: null });
  const broken = db((fn) => ({ data: fn === "zella_retention_run_files_resume" ? ["b/b.pdf"] : { id: RUN, status: "failed" } }), () => ({ data: null, error: { message: "storage unavailable" } }));
  await run(broken, "retention_run_files_retry", { id: RUN }, "security_admin");
  assertEquals(broken.calls[1][1].p_removed, []);
  assertEquals(String(broken.calls[1][1].p_error).startsWith("Storage refused"), true);
  for (const [code, status] of [["APPROVER_REQUIRED", 403], ["REMOVAL_IN_PROGRESS", 409], ["LEGAL_REVIEW_PENDING", 409], ["BUSINESS_PURGE_SEPARATE", 400]] as const) {
    const refused = db(() => ({ error: code }));
    const err = await assertRejects(() => run(refused, "retention_run_files_retry", { id: RUN }, "security_admin"), InputError);
    assertEquals((err as InputError).status, status);
    assertEquals(refused.removed, []);
  }
  assertEquals([RETENTION_PERMISSIONS.retention_run_files_retry, RETENTION_PERMISSIONS.business_purge_files_retry], ["security.manage", "security.manage"]);
});

Deno.test("business purge: a stopped file removal is retried per bucket and recorded by the business purge", async () => {
  const RUN = "c3000000-0000-0000-0000-000000000010";
  const d = db((fn) => ({ data: fn === "zella_business_purge_files_resume" ? ["brand-assets/b/logo.png"] : { id: RUN, status: "done" } }));
  await run(d, "business_purge_files_retry", { id: RUN }, "zella_owner");
  assertEquals(d.calls.map((c) => c[0]), ["zella_business_purge_files_resume", "zella_business_purge_files_done"]);
  assertEquals(d.removed, [["brand-assets", ["b/logo.png"]]]);
  assertEquals(d.calls[1][1].p_removed, ["brand-assets/b/logo.png"]);
});

Deno.test("a legal hold placed while a purge removes that business's files is refused with its meaning", async () => {
  for (const [action, fields, code] of [["legal_hold_place", { businessId: BIZ, reason: "Counsel" }, "PURGE_IN_PROGRESS"]] as const) {
    const d = db(() => ({ error: `${code}` }));
    const err = await assertRejects(() => run(d, action, fields, "security_admin"), InputError, "purge run");
    assertEquals((err as InputError).status, 409);
  }
});

Deno.test("business purge: each refusal keeps its meaning, and nothing is removed from storage", async () => {
  for (const [code, status] of [["AUDIT_HISTORY_AT_RISK", 409], ["BILLING_RECORDS_KEPT", 409], ["NUMBERS_STILL_ASSIGNED", 409], ["ASSISTANT_ACTIVE", 409], ["PURGE_LIST_INCOMPLETE", 409], ["EMAIL_BEING_SENT", 409], ["NUMBER_BEING_BOUGHT", 409], ["WORK_IN_PROGRESS", 409], ["EMAIL_DOMAIN_BEING_REMOVED", 409], ["EMAIL_CODE_UNCLASSIFIED", 409], ["EXPORT_OFFER_TOO_RECENT", 409], ["NOT_PAST_RETENTION", 409], ["PURGE_SWITCHED_OFF", 409], ["APPROVER_REQUIRED", 403], ["CONFIRM_MISMATCH", 400]] as const) {
    const d = db(() => ({ error: `${code}: details` }));
    const err = await assertRejects(() => run(d, "business_purge_execute", { id: "c3000000-0000-0000-0000-000000000009", confirmName: "Closed Test Salon" }, "zella_owner"), InputError);
    assertEquals((err as InputError).status, status);
    assertEquals(d.removed, []);
  }
});

Deno.test("purge approval (owner decision, 4 Dec 2026): the asker and admins who aren't owners are told who approves", async () => {
  for (const [code, status, words] of [["OWN_REQUEST", 403, /owner who didn't ask/], ["OWNER_REQUIRED", 403, /Zella Voice owner/], ["ALREADY_APPROVED", 409, /already approved/]] as const) {
    const d = db(() => ({ error: `${code}` }));
    const err = await assertRejects(() => run(d, "retention_run_approve", { id: "c3000000-0000-0000-0000-000000000003", reason: "Looked at it" }, "zella_owner"), InputError) as InputError;
    assertEquals(err.status, status, code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
    assertEquals(/second person/.test(err.message), false, code);   // the two-approver rule is gone
  }
});

Deno.test("running a purge (review 6194759454): the refusals describe the one approval rule, never two people", async () => {
  for (const [code, status, words] of [["APPROVER_REQUIRED", 403, /Only a person who approved this run can run it/], ["NOT_APPROVED", 409, /one Zella Voice owner who didn't ask for it/]] as const) {
    for (const action of ["retention_run_execute", "business_purge_execute"] as const) {
      const d = db(() => ({ error: `${code}` }));
      const fields = action === "retention_run_execute" ? { id: "c3000000-0000-0000-0000-000000000003", confirm: "PURGE 1" } : { id: "c3000000-0000-0000-0000-000000000009", confirmName: "Closed Test Salon" };
      const err = await assertRejects(() => run(d, action, fields, "zella_owner"), InputError) as InputError;
      assertEquals(err.status, status, `${action} ${code}`);
      assertEquals(words.test(err.message), true, `${action} ${code}: ${err.message}`);
      assertEquals(/two (different )?people/.test(err.message), false, `${action} ${code}`);
    }
  }
});

// owner decision D-118 (5 Dec 2026): only the Zella Voice owners (the owner or the partner, D-80) put a stuck Vapi
// deletion back in the queue, with a fresh two step code (ACC-19); the database decides who is an owner (a partner's
// role isn't zella_owner, so this server doesn't check the role), checks the hold and audits it
Deno.test("stuck deletions: retrying one needs a fresh code, and the database decides who may and why not", async () => {
  const { FRESH_CODE_ACTIONS } = await import("./mfa_gate.ts");
  assertEquals(FRESH_CODE_ACTIONS.includes("provider_deletion_retry"), true);
  assertEquals(RETENTION_PERMISSIONS.provider_deletion_retry, "security.manage");
  const d = db(() => ({ data: "queued" }));
  await assertRejects(() => run(d, "provider_deletion_retry", { id: "nope", reason: "Checked at Vapi" }), InputError);
  assertEquals(d.calls, []);
  for (const role of ["zella_owner", "security_admin"]) {
    assertEquals(await run(d, "provider_deletion_retry", { id: BIZ, reason: "Checked at Vapi" }, role), "queued");
  }
  assertEquals(d.calls, [["zella_provider_deletion_retry", { p_actor: "admin-user", p_id: BIZ, p_reason: "Checked at Vapi" }],
    ["zella_provider_deletion_retry", { p_actor: "admin-user", p_id: BIZ, p_reason: "Checked at Vapi" }]]);
  for (const [code, status, words] of [["OWNER_REQUIRED", 403, "Only a Zella Voice owner"], ["LEGAL_HOLD", 409, "legal hold"],
    ["NOT_RETRYABLE", 409, "stopped"]] as const) {
    const err = await assertRejects(() => run(db(() => ({ error: code })), "provider_deletion_retry", { id: BIZ, reason: "Checked at Vapi" }, "security_admin"), InputError);
    assertEquals([(err as InputError).status, (err as InputError).message.includes(words)], [status, true], code);
  }
});

// Owner, 15 Dec 2026 (D-304): recording can be switched on only while deletion at the voice provider is on
// (vapi_deletion_live). The policy read says whether it is, from the platform setting (null when it couldn't be read),
// and the database's refusal has its own words.
Deno.test("the recording policy says whether deletion at the voice provider is on", async () => {
  const answer = (on: unknown, err?: string) => (fn: string) =>
    fn === "zella_setting" ? (err ? { error: err } : { data: on }) : { data: { legal_approved: true, businesses: [] } };
  const on = db(answer(true));
  assertEquals(await run(on, "recording_policy_get", {}), { legal_approved: true, businesses: [], provider_deletion_on: true });
  assertEquals(on.calls.find(([fn]) => fn === "zella_setting")?.[1], { p_key: "vapi_deletion_live", p_default: false });
  assertEquals((await run(db(answer(false)), "recording_policy_get", {}) as Json).provider_deletion_on, false);
  assertEquals((await run(db(answer("true")), "recording_policy_get", {}) as Json).provider_deletion_on, false);   // only a JSON true is on
  assertEquals((await run(db(answer(null, "connection reset")), "recording_policy_get", {}) as Json).provider_deletion_on, null);
  // the database's own answer wins when it gives one
  const own = db((fn) => fn === "zella_setting" ? { data: false } : { data: { legal_approved: true, businesses: [], provider_deletion_on: true } });
  assertEquals((await run(own, "recording_policy_get", {}) as Json).provider_deletion_on, true);
});

Deno.test("switching recording on while provider deletion is off is refused in words", async () => {
  const d = db((fn) => fn === "zella_recording_policy_set" ? { error: "RECORDING_NEEDS_PROVIDER_DELETION" } : { data: {} });
  const e = await assertRejects(() => run(d, "recording_policy_set", { businessId: BIZ, on: true, reason: "Asked by owner", confirm: RECORDING_ON_WORD }));
  assertEquals((e as Error).message, "Recording can't be turned on until deletion at the voice provider is switched on. Nothing was saved.");
});
