// deno test --no-lock web/supabase/functions/owner-provision-business/saved_steps_test.ts   (no network)
// Each setup save records its own step in businesses.setup_data.saved_steps, so the wizard can follow the journey order
// while onboarding_status stays a one way ladder in the old order.
import { assertEquals } from "jsr:@std/assert@1";
import { SAVED_STEP, recordSavedStep, withSavedStep } from "./saved_steps.ts";

const A = "11111111-1111-4111-8111-111111111111";
const AT = "2026-12-01T12:00:00.000Z";

Deno.test("every setup save maps to its own wizard step", () => {
  assertEquals(SAVED_STEP, {
    setup_save_business: "business", setup_save_owner: "owner", setup_save_operations: "operations",
    setup_save_team: "team", setup_save_receptionist: "receptionist", setup_save_integrations: "integrations",
    setup_save_spam: "integrations", setup_save_automations: "automations", setup_save_modules: "crm",
    setup_save_terminology: "crm",
  });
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
  const at = index.indexOf("const result = await trackSetup(adminClient, action, fields, handler);");
  const rec = index.indexOf("await recordSavedStep(adminClient, action, fields, result);");
  assertEquals(at > 0 && rec > at && rec - at < 300, true);
  assertEquals(/import \{ recordSavedStep \} from "\.\/saved_steps\.ts";/.test(index), true);
});
