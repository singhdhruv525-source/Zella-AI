// Two way AI texting on the Automations step (ai_texting.ts, sql/zella_ai_texting.sql): the request's shape, the
// permission, the function the save calls, and the refusals in words. The rules themselves are the database's
// (tests/ai_texting/run.sh).
import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { AI_TEXTING_WORDS, cleanAiTexting, loadAiTexting, saveAiTexting } from "./ai_texting.ts";
import { PERMISSIONS } from "./settings.ts";
import { SAVE_FUNCTIONS, setupSave } from "./setup_saves.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const BIZ = "11111111-1111-4111-8111-111111111111";
const ADMIN = "22222222-2222-4222-8222-222222222222";
const STATE = { offer: "addon", plan: "core", addonPriceMinor: 1900, currency: "USD", addonActive: true, enabled: true, bookingsByText: true,
  maxRepliesPerHour: 3, regulated: false, platformLive: false, textingReady: { registrationApproved: false, numberActive: false } };

function rpcClient(answers: Record<string, { data?: unknown; error?: { code?: string; message?: string } | null }>) {
  const calls: [string, Record<string, unknown>][] = [];
  const client = { rpc: async (fn: string, args: Record<string, unknown>) => {
    calls.push([fn, args]);
    return { data: answers[fn]?.data ?? null, error: answers[fn]?.error ?? null };
  } } as unknown as SupabaseClient;
  return { client, calls };
}

Deno.test("both actions need businesses.manage, as the database functions check", () => {
  assertEquals([PERMISSIONS.setup_load_ai_texting, PERMISSIONS.setup_save_ai_texting], ["businesses.manage", "businesses.manage"]);
  assertEquals(SAVE_FUNCTIONS.setup_save_ai_texting, "zella_setup_save_ai_texting");
});

Deno.test("the input is exactly three fields", () => {
  assertEquals(cleanAiTexting({ enabled: true, bookingsByText: false, maxRepliesPerHour: 2 }, InputError),
    { enabled: true, bookingsByText: false, maxRepliesPerHour: 2 });
  for (const bad of [null, [], {}, { enabled: true }, { enabled: "true", bookingsByText: true, maxRepliesPerHour: 3 },
    { enabled: true, bookingsByText: true, maxRepliesPerHour: 0 }, { enabled: true, bookingsByText: true, maxRepliesPerHour: 6 },
    { enabled: true, bookingsByText: true, maxRepliesPerHour: 2.5 }, { enabled: true, bookingsByText: true, maxRepliesPerHour: 3, businessId: BIZ }]) {
    assertThrows(() => cleanAiTexting(bad, InputError), InputError);
  }
});

Deno.test("the load calls the database as the admin and returns its object", async () => {
  const c = rpcClient({ zella_setup_load_ai_texting: { data: STATE } });
  assertEquals(await loadAiTexting(c.client, ADMIN, BIZ, InputError), STATE);
  assertEquals(c.calls, [["zella_setup_load_ai_texting", { p_actor: ADMIN, p_business_id: BIZ }]]);
});

Deno.test("load refusals are words, never the database's text", async () => {
  for (const [message, words, status] of [["NOT_ALLOWED", AI_TEXTING_WORDS.NOT_ALLOWED, 403], ["NOT_FOUND", AI_TEXTING_WORDS.NOT_FOUND, 404],
    ["relation \"x\" does not exist", AI_TEXTING_WORDS.LOAD_FAILED, 500]] as const) {
    const c = rpcClient({ zella_setup_load_ai_texting: { error: { code: "P0001", message } } });
    const e = await assertRejects(() => loadAiTexting(c.client, ADMIN, BIZ, InputError), InputError);
    assertEquals([e.message, (e as InputError).status], [words, status]);
  }
});

const save = (client: SupabaseClient) => (action: string, args: Record<string, unknown>) =>
  setupSave(client, action, args, { ip: null, user_agent: null }, InputError, ADMIN);

Deno.test("the save sends the cleaned input and returns the database's object", async () => {
  const c = rpcClient({ zella_setup_save_ai_texting: { data: STATE } });
  const r = await saveAiTexting({ businessId: BIZ, input: { enabled: true, bookingsByText: true, maxRepliesPerHour: 3 } }, save(c.client),
    async () => STATE, InputError);
  assertEquals(r, STATE);
  assertEquals(c.calls, [["zella_setup_save_ai_texting", { p_actor: ADMIN, p_business_id: BIZ,
    p_input: { enabled: true, bookingsByText: true, maxRepliesPerHour: 3 }, p_context: { ip: null, user_agent: null } }]]);
});

Deno.test("a plan refusal: the add-on words, or the Custom plan's words", async () => {
  const c = rpcClient({ zella_setup_save_ai_texting: { error: { code: "P0001", message: "PLAN_NOT_INCLUDED" } } });
  const input = { businessId: BIZ, input: { enabled: true, bookingsByText: true, maxRepliesPerHour: 3 } };
  let e = await assertRejects(() => saveAiTexting(input, save(c.client), async () => ({ offer: "addon" }), InputError), InputError);
  assertEquals(e.message, AI_TEXTING_WORDS.PLAN_NOT_INCLUDED);
  e = await assertRejects(() => saveAiTexting(input, save(c.client), async () => ({ offer: "custom_not_included" }), InputError), InputError);
  assertEquals(e.message, AI_TEXTING_WORDS.PLAN_NOT_INCLUDED_CUSTOM);
  // the offer can't be read: the plain words, never a guess
  e = await assertRejects(() => saveAiTexting(input, save(c.client), async () => { throw new Error("down"); }, InputError), InputError);
  assertEquals(e.message, AI_TEXTING_WORDS.PLAN_NOT_INCLUDED);
});

Deno.test("a regulated industry's refusal in words", async () => {
  const c = rpcClient({ zella_setup_save_ai_texting: { error: { code: "P0001", message: "REGULATED_STAFF_ONLY" } } });
  const e = await assertRejects(() => saveAiTexting({ businessId: BIZ, input: { enabled: true, bookingsByText: true, maxRepliesPerHour: 3 } },
    save(c.client), async () => STATE, InputError), InputError);
  assertEquals(e.message, AI_TEXTING_WORDS.REGULATED_STAFF_ONLY);
});

Deno.test("the words follow the house style: $19 a month, Two way, no Zella alone", () => {
  for (const w of Object.values(AI_TEXTING_WORDS)) {
    assertEquals(/\$19\/month|Two-way|Zella(?! Voice)/.test(w), false, w);
  }
  assertEquals(AI_TEXTING_WORDS.PLAN_NOT_INCLUDED.includes("$19 a month"), true);
});

// CodeAnt on #846: the database refuses switching two way AI texting on before Zella Voice texting is live
Deno.test("switching on before texting is live is refused in words", async () => {
  const c = rpcClient({ zella_setup_save_ai_texting: { error: { code: "P0001", message: "TEXTING_NOT_LIVE" } } });
  const e = await assertRejects(() => saveAiTexting({ businessId: BIZ, input: { enabled: true, bookingsByText: true, maxRepliesPerHour: 3 } },
    save(c.client), async () => STATE, InputError), InputError);
  assertEquals(e.message, AI_TEXTING_WORDS.TEXTING_NOT_LIVE);
});
