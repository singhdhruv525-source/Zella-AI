// finish_check.ts: the database's list of what blocks finishing, read strictly and said in words (sql/zella_setup_finish_check.sql).
import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { FINISH_CHECK_PERMISSIONS, FINISH_WORDS, finishCheck, readFinishCheck } from "./finish_check.ts";
import { permissionFor } from "./index.ts";
import type { SupabaseClient } from "@supabase/supabase-js";

Deno.test("the list is read in order, each blocker in words with the step that fixes it", () => {
  const r = readFinishCheck({ ready: false, problems: [{ code: "OWNER_MISSING", step: "owner" }, { code: "OWNER_INVITE_EXPIRED", step: null },
    { code: "FALLBACK_NOT_SAVED", step: "integrations" }, { code: "SOMETHING_NEW", step: "nowhere" }] });
  assertEquals(r, { available: true, ready: false, problems: [
    { code: "OWNER_MISSING", step: "owner", text: "Add the owner." },
    { code: "OWNER_INVITE_EXPIRED", step: null, text: "The owner's invitation link has expired. Choose Resend invitation on the business page." },
    { code: "FALLBACK_NOT_SAVED", step: "integrations", text: "Save the fallback number, a different line from the one that forwards to Zella Voice." },
    { code: "SOMETHING_NEW", step: null, text: "Something required isn't saved yet." }] });
  assertEquals(readFinishCheck({ ready: true, problems: [] }), { available: true, ready: true, problems: [] });
});

Deno.test("an answer that isn't complete, or disagrees with itself, is an error, never ready", () => {
  for (const bad of [null, {}, { ready: true }, { problems: [] }, { ready: "yes", problems: [] }, { ready: true, problems: [{ code: "PLAN_NOT_SAVED" }] }, { ready: false, problems: [] }]) {
    assertThrows(() => readFinishCheck(bad));
  }
});

Deno.test("every code the database can list has its words, and no dashes", () => {
  for (const c of ["NAME_MISSING", "INDUSTRY_MISSING", "OWNER_MISSING", "OWNER_INVITE_EXPIRED", "NO_OPEN_DAYS", "FALLBACK_NOT_SAVED", "PLAN_NOT_SAVED"]) {
    assertEquals(typeof FINISH_WORDS[c], "string", c);
    assertEquals(/[–—]| - /.test(FINISH_WORDS[c]), false, c);
  }
});

Deno.test("reading the list needs businesses.view; before the function is installed it says so", async () => {
  assertEquals(FINISH_CHECK_PERMISSIONS.setup_finish_check, "businesses.view");
  assertEquals(permissionFor("setup_finish_check"), "businesses.view");
  const missing = { rpc: () => Promise.resolve({ data: null, error: { code: "PGRST202", message: "Could not find the function" } }) } as unknown as SupabaseClient;
  assertEquals(await finishCheck(missing, "b"), { available: false });
  const asked: unknown[] = [];
  const ok = { rpc: (fn: string, args: unknown) => { asked.push([fn, args]); return Promise.resolve({ data: { ready: true, problems: [] }, error: null }); } } as unknown as SupabaseClient;
  assertEquals((await finishCheck(ok, "b-1")).available, true);
  assertEquals(asked, [["zella_setup_finish_problems", { p_business_id: "b-1" }]]);
});
// CodeAnt on #856 (index.ts:883): the database's check refuses a cancelled or suspended business (NOT_ALLOWED), so the
// finish asks it only for a business that is neither; those keep the finish's own 409 refusal (owner_invite.ts), never a
// "try again" 503 that can't help
Deno.test("the finish asks the database's list only for a business that isn't cancelled or suspended", () => {
  const index = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  const finish = index.slice(index.indexOf("async function finishSetup("), index.indexOf("const result = await finishSetupWith(", index.indexOf("async function finishSetup(")));
  if (!/if \(!business\.cancelled_at && !business\.suspended_at\) \{\s*let check;/.test(finish)) throw new Error("the database's check isn't skipped for a cancelled or suspended business");
});
// CodeAnt on #856 (index.ts:3446): the database refuses a cancelled or suspended business (NOT_ALLOWED); Review gets that
// as the one thing blocking Finish, in words, never a failed check with a Try again that can't succeed
Deno.test("a cancelled or suspended business is one blocker in words, not a failed check", async () => {
  const refused = { rpc: async () => ({ data: null, error: { message: "NOT_ALLOWED", code: "P0001" } }) } as unknown as SupabaseClient;
  assertEquals(await finishCheck(refused, "b"), { available: true, ready: false,
    problems: [{ code: "BUSINESS_NOT_ACTIVE", step: null, text: FINISH_WORDS.BUSINESS_NOT_ACTIVE }] });
  if (!/Reactivate it on the business page/.test(FINISH_WORDS.BUSINESS_NOT_ACTIVE)) throw new Error("the words say what to do");
});
