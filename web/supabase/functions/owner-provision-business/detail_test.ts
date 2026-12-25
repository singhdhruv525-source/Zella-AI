import { accessRole } from "./owner_flag.ts";
import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DETAIL_PERMISSIONS, adminPermissions, businessDetail, type DetailDeps, alertsView } from "./detail.ts";
import { PERMISSIONS, PERMISSION_CATALOG, RESTRICTED_ROLES, settingsHandlers } from "./settings.ts";

// A stand in for the server's database client: each table answers with its fixture rows, and every query is recorded.
type Rows = Record<string, unknown[]>;
function fakeAdmin(rows: Rows, failing: string[] = [], rpcs: Record<string, unknown> = {}) {
  const queries: { table: string; select?: string; filters: unknown[][] }[] = [];
  const looked: string[] = [];
  const called: string[] = [];
  const inserts: { table: string; row: unknown }[] = [];
  const client = {
    auth: { admin: { getUserById: (id: string) => {
      looked.push(id);
      return Promise.resolve({ data: { user: { id, email: `${id}@people.test`, last_sign_in_at: "2026-11-15T10:00:00Z", factors: id === "u1" ? [{ status: "verified" }] : [] } } });
    } } },
    rpc: (name: string) => {
      called.push(name);
      if (failing.includes(name)) return Promise.resolve({ data: null, error: { code: "PGRST202", message: "missing" } });
      return Promise.resolve({ data: rpcs[name] ?? { from: name }, error: null });
    },
    from(table: string) {
      const q = { table, select: undefined as string | undefined, filters: [] as unknown[][] };
      queries.push(q);
      const result = failing.includes(table)
        ? { data: null, error: { message: "unavailable" }, count: null }
        : { data: rows[table] ?? [], error: null, count: (rows[table] ?? []).length };
      const chain: Record<string, unknown> = {
        select: (cols: string) => ((q.select = cols), chain),
        maybeSingle: () => Promise.resolve({ ...result, data: (result.data ?? [])[0] ?? null }),
        // an outcome filter narrows the rows (the delivery counts are read per outcome)
        // a status filter and a limit narrow them too (the numbers read, CodeAnt on #832), and a location (eq or is null)
        then: (resolve: (v: unknown) => unknown) => {
          const outcome = q.filters.find((f) => f[0] === "eq" && f[1] === "outcome")?.[2];
          const status = q.filters.find((f) => f[0] === "eq" && f[1] === "status")?.[2];
          const limit = q.filters.find((f) => f[0] === "limit")?.[1] as number | undefined;
          const loc = q.filters.find((f) => (f[0] === "eq" || f[0] === "is") && f[1] === "location_id");
          if ((outcome === undefined && status === undefined && limit === undefined && !loc) || !result.data) return resolve(result);
          let kept = (result.data as { outcome?: unknown; status?: unknown; location_id?: unknown }[]).filter((r) =>
            (outcome === undefined || r.outcome === outcome) && (status === undefined || r.status === status) &&
            (!loc || (r.location_id ?? null) === loc[2]));
          if (limit !== undefined) kept = kept.slice(0, limit);
          return resolve({ ...result, data: kept, count: outcome === undefined && status === undefined ? result.count : kept.length });
        },
      };
      for (const f of ["eq", "in", "order", "limit", "is", "neq", "gte", "not"]) chain[f] = (...args: unknown[]) => (q.filters.push([f, ...args]), chain);
      chain.insert = (row: unknown) => { inserts.push({ table, row }); return Promise.resolve({ error: failing.includes(`insert:${table}`) ? { message: "insert failed" } : null }); };
      return chain;
    },
  };
  return { client: client as unknown as SupabaseClient, queries, looked, called, inserts };
}

const BIZ = "3e000000-0000-0000-0000-00000000b000";
const deps: DetailDeps = {
  loadSetup: () => Promise.resolve({ business: { id: BIZ, industry_id: "ind", timezone: "America/New_York" }, modules: [], automations: [],
    receptionist: { agentId: "ag1", escalationRules: { transfer_to: { phone: "+15550100101" }, fallback_number: "+15550100102" } } }),
};
const ROWS: Rows = {
  industries: [{ id: "ind", name: "Dental" }],
  business_invitations: [
    { id: "i2", role: "staff", email: "s@people.test", created_at: "2026-11-15" },
    { id: "i1", role: "owner", email: "o@people.test", created_at: "2026-11-01" },
  ],
  business_members: [{ user_id: "u1", role: "owner", status: "active" }],
  integrations: [{ id: "g1", provider: "telnyx", account_email: "ada@example.com", error_message: "Number +15550100123 refused for ada@example.com" }],
  calls: [{ id: "c1", from_number: "+15550100123", to_number: "+15550100100" }, { id: "c2", from_number: null, to_number: "" }],
  audit_logs: [{ id: "a1", action: "business.suspended", user_id: "u9" }],
  support_tickets: [],
  profiles: [{ id: "u1", first_name: "Ola", last_name: "Test" }],
};

Deno.test("business_detail: without audit.view, no activity is read and no actor is looked up", async () => {
  const { client, queries, looked } = fakeAdmin(ROWS);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(out.activity, []);
  assertFalse(out.activityAllowed);
  assertFalse(queries.some((q) => q.table === "audit_logs"), "audit_logs must not be read");
  assertFalse(looked.includes("u9"), "the actor of a log row must not be resolved");
  assertEquals(out.permissions, ["businesses.view"]);
});

// CodeAnt on #1021: a ticket's subject is the business's own words, which Support shows only with support.manage
Deno.test("business_detail: a ticket's subject is read and returned only with support.manage", async () => {
  const rows = { ...ROWS, support_tickets: [{ id: "t1", status: "open", priority: "normal", category: "other", created_at: "2026-12-25" }] };
  for (const [perms, shown] of [[["businesses.view"], false], [["businesses.view", "audit.view"], false], [["businesses.view", "support.manage"], true]] as const) {
    const { client, queries } = fakeAdmin(rows);
    const out = await businessDetail(client, BIZ, new Set(perms), deps);
    const read = queries.find((q) => q.table === "support_tickets")?.select ?? "";
    assertEquals(/\bsubject\b/.test(read), shown, `the subject column with ${perms.join(" and ")}: ${read}`);
    assertEquals(out.ticketSubjectsShown, shown);
    assertEquals((out.tickets as unknown[]).length, 1, "the ticket still counts");
    for (const col of ["id", "status", "priority", "category", "created_at"]) assert(read.includes(col), `${col} is still read`);
  }
});

Deno.test("business_detail: with audit.view, activity and actors are returned", async () => {
  const { client } = fakeAdmin(ROWS);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view", "audit.view"]), deps);
  assert(out.activityAllowed);
  assertEquals(out.activity.map((a: { actor: string }) => a.actor), ["u9@people.test"]);
});

Deno.test("business_detail: no full phone number or connection email anywhere in the response", async () => {
  const { client, queries } = fakeAdmin(ROWS);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view", "audit.view"]), deps);
  const text = JSON.stringify({ calls: out.calls, integrations: out.integrations });
  assertFalse(/\+?\d{7,}/.test(text), text);
  assertFalse(text.includes("ada@example.com"), text);
  assertEquals(out.calls, []);   // UI-10 part b: the Calls tab reads zella_admin_calls
  assertEquals(out.integrations[0].account_email, "a…@example.com");
  assertEquals(out.integrations[0].error_message, "Number …0123 refused for a…@example.com");
  // The member's own phone is no longer read at all.
  assertFalse(queries.find((q) => q.table === "profiles")?.select?.includes("phone"));
});

Deno.test("business_detail: invitations carry their role, the owner's first", async () => {
  const { client, queries } = fakeAdmin(ROWS);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view"]), deps);
  assert(queries.find((q) => q.table === "business_invitations")?.select?.includes("role"));
  assertEquals(out.invitations.map((i: { id: string }) => i.id), ["i1", "i2"]);
});

Deno.test("business_detail: a failed read refuses instead of returning part of the page", async () => {
  const { client } = fakeAdmin(ROWS, ["calls"]);
  let threw = false;
  try { await businessDetail(client, BIZ, new Set(["businesses.view"]), deps); } catch { threw = true; }
  assert(threw);
});

// A server without industries.identity (sql/zella_industry_identity.sql not applied, or rolled back): the page still
// loads, with the industry's name and no identity; any other failure still refuses (CodeRabbit, PR 164).
function withoutIdentityColumn(base: SupabaseClient, error = { code: "42703", message: "column industries.identity does not exist" }) {
  return {
    ...base,
    from(table: string) {
      const chain = base.from(table) as unknown as Record<string, (...a: unknown[]) => unknown>;
      if (table !== "industries") return chain;
      const select = chain.select;
      chain.select = (cols: unknown) => {
        if (!String(cols).includes("identity")) return select(cols);
        const missing: Record<string, unknown> = { maybeSingle: () => Promise.resolve({ data: null, error }) };
        missing.eq = () => missing;
        return missing;
      };
      return chain;
    },
  } as unknown as SupabaseClient;
}

Deno.test("business_detail: without the identity column the page loads with the industry name and no identity", async () => {
  const { client } = fakeAdmin(ROWS);
  const out = await businessDetail(withoutIdentityColumn(client), BIZ, new Set(["businesses.view"]), deps);
  assertEquals(out.industryName, "Dental");
  assertEquals(out.industryIdentity, null);
});

Deno.test("business_detail: any other failed industry read still refuses", async () => {
  const { client } = fakeAdmin(ROWS);
  let threw = false;
  try { await businessDetail(withoutIdentityColumn(client, { code: "57014", message: "canceling statement due to statement timeout" }), BIZ, new Set(["businesses.view"]), deps); } catch { threw = true; }
  assert(threw);
});

// The permission set must be the one the web app is told (me_admin) and the one index.ts applies to each action.
const ROLES = ["zella_owner", "super_admin", ...RESTRICTED_ROLES, "not_a_role"];
const GRANTS: Record<string, string[]> = {
  platform_operations: ["businesses.view", "businesses.manage", "audit.view"],
  read_only_admin: ["businesses.view"],
  billing_admin: ["billing.view", "billing.manage"],
  support_admin: [],
  security_admin: ["security.view"],
};
const grantRows = (role: string) => (GRANTS[role] ?? []).map((permission) => ({ role, permission }));

// index.ts's rule for one action, restated: owner everything, super admin all but admins and roles, restricted roles
// their grants, anyone else nothing.
const dispatcherAllows = (role: string, permission: string) =>
  role === "zella_owner" || (role === "super_admin" && !["admins.manage", "roles.manage"].includes(permission)) ||
  (RESTRICTED_ROLES.includes(role) && (GRANTS[role] ?? []).includes(permission));

Deno.test("adminPermissions: same answer as the dispatcher for every action and role", async () => {
  // index.ts starts the server when it is imported; here it must not. Its own lookup gives each action's permission.
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { permissionFor } = await import("./index.ts");
  const actions = [...Object.keys(PERMISSIONS), ...Object.keys(DETAIL_PERMISSIONS)];
  for (const role of ROLES) {
    const can = await adminPermissions(fakeAdmin({ platform_role_permissions: grantRows(role) }).client, role);
    for (const action of actions) {
      const permission = permissionFor(action);
      if (action === "me_admin") continue;   // every admin may read their own role
      // the self service actions ("self") are for every active admin, checked apart from the permission set
      if (permission === undefined || permission === "self") continue;
      assertEquals(can.has(permission), dispatcherAllows(role, permission), `${role} ${action} (${permission})`);
    }
  }
});

Deno.test("adminPermissions: same list as me_admin gives the web app", async () => {
  const kit = { text: String, bool: Boolean, obj: (v: unknown) => (v ?? {}) as Record<string, unknown>, requireId: String, validTimezone: () => true, InputError: Error, EMAIL_RE: /@/, UUID_RE: /./ };
  for (const role of ROLES.filter((r) => r !== "not_a_role")) {
    const { client } = fakeAdmin({ platform_role_permissions: grantRows(role) });
    // index.ts passes the database's owner flag (owner_flag.ts); here the owner role is the owner
    const me = await settingsHandlers(client, {}, { userId: "u", role, platformOwner: role === "zella_owner", aal: "aal2", mfa: true }, kit as never).handlers.me_admin() as { permissions: string[] };
    const can = await adminPermissions(client, role);
    assertEquals([...can].sort(), [...me.permissions].sort(), role);
  }
});

Deno.test("the partner (D-80): me_admin and the dispatcher give the owner's permissions, whatever the partner's role", async () => {
  const kit = { text: String, bool: Boolean, obj: (v: unknown) => (v ?? {}) as Record<string, unknown>, requireId: String, validTimezone: () => true, InputError: Error, EMAIL_RE: /@/, UUID_RE: /./ };
  for (const role of RESTRICTED_ROLES) {
    const { client } = fakeAdmin({ platform_role_permissions: grantRows(role) });
    const me = await settingsHandlers(client, {}, { userId: "u", role, platformOwner: true, aal: "aal2", mfa: true }, kit as never).handlers.me_admin() as { permissions: string[]; platform_owner: boolean; role: string };
    const owner = await adminPermissions(client, accessRole(role, true) ?? "");
    const ownerRole = await adminPermissions(fakeAdmin({}).client, "zella_owner");
    assertEquals([...me.permissions].sort(), [...owner].sort(), role);
    assertEquals([...owner].sort(), [...ownerRole].sort(), role);
    assertEquals([me.platform_owner, me.role], [true, role]);   // the flag says owner; the role stays what it is
    assertEquals((me as unknown as { roleLabel: string }).roleLabel, "Zella Voice owner", role);   // and it reads as an owner
    // and an admin of the same role who isn't an owner keeps only the role's grants
    const other = await settingsHandlers(client, {}, { userId: "v", role, platformOwner: false, aal: "aal2", mfa: true }, kit as never).handlers.me_admin() as { permissions: string[]; platform_owner: boolean };
    assertEquals([[...other.permissions].sort(), other.platform_owner], [[...(GRANTS[role] ?? [])].sort(), false], role);
  }
});

Deno.test("adminPermissions: a failed lookup grants nothing", async () => {
  const can = await adminPermissions(fakeAdmin({}, ["platform_role_permissions"]).client, "platform_operations");
  assertEquals(can.size, 0);
  assertEquals((await adminPermissions(fakeAdmin({}).client, "anon")).size, 0);
  assert(PERMISSION_CATALOG.length > 10);
});

// ---- payload v2 (BIZ-11, BIZ-12 phase 1, UI-06, UI-07, UI-08, COM-03, BIZ-30) ----
import { currentPeriod, planView, routingFrom, usageSummary } from "./detail.ts";

const V2_ROWS: Rows = {
  ...ROWS,
  business_plans: [{ id: "p2", version: 2, tier: "base", price_cents: 9900, setup_fee_cents: 500, overage_cents_per_minute: 20, estimate: { cost: 1 }, minutes: 300 }],
  billing_periods: [{ id: "per1", period_start: "2026-11-01T00:00:00Z", period_end: "2099-12-01T00:00:00Z", is_trial: false }],
  allowance_buckets: [
    { resource: "minutes", kind: "plan", granted: 300, used: 120 },
    { resource: "minutes", kind: "pack", granted: 100, used: 0, expires_at: "2026-12-01" },
    { resource: "minutes", kind: "rollover", granted: 20, used: 20 },
    { resource: "texts", kind: "plan", granted: 500, used: 10 },
    { resource: "texts", kind: "buffer", granted: 25, used: 5 },
  ],
  business_phone_numbers: [{ id: "n1", e164: "+15550100100", status: "active" }],
  platform_alerts: [{ id: "al1", status: "open" }],
  assistant_deliveries: [{ id: 1, outcome: "not_ready", problems: ["no hours"] }, { id: 2, outcome: "served" }],
  activation_tests: [{ ok: false, detail: {}, created_at: "2026-11-10" }],
};

Deno.test("payload v2: prices only with billing.view; activation and sign in facts only with businesses.manage", async () => {
  const view = await businessDetail(fakeAdmin(V2_ROWS).client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(Object.keys(view.plan.plan).some((k) => /price|fee|overage|estimate/.test(k)), false);
  assertEquals(view.plan.plan.minutes, 300);
  assertEquals(view.activation.available, false);
  assertEquals("last_sign_in_at" in view.members[0], false);
  assertEquals("two_step" in view.members[0], false);
  assertFalse(view.signInFactsAllowed);

  const full = await businessDetail(fakeAdmin(V2_ROWS).client, BIZ, new Set(["businesses.view", "businesses.manage", "billing.view", "audit.view"]), deps);
  assertEquals(full.plan.plan.price_cents, 9900);
  assert(full.activation.available);
  assertEquals(full.activation.lastTest?.ok, false);
  assertEquals(full.members[0].two_step, true);
  assertEquals(full.members[0].last_sign_in_at, "2026-11-15T10:00:00Z");
  assertEquals(full.activityCount, 1);
});

Deno.test("payload v2: usage from the current period's balances, nothing written, no billing overview", async () => {
  const { client, called, queries } = fakeAdmin(V2_ROWS);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(out.usage.totals.minutes, { granted: 420, used: 140, remaining: 280, reserve: 0, reserveRemaining: 0 });
  assertEquals([out.usage.totals.texts.remaining, out.usage.totals.texts.reserveRemaining], [490, 20]);
  assertFalse(called.some((n) => /billing_overview|open_period/.test(n)), called.join());
  assert(queries.find((q) => q.table === "allowance_buckets")?.filters.some((f) => f[0] === "eq" && f[1] === "period_id" && f[2] === "per1"));
});

Deno.test("payload v2: numbers, open alerts, routing and deliveries without caller data", async () => {
  const out = await businessDetail(fakeAdmin(V2_ROWS).client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(out.numbers.rows.length, 1);
  assert(out.connections.available);
  assertEquals(out.alerts.count, 1);
  assertEquals(out.routing.transfer_number, "+15550100101");
  assertEquals(out.routing.fallback_number, "+15550100102");
  assertEquals(out.deliveries.counts, { not_ready: 1, unknown_number: 0 });
  assertFalse(JSON.stringify(out.deliveries).includes("provider_call_id"));
});

Deno.test("payload v2: a missing table or function marks only its card unavailable", async () => {
  const out = await businessDetail(fakeAdmin(V2_ROWS, ["business_plans", "zella_business_readiness", "billing_periods", "zella_business_connections"]).client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(out.connections.available, false);
  assertEquals(out.plan.available, false);
  assertEquals(out.readiness.available, false);
  assertEquals(out.usage.available, false);
  assert(out.numbers.available);
});

Deno.test("pure parts: plan prices, current period, usage totals", () => {
  assertEquals(planView({ tier: "pro", price_cents: 1, setup_fee_cents: 2 }, false), { tier: "pro" });
  assertEquals(planView(null, true), null);
  const now = new Date("2026-11-16T00:00:00Z");
  assertEquals(currentPeriod([{ id: "old", period_start: "2026-10-01", period_end: "2026-11-01" }], now), null);
  assertEquals(currentPeriod([{ id: "a", period_start: "2026-11-01", period_end: "2026-12-01" }], now)?.id, "a");
  assertEquals(usageSummary([]), {});
});

// The same output as zella_admin_routing_get on the same rules (fixtures checked against the function on the
// isolated database, as an admin with businesses.view): see tests/admin_detail/run.sh.
Deno.test("routingFrom: defaults and fallbacks as zella_admin_routing_get", () => {
  const base = { timezone: "America/New_York", hasAgent: true, hasHours: false, onCall: null };
  assertEquals(routingFrom({}, base), {
    has_agent: true, timezone: "America/New_York", transfer_enabled: true, transfer_number: null, fallback_number: null,
    transfer_route: "primary", transfer_open_hours_only: true, on_call: null, has_hours: false,
  });
  const r = routingFrom({ transfer_enabled: false, transfer_number: "", transfer_to: { phone: "+1555" }, transfer_route: "on_call", transfer_open_hours_only: "false" }, base);
  assertEquals([r.transfer_enabled, r.transfer_number, r.transfer_route, r.transfer_open_hours_only], [false, "+1555", "on_call", false]);
});

Deno.test("business_detail: no caller numbers at all, calls is [] and the count stays (UI-10 b, BIZ-22 c)", async () => {
  const { client, queries } = fakeAdmin(ROWS);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view", "audit.view", "businesses.manage"]), deps);
  assertEquals(out.calls, []);
  assertEquals(typeof out.callCount, "number");
  const text = JSON.stringify(out);
  assertFalse(/from_number|to_number/.test(text), "no call number fields anywhere");
  assertFalse(queries.some((q) => q.table === "calls" && q.select?.includes("from_number")), "calls numbers are not read");
});

// D-72 (owner, 4 Dec 2026): the Activity tab leaves out plan save rows unless the viewer is a Zella Voice owner.
Deno.test("business_detail: plan save rows are read only for a Zella Voice owner; any other role, or none, leaves them out", async () => {
  const neq = (qs: { table: string; select?: string; filters: unknown[][] }[]) =>
    qs.filter((q) => q.table === "audit_logs" && q.select?.includes("old_data")).flatMap((q) => q.filters).filter((f) => f[0] === "neq" && f[1] === "action");   // the Activity list
  const all = new Set(["businesses.view", "audit.view", "billing.view"]);
  const owner = fakeAdmin(ROWS);
  await businessDetail(owner.client, BIZ, all, { ...deps, viewerRole: "zella_owner" });
  assertEquals(neq(owner.queries), []);
  for (const viewerRole of ["super_admin", "billing_admin", "read_only_admin", undefined]) {
    const other = fakeAdmin(ROWS);
    await businessDetail(other.client, BIZ, all, { ...deps, viewerRole });
    assertEquals(neq(other.queries), [["neq", "action", "billing.plan_saved"]], `role ${viewerRole}`);
    // the Activity total leaves them out too, so "The newest 30 of N" never counts rows this viewer can't see (CodeAnt)
    const count = other.queries.filter((q) => q.table === "audit_logs" && q.select === "id" && !q.filters.some((f) => f[0] === "eq" && f[1] === "action"));
    assertEquals(count.length, 1, "one Activity count query");
    assert(count[0].filters.some((f) => f[0] === "neq" && f[1] === "action" && f[2] === "billing.plan_saved"), `count for role ${viewerRole}`);
  }
  const ownerCount = owner.queries.filter((q) => q.table === "audit_logs" && q.select === "id" && !q.filters.some((f) => f[0] === "eq" && f[1] === "action"));
  assertEquals(ownerCount.length, 1);
  assertFalse(ownerCount[0].filters.some((f) => f[0] === "neq"), "a Zella Voice owner's total counts every row");
});

// A failed opening hours read is unknown (null), never "no hours saved" (false): the page only warns about missing
// hours on a real false (UX-1, CodeAnt on #804).
Deno.test("business_detail: a failed business_hours read gives routing.has_hours null, not false", async () => {
  const { client } = fakeAdmin(ROWS, ["business_hours"]);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view", "audit.view", "businesses.manage"]), deps);
  assertEquals((out as Record<string, any>).routing?.has_hours, null);
});
Deno.test("routingFrom: an unknown hasHours stays null", () => {
  const r = routingFrom({}, { timezone: null, hasAgent: false, hasHours: null, onCall: null });
  assertEquals(r.has_hours, null);
});
// A failed activation_tests read is unknown, never "no test yet": lastTestAvailable says which (CodeAnt on #804).
Deno.test("business_detail: lastTestAvailable is false when the last test call couldn't be read, true when it could", async () => {
  const can = new Set(["businesses.view", "businesses.manage", "billing.view", "audit.view"]);
  const failed = await businessDetail(fakeAdmin(V2_ROWS, ["activation_tests"]).client, BIZ, can, deps);
  assertEquals((failed as Record<string, any>).activation.lastTest, null);
  assertEquals((failed as Record<string, any>).activation.lastTestAvailable, false);
  const ok = await businessDetail(fakeAdmin(V2_ROWS).client, BIZ, can, deps);
  assertEquals((ok as Record<string, any>).activation.lastTestAvailable, true);
});
// The alerts count says whether the database counted it (exact) or it fell back to the rows sent (capped at the limit).
Deno.test("business_detail: alerts.countExact is true when the database counted, false on the rows fallback", async () => {
  const can = new Set(["businesses.view", "businesses.manage", "billing.view", "audit.view"]);
  const out = await businessDetail(fakeAdmin(V2_ROWS).client, BIZ, can, deps);
  const alerts = (out as Record<string, any>).alerts;
  assertEquals(alerts.countExact, true);
  assertEquals(alertsView([{ id: "a" }], null).countExact, false);
  assertEquals(alertsView([{ id: "a" }], null).count, 1);
  assertEquals(alertsView([{ id: "a" }], 7), { rows: [{ id: "a" }], count: 7, countExact: true });
});

// CodeAnt on #829: a number that belongs to another location is not the business's own (main) number
Deno.test("business_detail: each number says whether it is the main location's", async () => {
  const rows: Rows = { ...V2_ROWS, business_phone_numbers: [
    { id: "n1", e164: "+15550100100", status: "active", location_id: "loc-b" },
    { id: "n2", e164: "+15550100111", status: "active", location_id: "loc-main" },
    { id: "n3", e164: "+15550100122", status: "pending", location_id: null },
  ], locations: [{ id: "loc-main" }] };
  const { client, queries } = fakeAdmin(rows);
  const out = await businessDetail(client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(out.numbers.rows.map((r: Record<string, unknown>) => [r.id, r.main]), [["n1", false], ["n2", true], ["n3", true]]);
  assert(queries.find((q) => q.table === "business_phone_numbers")?.select?.includes("location_id"));
  const loc = queries.find((q) => q.table === "locations");
  assert(loc?.filters.some((f) => f[0] === "eq" && f[1] === "is_main" && f[2] === true));
  // without the main location read, every number counts as before
  const blind = await businessDetail(fakeAdmin(rows, ["locations"]).client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(blind.numbers.rows.map((r: Record<string, unknown>) => r.main), [true, true, true]);
});

// CodeAnt on #832: the numbers read is capped, so an older active number past the cap is still read (the setup panel
// would otherwise offer to buy another one)
Deno.test("business_detail: an active number older than the newest 20 is still there", async () => {
  const many = Array.from({ length: 25 }, (_, i) => ({ id: `n${i}`, e164: `+155501001${String(i).padStart(2, "0")}`,
    status: i === 24 ? "active" : "pending", location_id: null, created_at: `2026-12-${String(25 - i).padStart(2, "0")}T00:00:00Z` }));
  const out = await businessDetail(fakeAdmin({ ...V2_ROWS, business_phone_numbers: many }).client, BIZ, new Set(["businesses.view"]), deps);
  const rows = out.numbers.rows as Record<string, unknown>[];
  assert(rows.some((r) => r.id === "n24" && r.status === "active" && r.main === true), "the active number is read");
  assertEquals(new Set(rows.map((r) => r.id)).size, rows.length);
});

// CodeAnt 4921443128: the extra active read is capped too, so with more than 20 newer active numbers at other locations an
// older active main number was left out and setup offered to buy another. Whether the business has its own active number
// doesn't depend on any cap: the main location's active number is read on its own.
Deno.test("business_detail: an older active main number is there behind 21 newer active numbers at other locations", async () => {
  const day = (i: number) => `2026-12-${String(28 - Math.floor(i / 2)).padStart(2, "0")}T${String(i % 24).padStart(2, "0")}:00:00Z`;
  const others = Array.from({ length: 25 }, (_, i) => ({ id: `o${i}`, e164: `+1555010${String(2000 + i)}`, status: "active", location_id: "loc-b", created_at: day(i) }));
  for (const [main, loc] of [["m-main", "loc-main"], ["m-null", null]] as const) {
    const rows: Rows = { ...V2_ROWS, locations: [{ id: "loc-main" }],
      business_phone_numbers: [...others, { id: main, e164: "+15550109999", status: "active", location_id: loc, created_at: "2026-01-01T00:00:00Z" }] };
    const out = await businessDetail(fakeAdmin(rows).client, BIZ, new Set(["businesses.view"]), deps);
    const got = out.numbers.rows as Record<string, unknown>[];
    assert(got.some((r) => r.id === main && r.status === "active" && r.main === true), `${main}: the main active number is read`);
    assertEquals(new Set(got.map((r) => r.id)).size, got.length);
  }
});

// CodeAnt on #837 (detail.ts ~669): past the cap the list carries more than the newest 20 (older active numbers and the
// main one), so the rows read past the cap say so (older: true) and the list says it was capped; the page then counts
// them apart and never calls the whole list "the newest 20"
Deno.test("business_detail: rows read past the cap are marked, and the list says it was capped", async () => {
  const many = Array.from({ length: 25 }, (_, i) => ({ id: `n${i}`, e164: `+155501001${String(i).padStart(2, "0")}`,
    status: i === 24 ? "active" : "pending", location_id: null, created_at: `2026-12-${String(25 - i).padStart(2, "0")}T00:00:00Z` }));
  const out = await businessDetail(fakeAdmin({ ...V2_ROWS, business_phone_numbers: many }).client, BIZ, new Set(["businesses.view"]), deps);
  const rows = out.numbers.rows as Record<string, unknown>[];
  assertEquals(out.numbers.capped, true);
  assertEquals(rows.filter((r) => !r.older).length, 20);
  assertEquals(rows.filter((r) => r.older).map((r) => r.id), ["n24"]);
  const few = await businessDetail(fakeAdmin({ ...V2_ROWS, business_phone_numbers: many.slice(0, 3) }).client, BIZ, new Set(["businesses.view"]), deps);
  assertEquals(few.numbers.capped, false);
  assertFalse((few.numbers.rows as Record<string, unknown>[]).some((r) => r.older));
});
