// cd web/supabase/functions/owner-provision-business && deno test --no-lock --allow-read=index.ts saved_steps_test.ts
// (no network; one test reads index.ts, so it needs that one read permission)
// Each setup save records its own step in businesses.setup_data.saved_steps, so the wizard can follow the journey order
// while onboarding_status stays a one way ladder in the old order.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { LadderReadError, SAVED_STEP, StepNotRecordedError, ladderBefore, mergeSetupKey, recordSavedStep, withSavedStep } from "./saved_steps.ts";

const A = "11111111-1111-4111-8111-111111111111";
const AT = "2026-12-01T12:00:00.000Z";

Deno.test("every setup save maps to its own wizard step", () => {
  assertEquals(SAVED_STEP, {
    setup_save_business: "business", setup_save_owner: "owner", setup_save_operations: "operations",
    setup_save_team: "team", setup_save_receptionist: "receptionist", setup_save_integrations: "integrations",
    setup_save_spam: "integrations", setup_save_automations: "automations", setup_save_terminology: "crm",
  });
});

// review 6167018733: the wizard's CRM step is two saves, modules then terminology. Only the second records "crm", so a
// modules save whose terminology save then fails never shows CRM as saved on reopen (the business page's own modules
// save, advance: false, records no wizard step either).
Deno.test("a modules save alone records no CRM step; the terminology save after it does", async () => {
  const mods = fakeAdmin({ setup_data: {}, updated_at: "t0" });
  assertEquals(await recordSavedStep(mods.admin as never, "setup_save_modules", { businessId: A }, { businessId: A }, AT), false);
  assertEquals(mods.writes, []);
  const terms = fakeAdmin({ setup_data: {}, updated_at: "t0" });
  assertEquals(await recordSavedStep(terms.admin as never, "setup_save_terminology", { businessId: A }, { businessId: A }, AT), true);
});

Deno.test("the step is merged in; every other key and step stays", () => {
  const before = { owner: { phone: "+15555550100" }, integrations: { calendar: "none" }, saved_steps: { business: "2026-11-30T10:00:00.000Z" } };
  assertEquals(withSavedStep(before, "integrations", AT), {
    owner: { phone: "+15555550100" }, integrations: { calendar: "none" },
    saved_steps: { business: "2026-11-30T10:00:00.000Z", integrations: AT },
  });
  assertEquals(before.saved_steps, { business: "2026-11-30T10:00:00.000Z" }, "the input is not changed");
  assertEquals(withSavedStep(null, "business", AT), { saved_steps: { business: AT } });
  assertEquals(withSavedStep({ saved_steps: "junk" }, "owner", AT), { saved_steps: { owner: AT } });
});

// a fake businesses table that answers select and a guarded update, like PostgREST
function fakeAdmin(row: { setup_data: unknown; updated_at: string }, { raceOnce = false } = {}) {
  const writes: unknown[] = [];
  let raced = !raceOnce;
  const admin = {
    from: (_t: string) => ({
      select: (_c: string) => ({ eq: (_k: string, _v: string) => ({ maybeSingle: async () => ({ data: { ...row }, error: null }) }) }),
      update: (patch: { setup_data: unknown; updated_at: string }) => ({
        eq: (_k: string, _id: string) => ({
          eq: (_k2: string, seen: string) => ({
            select: async (_c: string) => {
              if (!raced) {   // someone else wrote in between: the guard misses, nothing is written
                raced = true;
                row.setup_data = { ...(row.setup_data as object), owner: { phone: "+15555550101" } };
                row.updated_at = "2026-12-01T11:59:59.000Z";
                return { data: [], error: null };
              }
              if (seen !== row.updated_at) return { data: [], error: null };
              writes.push(patch.setup_data);
              row.setup_data = patch.setup_data;
              row.updated_at = patch.updated_at;
              return { data: [{ id: A }], error: null };
            },
          }),
        }),
      }),
    }),
  };
  return { admin, writes, row };
}

Deno.test("a save records its step with a guarded update", async () => {
  const f = fakeAdmin({ setup_data: { owner: { phone: "+15555550100" } }, updated_at: "2026-12-01T11:00:00.000Z" });
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(f.admin as any, "setup_save_integrations", { businessId: A }, {}, AT), true);
  assertEquals(f.writes, [{ owner: { phone: "+15555550100" }, saved_steps: { integrations: AT } }]);
});

Deno.test("a write in between is read again and kept, never overwritten", async () => {
  const f = fakeAdmin({ setup_data: { saved_steps: { business: AT } }, updated_at: "2026-12-01T11:00:00.000Z" }, { raceOnce: true });
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(f.admin as any, "setup_save_owner", { businessId: A }, {}, AT), true);
  assertEquals(f.row.setup_data, { saved_steps: { business: AT, owner: AT }, owner: { phone: "+15555550101" } });
});

Deno.test("the first save takes the new business's id from its answer; other actions record nothing", async () => {
  const f = fakeAdmin({ setup_data: {}, updated_at: "2026-12-01T11:00:00.000Z" });
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(f.admin as any, "setup_save_business", {}, { businessId: A }, AT), true);
  assertEquals(f.writes, [{ saved_steps: { business: AT } }]);
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(f.admin as any, "setup_finish", { businessId: A }, {}, AT), false);
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(f.admin as any, "setup_save_owner", { businessId: "not-an-id" }, {}, AT), false);
  // a spam save that wasn't stored (not set up yet) is not a saved step
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(f.admin as any, "setup_save_spam", { businessId: A }, { saved: false }, AT), false);
  assertEquals(f.writes.length, 1);
});

Deno.test("the function records the step after every successful action, before it answers", async () => {
  const index = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  const before = index.indexOf("const before = await ladderBefore(adminClient, action, fields);");
  const at = index.indexOf("const result = await trackSetup(adminClient, action, fields, handler);");
  const rec = index.indexOf("await recordSavedStep(adminClient, action, fields, result, undefined, before);");
  assertEquals(before > 0 && at > before && rec > at && rec - at < 300, true, "the ladder is read before the save, the step recorded after it");
  assertEquals(/import \{ LadderReadError, STEP_NOT_RECORDED, StepNotRecordedError, ladderBefore, mergeSetupKey, recordSavedStep \} from "\.\/saved_steps\.ts";/.test(index), true);
});

Deno.test("an older draft's first marker keeps the ladder it had before, once; later markers never change it", () => {
  assertEquals(withSavedStep({ owner: { phone: "+15555550100" } }, "owner", AT, "automation_setup"),
    { owner: { phone: "+15555550100" }, saved_steps_from: "automation_setup", saved_steps: { owner: AT } });
  const later = withSavedStep({ saved_steps_from: "automation_setup", saved_steps: { owner: AT } }, "team", AT, "testing");
  assertEquals(later, { saved_steps_from: "automation_setup", saved_steps: { owner: AT, team: AT } });
  assertEquals(withSavedStep({ saved_steps: { business: AT } }, "integrations", AT, "communications_setup"),
    { saved_steps: { business: AT, integrations: AT } }, "markers already began: no baseline is added");
  assertEquals(withSavedStep({}, "business", AT), { saved_steps: { business: AT } }, "a new draft: none");
});

function statusAdmin(row: unknown, fail = false) {
  return { from: (_t: string) => ({ select: (_c: string) => ({ eq: (_k: string, _v: string) => ({
    maybeSingle: async () => (fail ? { data: null, error: new Error("down") } : { data: row, error: null }),
  }) }) }) };
}

Deno.test("the ladder before a save is read only for a setup save of a draft with no marker yet", async () => {
  // deno-lint-ignore no-explicit-any
  const read = (row: unknown, action = "setup_save_owner", fields: Record<string, unknown> = { businessId: A }, fail = false) => ladderBefore(statusAdmin(row, fail) as any, action, fields);
  assertEquals(await read({ onboarding_status: "automation_setup", setup_data: {} }), "automation_setup");
  assertEquals(await read({ onboarding_status: "automation_setup", setup_data: { saved_steps: { owner: AT } } }), null);
  assertEquals(await read({ onboarding_status: "automation_setup", setup_data: { saved_steps_from: "ai_setup" } }), null);
  assertEquals(await read({ onboarding_status: "automation_setup", setup_data: {} }, "setup_finish"), null, "not a step save");
  assertEquals(await read({ onboarding_status: "automation_setup", setup_data: {} }, "setup_save_business", {}), null, "a new business");
  assertEquals(await read(null), null, "no such business: the save itself refuses it");
});

Deno.test("a failed ladder read is not a new draft: the save stops before it runs, with a plain error", async () => {
  // a read error or a thrown read would otherwise write the first marker without saved_steps_from, and an older
  // draft's saved receptionist step would read as not done
  // deno-lint-ignore no-explicit-any
  const err: Error = await assertRejects(() => ladderBefore(statusAdmin(null, true) as any, "setup_save_owner", { businessId: A }), LadderReadError);
  assertEquals(err.message, "The setup couldn't be read, so nothing was saved. Try again.");
  const throwing = { from: () => { throw new Error("socket closed"); } };
  // deno-lint-ignore no-explicit-any
  await assertRejects(() => ladderBefore(throwing as any, "setup_save_owner", { businessId: A }), LadderReadError);
  // the function answers it as a refusal before the handler runs (no step recorded, nothing saved)
  const index = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(/if \(error instanceof LadderReadError\) return respond\(\{ error: error\.message, code: "setup_read_failed" \}, 503\);/.test(index), true);
  assertEquals(/import \{ LadderReadError, STEP_NOT_RECORDED, StepNotRecordedError, ladderBefore, mergeSetupKey, recordSavedStep \} from "\.\/saved_steps\.ts";/.test(index), true);
});

Deno.test("recording the first marker of an older draft writes its baseline", async () => {
  const f = fakeAdmin({ setup_data: { owner: { phone: "+15555550100" } }, updated_at: "2026-12-01T11:00:00.000Z" });
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(f.admin as any, "setup_save_owner", { businessId: A }, {}, AT, "automation_setup"), true);
  assertEquals(f.writes, [{ owner: { phone: "+15555550100" }, saved_steps_from: "automation_setup", saved_steps: { owner: AT } }]);
});

// PR #167 (owner decision): "Saved" is real. A step whose marker couldn't be written is not reported as saved, and no
// setup_data writer replaces the whole column from an earlier read (which could erase a marker written meanwhile).
function busyAdmin() {   // every guarded update misses: someone else keeps writing the row
  const writes: unknown[] = [];
  let n = 0;
  const admin = {
    from: (_t: string) => ({
      select: (_c: string) => ({ eq: () => ({ maybeSingle: async () => ({ data: { setup_data: {}, updated_at: `t${n}` }, error: null }) }) }),
      update: (patch: unknown) => ({ eq: () => ({ eq: () => ({ select: async () => { n++; writes.push(patch); return { data: [], error: null }; } }) }) }),
    }),
  };
  return { admin, writes };
}
const downAdmin = { from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: null, error: new Error("down") }) }) }) }) };

Deno.test("a step marker that can't be written fails the save, with a plain error", async () => {
  // deno-lint-ignore no-explicit-any
  const busy: Error = await assertRejects(() => recordSavedStep(busyAdmin().admin as any, "setup_save_owner", { businessId: A }, {}, AT), StepNotRecordedError);
  assertEquals(busy.message, "This step's changes went through, but it couldn't be marked as saved. Save again to finish.");
  // deno-lint-ignore no-explicit-any
  await assertRejects(() => recordSavedStep(downAdmin as any, "setup_save_team", { businessId: A }, {}, AT), StepNotRecordedError);
  // a save that has no step still records nothing and fails nothing
  // deno-lint-ignore no-explicit-any
  assertEquals(await recordSavedStep(downAdmin as any, "setup_finish", { businessId: A }, {}, AT), false);
});

Deno.test("a setup_data key is merged with a guarded update: a marker written in between is kept", async () => {
  const f = fakeAdmin({ setup_data: { saved_steps: { business: AT } }, updated_at: "2026-12-01T11:00:00.000Z" }, { raceOnce: true });
  // deno-lint-ignore no-explicit-any
  await mergeSetupKey(f.admin as any, A, "integrations", { calendar: "google" });
  assertEquals(f.row.setup_data, { saved_steps: { business: AT }, owner: { phone: "+15555550101" }, integrations: { calendar: "google" } });
  // deno-lint-ignore no-explicit-any
  await assertRejects(() => mergeSetupKey(busyAdmin().admin as any, A, "owner", { phone: "+15555550100" }));
  // deno-lint-ignore no-explicit-any
  await assertRejects(() => mergeSetupKey(downAdmin as any, A, "owner", { phone: "+15555550100" }));
});

Deno.test("the function merges setup_data only through the guarded merge, and a step not marked is answered as a failure after its audit", async () => {
  const index = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(/update\(\{ setup_data: setupData/.test(index), false, "no whole-column setup_data write from an earlier read");
  assertEquals(/async function mergeSetupData\([^)]*\) \{\n  await mergeSetupKey\(admin, businessId, key, value\);\n\}/.test(index), true);
  const rec = index.indexOf("catch (e) { if (!(e instanceof StepNotRecordedError)) throw e; marked = false; }");
  const audit = index.indexOf("const recorded = await writeAudit(adminClient, requestContext(req, user.id), entry);");
  const answer = index.indexOf('if (!marked) return respond({ error: STEP_NOT_RECORDED, code: "step_not_recorded" }, 503);');
  assertEquals(rec > 0 && audit > rec && answer > audit, true, "the step is marked, the action audited, then a missing marker answered as a failure");
});

