import { assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { endSessionsAfterChange, endsSessions, SESSIONS_NOT_ENDED } from "./access.ts";
import { accessRole } from "./owner_flag.ts";

const owner = { role: "zella_owner", is_active: true };
const support = { role: "support_admin", is_active: true };
const fake = (reply: { data: unknown; error: unknown }) => {
  const calls: unknown[] = [];
  const admin = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return reply; } } as unknown as SupabaseClient;
  return { admin, calls };
};

Deno.test("sessions end on removal and on a role change, never otherwise", () => {
  assertEquals(endsSessions(support, { ...support, is_active: false }), true);    // removed
  assertEquals(endsSessions(owner, support), true);                                // role changed
  assertEquals(endsSessions(support, support), false);                             // nothing changed
  assertEquals(endsSessions({ ...support, is_active: false }, support), false);    // reactivated: nothing to end
  assertEquals(endsSessions({ ...support, is_active: false }, { ...owner, is_active: false }), false); // inactive stays inactive
});

Deno.test("a removal or role change ends the target's sessions through the server only function", async () => {
  const { admin, calls } = fake({ data: 2, error: null });
  assertEquals(await endSessionsAfterChange(admin, "target", owner, support), { sessionsEnded: 2 });
  assertEquals(calls, [["zella_end_user_sessions", { p_user_id: "target" }]]);
});

Deno.test("no change, no call", async () => {
  const { admin, calls } = fake({ data: 2, error: null });
  assertEquals(await endSessionsAfterChange(admin, "target", support, support), { sessionsEnded: 0 });
  assertEquals(calls, []);
});

Deno.test("a database failure keeps the change and says the devices weren't signed out", async () => {
  for (const reply of [{ data: null, error: { message: "function does not exist" } }, { data: "x", error: null }]) {
    const { admin } = fake(reply);
    assertEquals(await endSessionsAfterChange(admin, "target", support, { ...support, is_active: false }), { sessionsEnded: null, sessionsWarning: SESSIONS_NOT_ENDED });
  }
});

import { accessHandlers, ACCESS_PERMISSIONS, passwordProblem, SELF_ACTIONS } from "./access.ts";
class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = { InputError, requireId: (v: unknown) => { if (typeof v !== "string" || !/^[0-9a-f-]{36}$/.test(v)) throw new InputError("bad id"); return v; } };
const F1 = "11111111-1111-1111-1111-111111111111", F2 = "22222222-2222-2222-2222-222222222222", F3 = "33333333-3333-3333-3333-333333333333";
// a fake server client: the factors of each user, and every admin call made
function authFake(factors: Record<string, { id: string; status: string; friendly_name?: string }[]>, opts: { updateError?: string; recorded?: string[] } = {}) {
  const calls: unknown[] = [];
  // audit_logs reads: the admin.mfa_added entries already written (opts.recorded holds their factor ids)
  const from = (table: string) => {
    const f: Record<string, string> = {};
    const q = { select: () => q, eq: (k: string, v: string) => { f[k] = v; return q; },
      limit: async () => { calls.push(["read", f.user_id, table, f.entity_id]); return { data: table === "audit_logs" && f.action === "admin.mfa_added" && (opts.recorded ?? []).includes(f.entity_id) ? [{ id: "a1" }] : [], error: null }; } };
    return q;
  };
  // zella_remove_mfa_factor as the database does it: refuses the last verified factor and anyone else's
  const admin = { from, rpc: async (fn: string, a: { p_user_id: string; p_factor_id: string }) => {
    if (fn !== "zella_remove_mfa_factor") return { data: null, error: { message: "unexpected rpc" } };
    calls.push(["remove", a.p_user_id, a.p_factor_id]);
    const mine = (factors[a.p_user_id] ?? []).filter((f) => f.status === "verified");
    if (!mine.some((f) => f.id === a.p_factor_id)) return { data: null, error: { message: "NOT_FOUND" } };
    if (mine.length < 2) return { data: null, error: { message: "LAST_FACTOR" } };
    factors[a.p_user_id] = (factors[a.p_user_id] ?? []).filter((f) => f.id !== a.p_factor_id);
    return { data: mine.length - 1, error: null };
  }, auth: { admin: {
    mfa: {
      listFactors: async ({ userId }: { userId: string }) => { calls.push(["list", userId]); return { data: { factors: factors[userId] ?? [] }, error: null }; },
      deleteFactor: async (a: { userId: string; id: string }) => { calls.push(["delete", a.userId, a.id]); return { data: { id: a.id }, error: null }; },
    },
    updateUserById: async (id: string, attrs: unknown) => { calls.push(["update", id, attrs]); return { data: {}, error: opts.updateError ? { message: opts.updateError } : null }; },
  } } } as unknown as SupabaseClient;
  return { admin, calls };
}

Deno.test("the self service actions are for every active admin and only their own account", () => {
  assertEquals(SELF_ACTIONS, ["me_mfa_added", "me_mfa_authorize_add", "me_mfa_remove", "me_password_change"]);
  for (const a of SELF_ACTIONS) assertEquals(ACCESS_PERMISSIONS[a], "self");
});

Deno.test("me_mfa_authorize_add asks the database for a permit only with a fresh code, for the caller's own pending authenticator", async () => {
  const calls: unknown[] = [];
  const db = (data: unknown, error: unknown = null) => ({ rpc: async (fn: string, a: unknown) => { calls.push([fn, a]); return { data, error }; } } as unknown as SupabaseClient);
  const at = Date.UTC(2026, 11, 4, 12, 0, 0) / 1000;
  // no fresh code in the token: refused before the database is asked
  let refused = await accessHandlers(db(true), { factorId: F2 }, "me", kit, null, null).handlers.me_mfa_authorize_add().catch((e: InputError) => e) as InputError;
  assertEquals([refused instanceof InputError, refused.status, calls.length], [true, 403, 0]);
  // a malformed id: refused before the database is asked
  refused = await accessHandlers(db(true), { factorId: "x" }, "me", kit, null, at).handlers.me_mfa_authorize_add().catch((e: InputError) => e) as InputError;
  assertEquals([refused instanceof InputError, calls.length], [true, 0]);
  // the database says no (not the caller's, not pending, no verified authenticator, expired): refused with words
  refused = await accessHandlers(db(false), { factorId: F2 }, "me", kit, null, at).handlers.me_mfa_authorize_add().catch((e: InputError) => e) as InputError;
  assertEquals([refused instanceof InputError, refused.status], [true, 403]);
  // a database error is passed on, never treated as approval
  refused = await accessHandlers(db(null, { message: "boom" }), { factorId: F2 }, "me", kit, null, at).handlers.me_mfa_authorize_add().catch((e: InputError) => e) as InputError;
  assertEquals(refused instanceof InputError, false);
  // approved: the caller's own id from the session and the code's expiry, never values from the request
  calls.length = 0;
  assertEquals(await accessHandlers(db(true), { factorId: F2, userId: "someone-else" }, "me", kit, null, at).handlers.me_mfa_authorize_add(), { factorId: F2 });
  assertEquals(calls, [["zella_authorize_admin_mfa_add", { p_user_id: "me", p_factor_id: F2, p_expires_at: "2026-12-04T12:00:00.000Z" }]]);
});

Deno.test("me_mfa_added records only a verified authenticator that is really the caller's", async () => {
  const { admin, calls } = authFake({ me: [{ id: F1, status: "verified", friendly_name: "Phone" }, { id: F2, status: "unverified" }], other: [{ id: F3, status: "verified" }] });
  const h = (fields: Record<string, unknown>) => accessHandlers(admin, fields, "me", kit);
  assertEquals(await h({ factorId: F1 }).handlers.me_mfa_added(), { factorId: F1, friendlyName: "Phone", alreadyRecorded: false });
  for (const id of [F2, F3]) {                                   // not verified yet; someone else's
    const e = await h({ factorId: id }).handlers.me_mfa_added().catch((x) => x);
    assertEquals([e instanceof InputError, (e as InputError).status], [true, 404]);
  }
  // the user is always the caller: a userId in the request is ignored
  await h({ factorId: F1, userId: "other" }).handlers.me_mfa_added();
  assertEquals(calls.every((c) => (c as unknown[])[1] === "me"), true);
  assertEquals(h({}).audited.me_mfa_added({ factorId: F1, friendlyName: "Phone", alreadyRecorded: false }), { action: "admin.mfa_added", entity_type: "mfa_factor", entity_id: F1, new_data: { friendly_name: "Phone" } });
});

Deno.test("me_mfa_added is recorded once per authenticator: a retry after a lost answer writes nothing new", async () => {
  const { admin } = authFake({ me: [{ id: F1, status: "verified", friendly_name: "Phone" }] }, { recorded: [F1] });
  const h = accessHandlers(admin, { factorId: F1 }, "me", kit);
  const r = await h.handlers.me_mfa_added();
  assertEquals(r, { factorId: F1, friendlyName: "Phone", alreadyRecorded: true });
  assertEquals(h.audited.me_mfa_added(r as Record<string, unknown> as never), null);
});

Deno.test("me_mfa_remove removes through the locked database function, never the last authenticator or someone else's", async () => {
  const one = authFake({ me: [{ id: F1, status: "verified" }, { id: F2, status: "unverified" }] });
  const e = await accessHandlers(one.admin, { factorId: F1 }, "me", kit).handlers.me_mfa_remove().catch((x) => x);
  assertEquals((e as InputError).status, 409);
  const factors = () => ({ me: [{ id: F1, status: "verified" }, { id: F2, status: "verified", friendly_name: "Old phone" }], other: [{ id: F3, status: "verified" }] });
  const other = await accessHandlers(authFake(factors()).admin, { factorId: F3 }, "me", kit).handlers.me_mfa_remove().catch((x) => x);
  assertEquals((other as InputError).status, 404);
  const two = authFake(factors());
  assertEquals(await accessHandlers(two.admin, { factorId: F2 }, "me", kit).handlers.me_mfa_remove(), { factorId: F2, friendlyName: "Old phone", left: 1 });
  assertEquals(two.calls.filter((c) => (c as unknown[])[0] === "remove"), [["remove", "me", F2]]);
  assertEquals(two.calls.some((c) => (c as unknown[])[0] === "delete"), false);   // never Supabase Auth's unguarded delete
  // two removals at once: the database answers one at a time, so the second finds only one left (LAST_FACTOR)
  const race = authFake(factors());
  const [a, b] = await Promise.all([F1, F2].map((id) => accessHandlers(race.admin, { factorId: id }, "me", kit).handlers.me_mfa_remove().catch((x) => x)));
  assertEquals([a, b].filter((r) => r instanceof InputError && (r as InputError).status === 409).length, 1);
  // and the other one really went through: it names the authenticator it removed, with one left
  const done = [a, b].find((r) => !(r instanceof InputError) && !(r instanceof Error)) as { factorId: string; left: number } | undefined;
  assertEquals([[F1, F2].includes(done?.factorId ?? ""), done?.left], [true, 1]);
  assertEquals(race.calls.filter((c) => (c as unknown[])[0] === "remove").length, 2);
  assertEquals(accessHandlers(two.admin, {}, "me", kit).audited.me_mfa_remove({ factorId: F2, friendlyName: "Old phone", left: 1 }),
    { action: "admin.mfa_removed", entity_type: "mfa_factor", entity_id: F2, old_data: { friendly_name: "Old phone" }, new_data: { left: 1 } });
});

Deno.test("me_password_change checks the rule, changes only the caller's password and never audits it", async () => {
  assertEquals(passwordProblem("Abcdefg1"), null);
  for (const bad of ["", "Abc1", "abcdefgh1", "ABCDEFGH1", "Abcdefghi", "A1" + "a".repeat(63), 12345678, null]) assertEquals(typeof passwordProblem(bad), "string", String(bad));
  const ok = authFake({});
  assertEquals(await accessHandlers(ok.admin, { password: "Newpass123", userId: "other" }, "me", kit).handlers.me_password_change(), { changed: true });
  assertEquals(ok.calls, [["update", "me", { password: "Newpass123" }]]);
  const entry = accessHandlers(ok.admin, {}, "me", kit).audited.me_password_change({ changed: true });
  assertEquals(entry, { action: "admin.password_changed", entity_type: "user", entity_id: "me" });
  assertEquals(JSON.stringify(entry).includes("Newpass123"), false);
  const weak = authFake({}, { updateError: "Password is known to be weak and easy to guess" });
  const e = await accessHandlers(weak.admin, { password: "Newpass123" }, "me", kit).handlers.me_password_change().catch((x) => x);
  assertEquals((e as InputError).status, 422);
  const none = authFake({});
  await accessHandlers(none.admin, { password: "short" }, "me", kit).handlers.me_password_change().catch(() => {});
  assertEquals(none.calls, []);
});

import { recordRefusal, REFUSAL_LIMIT } from "./access.ts";
function refusalFake(opts: { allowed?: unknown; rpcError?: boolean; insertError?: boolean; throws?: boolean } = {}) {
  const rpcs: unknown[] = [], inserts: unknown[] = [];
  const admin = {
    rpc: async (name: string, args: unknown) => { if (opts.throws) throw new Error("network down"); rpcs.push([name, args]); return { data: opts.allowed ?? true, error: opts.rpcError ? { message: "x" } : null }; },
    from: (table: string) => ({ insert: async (row: unknown) => { inserts.push([table, row]); return { error: opts.insertError ? { message: "x" } : null }; } }),
  } as unknown as SupabaseClient;
  return { admin, rpcs, inserts };
}
const ctx = { userId: "u1", ip: "203.0.113.9", userAgent: "Test browser" };

Deno.test("a refused admin call is recorded with ip and user agent, under the rate limit", async () => {
  const f = refusalFake();
  assertEquals(await recordRefusal(f.admin, ctx, { code: "NOT_PERMITTED", action: "admin_invite", permission: "admins.manage" }), true);
  assertEquals(f.rpcs, [["zella_rate_limit", { p_key: "refusal:u1:NOT_PERMITTED", p_max: 5, p_window_seconds: 600 }]]);
  assertEquals(REFUSAL_LIMIT, { max: 5, windowSeconds: 600 });
  assertEquals(f.inserts, [["audit_logs", { user_id: "u1", action: "security.admin_refused", entity_type: "admin_request", ip_address: "203.0.113.9", user_agent: "Test browser",
    new_data: { code: "NOT_PERMITTED", action: "admin_invite", permission: "admins.manage" } }]]);
});

Deno.test("over the limit nothing more is written", async () => {
  const f = refusalFake({ allowed: false });
  assertEquals(await recordRefusal(f.admin, ctx, { code: "MFA_REQUIRED", action: "dashboard_data" }), false);
  assertEquals(f.inserts, []);
});

Deno.test("an action name from the request is kept only when it looks like one", async () => {
  const f = refusalFake();
  await recordRefusal(f.admin, ctx, { code: "NOT_ADMIN", action: "<script>alert(1)</script>" });
  await recordRefusal(f.admin, ctx, { code: "NOT_ADMIN" });
  assertEquals(f.inserts.map((i) => ((i as [string, { new_data: { action: unknown } }])[1]).new_data.action), [null, null]);
});

Deno.test("recording never throws, whatever fails", async () => {
  for (const opts of [{ rpcError: true }, { insertError: true }, { throws: true }, { allowed: "yes" }]) {
    assertEquals(await recordRefusal(refusalFake(opts).admin, ctx, { code: "NOT_ADMIN" }), false, JSON.stringify(opts));
  }
});

import { actionText, applyAuditFilters, AUDIT_EXPORT_MAX_ROWS, auditCursor, auditFilters, csvCell, nextAuditCursor } from "./access.ts";
const B = "b3000000-0000-0000-0000-0000000000a1", U = "30000000-0000-0000-0000-0000000000a1";

Deno.test("audit filters: checked, a malformed one refused, the end date covers that whole day", () => {
  assertEquals(auditFilters({ businessId: B, actorId: U, auditAction: "admin.updated", action: "audit_logs", entityType: "platform_admin", entityId: U, from: "2026-11-01", to: "2026-11-16" }, InputError), {
    businessId: B, actorId: U, auditAction: "admin.updated", entityType: "platform_admin", entityId: U, from: "2026-11-01T00:00:00.000Z", to: "2026-11-17T00:00:00.000Z",
  });
  assertEquals(auditFilters({ action: "audit_export" }, InputError), {});   // the function's own action is never a filter
  assertEquals(auditFilters({}, InputError), {});
  assertEquals(auditFilters({ search: "Admin. Up-dated!" }, InputError), { search: "admin.updated" });
  // days in the admin's time zone: 1 Nov starts at midnight New York (still summer time), 16 Nov ends at the next midnight
  assertEquals(auditFilters({ from: "2026-11-01", to: "2026-11-16", timeZone: "America/New_York" }, InputError),
    { from: "2026-11-01T04:00:00.000Z", to: "2026-11-17T05:00:00.000Z", timeZone: "America/New_York" });
  assertEquals(auditFilters({ timeZone: "America/New_York" }, InputError), {});
  for (const bad of [{ businessId: "x" }, { actorId: "1; drop" }, { auditAction: "a,b" }, { entityType: "x y" }, { entityId: "nope" }, { from: "2026-13-01" }, { to: "16/11/2026" },
    { from: "2026-11-10", to: "2026-11-01" }, { from: "2026-02-30" }, { from: "2026-11-01", timeZone: "Mars/Base" }, { businessId: 7 }, { auditAction: ["a"] }]) {
    let threw = false;
    try { auditFilters(bad, InputError); } catch (e) { threw = e instanceof InputError; }
    assertEquals(threw, true, JSON.stringify(bad));
  }
});

Deno.test("system changes: hidden unless asked for, by the switch or by choosing that action (owner, 20 Dec 2026)", () => {
  // the filter: true shows them, left out or false hides them, anything else is refused
  assertEquals(auditFilters({ system: true }, InputError), { system: true });
  assertEquals(auditFilters({ system: false }, InputError), {});
  assertEquals(auditFilters({ system: null }, InputError), {});
  for (const bad of [{ system: "true" }, { system: 1 }, { system: ["x"] }]) {
    let threw = false;
    try { auditFilters(bad, InputError); } catch (e) { threw = e instanceof InputError; }
    assertEquals(threw, true, JSON.stringify(bad));
  }
  const query = (f: Record<string, unknown>) => {
    const calls: unknown[][] = [];
    const q: Record<string, (...a: unknown[]) => unknown> = {};
    for (const m of ["order", "eq", "neq", "ilike", "gte", "lt", "or", "not"]) q[m] = (...a: unknown[]) => { calls.push([m, ...a]); return q; };
    applyAuditFilters(q, f, null, "zella_owner");
    return calls.filter(([m]) => m === "not");
  };
  const hidden = [["not", "action", "in", "(privileged_insert,privileged_update,privileged_delete)"]];
  assertEquals(query({}), hidden);
  assertEquals(query({ search: "privileged" }), hidden);   // a search alone never brings them back
  assertEquals(query({ system: true }), []);
  assertEquals(query({ auditAction: "privileged_update" }), []);   // choosing that action shows it
  assertEquals(query({ auditAction: "admin.updated" }), hidden);
});

Deno.test("the audit cursor keeps the exact time and id, and refuses anything else", () => {
  const row = { created_at: "2026-11-16T14:00:00.123456+00:00", id: U };
  assertEquals(auditCursor(nextAuditCursor(row)), { at: "2026-11-16T14:00:00.123456+00:00", id: U });
  for (const bad of ["", "2026-11-16T14:00:00Z", `x|${U}`, "2026-11-16T14:00:00Z|nope", `2026-11-16T14:00:00Z|${U}|x`, `2026-11-16T14:00:00Z),id.gt.(|${U}`, null, 5]) assertEquals(auditCursor(bad), null, String(bad));
});

Deno.test("filters and the cursor become the query: newest first, ties ordered by id", () => {
  const calls: unknown[] = [];
  const q: Record<string, (...a: unknown[]) => unknown> = {};
  for (const m of ["order", "eq", "ilike", "gte", "lt", "or", "not"]) q[m] = (...a: unknown[]) => { calls.push([m, ...a]); return q; };
  applyAuditFilters(q, { businessId: B, actorId: U, auditAction: "admin.updated", search: "ignored", from: "2026-11-01T00:00:00.000Z", to: "2026-11-17T00:00:00.000Z", entityType: "platform_admin", entityId: U },
    { at: "2026-11-16T14:00:00.123456+00:00", id: U }, "zella_owner");
  assertEquals(calls, [
    ["order", "created_at", { ascending: false }], ["order", "id", { ascending: false }],
    ["eq", "business_id", B], ["eq", "user_id", U], ["eq", "action", "admin.updated"],
    ["not", "action", "in", "(privileged_insert,privileged_update,privileged_delete)"],
    ["eq", "entity_type", "platform_admin"], ["eq", "entity_id", U],
    ["gte", "created_at", "2026-11-01T00:00:00.000Z"], ["lt", "created_at", "2026-11-17T00:00:00.000Z"],
    ["or", `created_at.lt."2026-11-16T14:00:00.123456+00:00",and(created_at.eq."2026-11-16T14:00:00.123456+00:00",id.lt.${U})`],
  ]);
});

Deno.test("CSV cells: formulas are defused, quotes and line breaks are quoted, objects become JSON", () => {
  assertEquals(csvCell("plain"), "plain");
  for (const f of ["=SUM(A1)", "+1", "-2", "@cmd", "\tx", "\rx", "\uFF1DSUM(A1)", "\uFF0B1", "\uFF0D2", "\uFF20cmd"]) assertEquals(csvCell(f).replace(/^"|"$/g, "").startsWith("'"), true, f);
  assertEquals(csvCell("=1+1"), "'=1+1");
  assertEquals(csvCell('say "hi", ok'), '"say ""hi"", ok"');
  assertEquals(csvCell("two\nlines"), '"two\nlines"');
  assertEquals(csvCell({ a: "=x" }), '"{""a"":""=x""}"');
  assertEquals(csvCell(null), "");
  assertEquals(csvCell(7), "7");
});

// a fake audit_logs of n rows, newest first, served through the query builder the export uses
function exportFake(n: number, actionOf: (i: number) => string = (i) => (i % 2 ? "admin.updated" : "=evil()")) {
  const all = Array.from({ length: n }, (_, i) => ({ id: `00000000-0000-0000-0000-${String(n - i).padStart(12, "0")}`, action: actionOf(i),
    business_id: null, user_id: null, entity_type: "x", entity_id: null, old_data: null, new_data: { n: i }, ip_address: "203.0.113.1", user_agent: "UA", created_at: "2026-11-16T10:00:00.000001+00:00" }));
  let reads = 0;
  const admin = {
    from: () => {
      let after: string | null = null, lim = 1000;
      const where: [string, unknown][] = [];
      const not: [string, unknown][] = [];
      const q: Record<string, unknown> = {};
      for (const m of ["select", "order", "ilike", "gte", "lt"]) q[m] = () => q;
      q.eq = (k: string, v: unknown) => { where.push([k, v]); return q; };   // filters really filter
      q.neq = (k: string, v: unknown) => { not.push([k, v]); return q; };
      // "not in (a,b)": each value left out
      q.not = (k: string, op: string, list: string) => { if (op === "in") for (const v of list.replace(/^\(|\)$/g, "").split(",")) not.push([k, v]); return q; };
      q.or = (s: string) => { after = /id\.lt\.([0-9a-f-]{36})/.exec(s)?.[1] ?? null; return q; };
      q.limit = (l: number) => { lim = l; return q; };
      q.then = (res: (v: unknown) => void) => {
        reads++;
        const rows = all.filter((r) => where.every(([k, v]) => (r as Record<string, unknown>)[k] === v)
          && not.every(([k, v]) => (r as Record<string, unknown>)[k] !== v));
        const start = after ? rows.findIndex((r) => r.id === after) + 1 : 0;
        res({ data: rows.slice(start, start + lim), error: null });
      };
      return q;
    },
    auth: { admin: { getUserById: async () => ({ data: { user: null } }) } },
  } as unknown as SupabaseClient;
  return { admin, reads: () => reads };
}

Deno.test("audit export: owner and super admin only, by default", async () => {
  for (const role of ["support_admin", "read_only_admin", "security_admin", null]) {
    const e = await accessHandlers(exportFake(3).admin, {}, "me", kit, role).handlers.audit_export().catch((x) => x);
    assertEquals((e as InputError).status, 403, String(role));
  }
  for (const role of ["zella_owner", "super_admin"]) assertEquals(((await accessHandlers(exportFake(3).admin, {}, "me", kit, role).handlers.audit_export()) as { rows: number }).rows, 3);
});

Deno.test("audit export: every row once, defused, capped at 10,000 and said so, and audited without the file", async () => {
  // the action filter: only the 1,250 admin.updated rows, each exactly once and in order
  const small = (await accessHandlers(exportFake(2500).admin, { auditAction: "admin.updated" }, "me", kit, "zella_owner").handlers.audit_export()) as { csv: string; rows: number; truncated: boolean; filters: unknown };
  assertEquals([small.rows, small.truncated], [1250, false]);
  const lines = small.csv.trimEnd().split("\r\n");
  assertEquals(lines.length, 1251);
  assertEquals(new Set(lines.slice(1).map((l) => l.split(",")[2])), new Set(["admin.updated"]));     // the action names column
  // the After column holds each row's own number: every matching row appears once, in order (1, 3, 5, ... 2499)
  assertEquals(lines.slice(1).map((l) => JSON.parse(l.split(",").slice(-1)[0].replace(/^"|"$/g, "").replace(/""/g, '"')).n), Array.from({ length: 1250 }, (_, k) => 2 * k + 1));
  // no filter: formulas in cells are defused
  const all = (await accessHandlers(exportFake(4).admin, {}, "me", kit, "zella_owner").handlers.audit_export()) as { csv: string };
  assertEquals(all.csv.split("\r\n").some((l) => /,=evil/.test(l)), false);
  assertEquals(all.csv.split("\r\n").some((l) => l.includes(",'=evil()")), true);
  assertEquals(AUDIT_EXPORT_MAX_ROWS, 10_000);
  const big = (await accessHandlers(exportFake(10_050).admin, {}, "me", kit, "super_admin").handlers.audit_export()) as { rows: number; truncated: boolean };
  assertEquals([big.rows, big.truncated], [10_000, true]);
  const entry = accessHandlers(exportFake(1).admin, {}, "me", kit, "zella_owner").audited.audit_export(small as unknown as Record<string, unknown>);
  assertEquals(entry, { action: "audit.exported", entity_type: "audit_logs", new_data: { filters: { auditAction: "admin.updated" }, rows: 1250, truncated: false } });
  assertEquals(actionText("admin.updated"), "Changed platform admin access");
});

Deno.test("audit export: system changes follow the same switch as the list, and the audit row says which", async () => {
  const fake = () => exportFake(6, (i) => (i % 3 === 0 ? "privileged_update" : "admin.updated")).admin;
  const hidden = (await accessHandlers(fake(), {}, "me", kit, "zella_owner").handlers.audit_export()) as { rows: number; csv: string; filters: unknown };
  assertEquals(hidden.rows, 4);
  assertEquals(hidden.csv.includes("privileged_update"), false);
  assertEquals(hidden.filters, {});
  const shown = (await accessHandlers(fake(), { system: true }, "me", kit, "zella_owner").handlers.audit_export()) as { rows: number; filters: unknown };
  assertEquals(shown.rows, 6);
  const entry = accessHandlers(fake(), {}, "me", kit, "zella_owner").audited.audit_export(shown as unknown as Record<string, unknown>);
  assertEquals((entry as { new_data: { filters: unknown } }).new_data.filters, { system: true });
});

import { businessHoursBetween, dayStart, SUPPORT_HOURS_DEFAULT, supportHours, ticketTiming } from "./access.ts";
Deno.test("business hours: weekdays 9 to 5 in New York, across nights, weekends and the clock change", () => {
  const H = SUPPORT_HOURS_DEFAULT;
  // Monday 16 Nov 2026, New York is UTC-5
  assertEquals(businessHoursBetween("2026-11-16T14:00:00Z", "2026-11-16T18:00:00Z", H), 4);          // 9:00 to 13:00
  assertEquals(businessHoursBetween("2026-11-16T21:00:00Z", "2026-11-17T15:00:00Z", H), 2);          // 16:00 Mon to 10:00 Tue: 1 + 1
  assertEquals(businessHoursBetween("2026-11-20T21:00:00Z", "2026-11-23T15:00:00Z", H), 2);          // Fri 16:00 to Mon 10:00
  assertEquals(businessHoursBetween("2026-11-21T15:00:00Z", "2026-11-22T20:00:00Z", H), 0);          // the weekend
  assertEquals(businessHoursBetween("2026-11-16T03:00:00Z", "2026-11-16T12:00:00Z", H), 0);          // before opening
  // Friday 30 Oct to Monday 2 Nov 2026: the clocks went back on Sunday; 9:00 is 13:00 UTC on Friday, 14:00 on Monday
  assertEquals(businessHoursBetween("2026-10-30T13:00:00Z", "2026-11-02T15:00:00Z", H), 9);
  assertEquals(businessHoursBetween("2026-11-16T18:00:00Z", "2026-11-16T14:00:00Z", H), 0);
  assertEquals(businessHoursBetween("bad", "2026-11-16T14:00:00Z", H), 0);
  // long spans are exact, not cut off: whole weeks are 40 hours each, whatever the clocks did in between
  assertEquals(businessHoursBetween("2024-11-18T14:00:00Z", "2026-11-16T14:00:00Z", H), 104 * 40);   // Monday 9:00 to Monday 9:00, 104 weeks
  assertEquals(businessHoursBetween("2024-11-18T14:00:00Z", "2026-11-16T18:00:00Z", H), 104 * 40 + 4);
  const London = { ...H, timezone: "Europe/London", days: [1, 2, 3, 4, 5, 6] };
  assertEquals(businessHoursBetween("2025-01-06T09:00:00Z", "2025-12-29T09:00:00Z", London), 51 * 48);   // through both clock changes
  // hours that cross the clock change itself (Sundays 01:00 to 04:00 in New York, 8 March 2026 lost 02:00 to 03:00):
  // a long span counts exactly what its days, one by one, count (elapsed time: that Sunday has 2 hours, not 3)
  const night = { ...H, days: [7], start: "01:00", end: "04:00" };
  const from = Date.parse("2026-01-04T00:00:00Z"), to = Date.parse("2026-04-26T12:00:00Z");
  let byDay = 0;
  for (let t = from; t < to; t += 86_400_000) byDay += businessHoursBetween(new Date(t).toISOString(), new Date(Math.min(t + 86_400_000, to)).toISOString(), night);
  assertEquals(businessHoursBetween(new Date(from).toISOString(), new Date(to).toISOString(), night), Math.round(byDay * 100) / 100);
  assertEquals(businessHoursBetween("2026-03-08T05:00:00Z", "2026-03-08T09:00:00Z", night), 2);
});

Deno.test("audit days start at the first instant of the local day, also when midnight is skipped", () => {
  // America/Santiago skipped midnight on 6 September 2026 (23:59 went to 01:00): the day starts at 01:00 local, 04:00Z
  assertEquals(new Date(dayStart(2026, 9, 6, "America/Santiago")).toISOString(), "2026-09-06T04:00:00.000Z");
  assertEquals(auditFilters({ from: "2026-09-05", to: "2026-09-05", timeZone: "America/Santiago" }, InputError),
    { from: "2026-09-05T04:00:00.000Z", to: "2026-09-06T04:00:00.000Z", timeZone: "America/Santiago" });
  assertEquals(new Date(dayStart(2026, 11, 16, "America/New_York")).toISOString(), "2026-11-16T05:00:00.000Z");
});

Deno.test("the setting is read safely, and overdue means no first reply after 4 business hours", () => {
  assertEquals(supportHours(null), SUPPORT_HOURS_DEFAULT);
  assertEquals(supportHours({ days: [1, 9, 1], start: "25:00", end: "08:00", timezone: "Mars/Base", first_response_hours: -3 }), { ...SUPPORT_HOURS_DEFAULT, days: [1] });
  assertEquals(supportHours({ days: [6, 7], start: "10:00", end: "14:00", timezone: "Europe/London", first_response_hours: 2 }), { days: [6, 7], start: "10:00", end: "14:00", timezone: "Europe/London", first_response_hours: 2 });
  const H = SUPPORT_HOURS_DEFAULT;
  assertEquals(ticketTiming({ created_at: "2026-11-16T14:00:00Z", status: "open" }, H, "2026-11-16T18:30:00Z"), { ageHours: 4.5, firstResponseHours: null, overdue: true });
  assertEquals(ticketTiming({ created_at: "2026-11-16T14:00:00Z", status: "open" }, H, "2026-11-16T17:00:00Z").overdue, false);
  assertEquals(ticketTiming({ created_at: "2026-11-16T14:00:00Z", first_response_at: "2026-11-16T15:30:00Z", status: "in_progress" }, H, "2026-11-17T18:00:00Z"), { ageHours: 12, firstResponseHours: 1.5, overdue: false });
  assertEquals(ticketTiming({ created_at: "2026-11-16T14:00:00Z", status: "resolved" }, H, "2026-11-18T18:00:00Z").overdue, false);
});

// review 6182355085: the invitation is sent only once admin access changes can be saved, and a failure after it was
// sent says so (never "Nothing was changed")
import { accessChangesReady, inviteSaveFailed } from "./access.ts";
Deno.test("admin access readiness is asked before any invitation is sent", async () => {
  const ready = fake({ data: true, error: null });
  assertEquals(await accessChangesReady(ready.admin, "owner-id"), true);
  assertEquals(ready.calls, [["zella_actor_can", { p_actor: "owner-id", p_permission: "admins.manage" }]]);
  assertEquals(await accessChangesReady(fake({ data: null, error: { code: "PGRST202", message: "Could not find the function" } }).admin, "x"), false);
});
Deno.test("an access save that fails after the invitation was sent says the email went out", () => {
  const sent = inviteSaveFailed(true, "Their access was changed by someone else just now.");
  assertEquals(/invitation email was sent/.test(sent) && /access wasn't saved/.test(sent) && !/Nothing was changed/.test(sent), true);
  assertEquals(inviteSaveFailed(false, "Their access was changed by someone else just now."), "Their access was changed by someone else just now.");
});
Deno.test("adminInvite checks readiness before inviteUserByEmail and reports a sent invitation", () => {
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  const fn = src.slice(src.indexOf("async function adminInvite"), src.indexOf("export const ACCESS_REFUSALS"));
  assertEquals(fn.indexOf("accessChangesReady(") > 0 && fn.indexOf("accessChangesReady(") < fn.indexOf("inviteUserByEmail("), true);
  assertEquals(fn.includes("inviteSaveFailed(invited"), true);
});

// D-72 (owner, 4 Dec 2026): billing.plan_saved rows hold prices and Zella Voice's costs; only a Zella Voice owner reads
// them on the admin pages. Every other admin role, and a missing role, never gets them (the rows are left out).
Deno.test("audit rows: plan save rows are left out of the query for every role but a Zella Voice owner", () => {
  const run = (role: string | null) => {
    const calls: unknown[][] = [];
    const q: Record<string, (...a: unknown[]) => unknown> = {};
    for (const m of ["order", "eq", "ilike", "gte", "lt", "or", "neq", "not"]) q[m] = (...a: unknown[]) => { calls.push([m, ...a]); return q; };
    applyAuditFilters(q, {}, null, role);
    return calls.filter((c) => c[0] === "neq");
  };
  assertEquals(run("zella_owner"), [], "a Zella Voice owner reads every row");
  for (const role of ["super_admin", "platform_operations", "billing_admin", "support_admin", "security_admin", "read_only_admin", null, ""]) {
    assertEquals(run(role), [["neq", "action", "billing.plan_saved"]], `role ${role}`);
  }
});

Deno.test("audit export: a super admin's file has no plan save row; the owner's has it", async () => {
  // deno-lint-ignore no-explicit-any
  const rows: any[] = [
    { id: "9", action: "billing.plan_saved", business_id: null, user_id: null, created_at: "2026-12-04T10:00:00Z", old_data: { price_cents: 4900 }, new_data: { estimate: { margin_percent: 25 } } },
    { id: "8", action: "business.suspended", business_id: null, user_id: null, created_at: "2026-12-04T09:00:00Z", old_data: null, new_data: { reason: "x" } },
  ];
  const fileFor = async (role: string) => {
    const admin = {
      from(_t: string) {
        const f: unknown[][] = [];
        // deno-lint-ignore no-explicit-any
        const c: any = { select: () => c, then: (res: (v: unknown) => unknown) =>
          res({ data: rows.filter((r) => !f.some((x) => x[0] === "neq" && r[x[1] as string] === x[2])), error: null }) };
        for (const m of ["order", "eq", "ilike", "gte", "lt", "or", "neq", "limit", "in", "not"]) c[m] = (...a: unknown[]) => (f.push([m, ...a]), c);
        return c;
      },
      auth: { admin: { getUserById: () => Promise.resolve({ data: { user: null } }) } },
    } as unknown as SupabaseClient;
    const kit = { InputError: class extends Error { constructor(m: string) { super(m); } }, requireId: (v: unknown) => String(v) };
    // deno-lint-ignore no-explicit-any
    const out: any = await accessHandlers(admin, {}, "u", kit, role).handlers.audit_export();
    return JSON.stringify(out);
  };
  const superFile = await fileFor("super_admin");
  assertEquals(superFile.includes("billing.plan_saved") || superFile.includes("4900") || superFile.includes("margin_percent"), false, superFile);
  assertEquals(superFile.includes("business.suspended"), true);
  const ownerFile = await fileFor("zella_owner");
  assertEquals(ownerFile.includes("billing.plan_saved") && ownerFile.includes("4900"), true, ownerFile);
});

// D-80 (owner, 4 Dec 2026): the partner is a Zella Voice owner too. index.ts passes ownerRole (owner_flag.ts accessRole),
// so the partner reads plan save rows and an owner role the database doesn't count as an owner reads none (fails closed).
Deno.test("audit rows: either Zella Voice owner reads plan save rows; an owner role the database refuses reads none", () => {
  const neq = (role: string | null) => {
    const calls: unknown[][] = [];
    const q: Record<string, (...a: unknown[]) => unknown> = {};
    for (const m of ["order", "eq", "ilike", "gte", "lt", "or", "neq", "not"]) q[m] = (...a: unknown[]) => { calls.push([m, ...a]); return q; };
    applyAuditFilters(q, {}, null, role);
    return calls.filter((c) => c[0] === "neq");
  };
  assertEquals(neq(accessRole("platform_operations", true)), [], "the partner");
  assertEquals(neq(accessRole("zella_owner", true)), [], "the owner");
  assertEquals(neq(accessRole("zella_owner", false)), [["neq", "action", "billing.plan_saved"]], "owner role without the database's flag");
  assertEquals(neq(accessRole("billing_admin", false)), [["neq", "action", "billing.plan_saved"]], "another admin");
});

import { actorName, AUTOMATIC_ACTOR } from "./access.ts";
Deno.test("an automatic approval is shown as Approved automatically, never as the person who switched it on (D-356)", () => {
  const automatic = { user_id: "u1", new_data: { actor: "zella_voice_automatic_approval", actor_name: "Zella Voice automatic approval", enabled_by: "u1" } };
  assertEquals(actorName(automatic, "owner@example.test"), AUTOMATIC_ACTOR);
  assertEquals(actorName({ ...automatic, user_id: null }, null), AUTOMATIC_ACTOR);
  assertEquals(AUTOMATIC_ACTOR, "Approved automatically (Zella Voice automatic approval)");
  assertEquals(actorName({ user_id: "u1", new_data: { by: "hand" } }, "owner@example.test"), "owner@example.test");
  assertEquals(actorName({ user_id: "u1", new_data: null }, null), null);
  // the export says the same; the id column and the detail keep who is accountable
});
Deno.test("the audit export names an automatic approval, and keeps the id of who switched it on", async () => {
  const row = { id: "a1", created_at: "2026-12-22T10:00:00Z", action: "setup.saved", business_id: null, user_id: "11111111-1111-4111-8111-111111111111", entity_type: "business", entity_id: null,
    old_data: null, new_data: { actor: "zella_voice_automatic_approval", enabled_by: "11111111-1111-4111-8111-111111111111" }, ip_address: null, user_agent: null };
  // deno-lint-ignore no-explicit-any
  const q: any = new Proxy({}, { get: (_t, k) => k === "then" ? (ok: (v: unknown) => void) => ok({ data: [row], error: null }) : () => q });
  const admin = { from: () => q, auth: { admin: { getUserById: () => Promise.resolve({ data: { user: { email: "owner@example.test" } } }) } } } as unknown as SupabaseClient;
  const out = (await accessHandlers(admin, {}, "me", kit, "zella_owner").handlers.audit_export()) as { csv: string };
  assertEquals(out.csv.includes("Approved automatically (Zella Voice automatic approval)"), true);
  assertEquals(out.csv.includes("owner@example.test"), false);
  assertEquals(out.csv.includes(row.user_id), true);
});
