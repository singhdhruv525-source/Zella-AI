// cd web/supabase/functions/owner-provision-business && deno test --no-lock --allow-read=index.ts,onboarding.ts setup_saves_test.ts
// The nine setup saves are one database transaction each (sql/zella_setup_saves.sql; owner decision, 3 Dec 2026). The edge
// function only authenticates, validates, calls the save as the admin, translates its answer, then runs the live sync.
import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { LIVE_SYNC_WARNING, SAVE_FUNCTIONS, liveSync, setupSave } from "./setup_saves.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const A = "11111111-1111-4111-8111-111111111111";
const ACTOR = "22222222-2222-4222-8222-222222222222";   // the signed in admin the server saves for

function caller(answer: { data?: unknown; error?: { code?: string; message?: string; details?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } };
  return { client: client as unknown as SupabaseClient, calls };
}

// ten with step 3's texting registration (D-303), eleven with two way AI texting
Deno.test("each of the eleven saves has its one database function", () => {
  assertEquals(SAVE_FUNCTIONS, {
    setup_save_business: "zella_setup_save_business", setup_save_owner: "zella_setup_save_owner", setup_save_operations: "zella_setup_save_operations",
    setup_save_team: "zella_setup_save_team", setup_save_receptionist: "zella_setup_save_receptionist", setup_save_integrations: "zella_setup_save_integrations",
    setup_save_spam: "zella_setup_save_spam", setup_save_automations: "zella_setup_save_automations", setup_save_terminology: "zella_setup_save_terminology",
    setup_save_texting: "zella_setup_save_texting",
    // two way AI texting on the Automations step (ai_texting.ts, sql/zella_ai_texting.sql)
    setup_save_ai_texting: "zella_setup_save_ai_texting",
  });
});

Deno.test("a save calls its function as the server, naming the admin as p_actor, and answers what it answered", async () => {
  const c = caller({ data: { businessId: A, team: 2, added: 1, removed: 0 } });
  const out = await setupSave(c.client, "setup_save_team", { p_business_id: A, p_input: { team: [] } }, { ip: "203.0.113.7", user_agent: "t" }, InputError, ACTOR);
  assertEquals(c.calls, [["zella_setup_save_team", { p_actor: ACTOR, p_business_id: A, p_input: { team: [] }, p_context: { ip: "203.0.113.7", user_agent: "t" } }]]);
  assertEquals(out, { businessId: A, team: 2, added: 1, removed: 0 });
});

Deno.test("the database's refusals are answered in words with their stable code; nothing was saved", async () => {
  const cases: [string, number, RegExp][] = [
    ["NOT_ALLOWED", 403, /businesses\.manage/], ["NOT_FOUND", 404, /Business not found/],   // MFA is checked by the function before any save (mfaGate)
    ["INDUSTRY_NOT_FOUND", 400, /industry is not available/], ["INDUSTRY_LOCKED", 409, /can't be changed after setup is finished/],
    ["INVITE_EMAIL_LOCKED", 409, /already sent to a different email/], ["INVITE_ELSEWHERE", 409, /pending invitation for another business/],
    ["NO_RECEPTIONIST", 409, /no AI receptionist/], ["INVALID_INPUT", 400, /wasn't valid/],
    ["CREATION_KEY_USED", 409, /already used for a business that finished setup/],
    ["COUNTRY_NOT_OFFERED", 400, /^Zella Voice is available in the United States only for now\. Choose United States\. Nothing was saved\.$/],
    ["STATE_NOT_OFFERED", 400, /^Choose a US state\. Nothing was saved\.$/],
    ["TIMEZONE_NOT_OFFERED", 400, /^Choose a US time zone\. Nothing was saved\.$/],
    ["OWNER_EMAIL_INVALID", 400, /^Enter the owner's email address, like owner@example\.com\. Nothing was saved\.$/],
    ["PHONE_CHOICE_INVALID", 400, /^Choose a new Zella Voice number or call forwarding, and when calls forward\. Nothing was saved\.$/],
    ["AREA_CODE_INVALID", 400, /^Enter a 3 digit US area code, or leave it empty\. Nothing was saved\.$/],
    ["FORWARD_NUMBER_REQUIRED", 400, /^Enter the business number that will forward to Zella Voice\. Nothing was saved\.$/],
    ["FORWARD_NUMBER_NOT_US", 400, /^The number that forwards to Zella Voice must be a US number\. Nothing was saved\.$/],
    ["FALLBACK_NOT_US", 400, /^Enter a US fallback number\. Nothing was saved\.$/],
    ["FALLBACK_SAME_LINE", 400, /^The fallback number must be a different line from the number that forwards to Zella Voice, or calls would loop\. Nothing was saved\.$/],
    ["TRANSFER_NOT_US", 400, /^Enter a US transfer number, or leave it empty\. Nothing was saved\.$/],
    ["TRANSFER_NUMBER_NOT_ALLOWED", 400, /^The transfer number must be a US number\. International, Canadian, Caribbean and premium rate \(900 or 976\) numbers can't be used at launch\. Nothing was saved\.$/],
    ["FALLBACK_NUMBER_NOT_ALLOWED", 400, /^The fallback number must be a US number\. International, Canadian, Caribbean and premium rate \(900 or 976\) numbers can't be used at launch\. Nothing was saved\.$/],
    ["RECEPTIONIST_NAME_INVALID", 400, /^Give the AI receptionist a name of up to 80 characters\. Nothing was saved\.$/],
    ["CAPABILITY_NOT_AVAILABLE", 400, /^Reply to text messages isn't available yet\. Untick it to save\. Nothing was saved\.$/],
    ["OWNER_PHONE_NOT_US", 400, /^Enter a US phone number for the owner, or leave it empty\. Nothing was saved\.$/],
  ];
  for (const [code, status, words] of cases) {
    const c = caller({ error: { code: "P0001", message: code } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_owner", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    assertEquals([(err as unknown as { status: number }).status, (err as unknown as { code: string }).code], [status, code], code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
  }
});

// the team step's people (sql/zella_team_save_rules.sql, D-308): the words, and the person named from the detail
Deno.test("a team member the staff rule refuses is said in words and named by their place", async () => {
  const cases: [string, RegExp][] = [
    ["STAFF_NAME_REQUIRED", /^Enter a name for this person\. Nothing was saved\.$/],
    ["STAFF_NAME_TOO_LONG", /^Use a name of up to 120 characters for this person\. Nothing was saved\.$/],
    ["STAFF_ROLE_TOO_LONG", /^Use a role of up to 80 characters for this person\. Nothing was saved\.$/],
    ["STAFF_PHONE_NOT_US", /^Enter a US phone number with its area code for this person, or leave it empty\. Nothing was saved\.$/],
    ["STAFF_EMAIL_INVALID", /^Enter an email address like name@business\.com for this person, or leave it empty\. Nothing was saved\.$/],
  ];
  for (const [code, words] of cases) {
    const c = caller({ error: { code: "P0001", message: code, details: "2" } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_team", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    const e = err as unknown as { status: number; code: string; member?: number };
    assertEquals([e.status, e.code, e.member], [400, code, 2], code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
  }
  // no detail, or one that isn't a place: the words without a person
  for (const details of [undefined, "", "x", "-1"]) {
    const c = caller({ error: { code: "P0001", message: "STAFF_PHONE_NOT_US", details } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_team", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    assertEquals("member" in err, false, String(details));
  }
});

// the Hours and services step (sql/zella_operations_save_rules.sql): the words, the service named by its place, the day named
Deno.test("a service, hours or booking the step's rules refuse is said in words, the service and the day named", async () => {
  const cases: [string, RegExp][] = [
    ["SERVICE_NAME_REQUIRED", /^Give this service a name\. Nothing was saved\.$/],
    ["SERVICE_NAME_TOO_LONG", /^Use a service name of up to 120 characters\. Nothing was saved\.$/],
    ["SERVICE_DETAIL_TOO_LONG", /^Keep this service's description to 600 characters, and its price and usual length to 60 each\. Nothing was saved\.$/],
    ["SERVICE_DUPLICATE", /^Two services have the same name\. Rename or remove one\. Nothing was saved\.$/],
  ];
  for (const [code, words] of cases) {
    const c = caller({ error: { code: "P0001", message: code, details: "1" } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_operations", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    const e = err as unknown as { status: number; code: string; service?: number };
    assertEquals([e.status, e.code, e.service], [400, code, 1], code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
  }
  for (const details of [undefined, "", "x", "-1"]) {
    const c = caller({ error: { code: "P0001", message: "SERVICE_DUPLICATE", details } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_operations", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    assertEquals("service" in err, false, String(details));
  }
  for (const [code, details, words] of [
    ["SERVICES_TOO_MANY", undefined, /^A business can list up to 100 services\. Remove some to save\. Nothing was saved\.$/],
    ["HOURS_CLOSE_BEFORE_OPEN", "5", /^On Friday a closing time is at or before its opening time\. Nothing was saved\.$/],
    ["HOURS_CLOSE_BEFORE_OPEN", "9", /^A closing time must be after its opening time\. Nothing was saved\.$/],
    ["ABOUT_TOO_LONG", undefined, /^Keep the short description to 3000 characters\. Nothing was saved\.$/],
    ["BOOKING_INVALID", undefined, /^One of the booking choices isn't offered\. Choose one from the list\. Nothing was saved\.$/],
  ] as [string, string | undefined, RegExp][]) {
    const c = caller({ error: { code: "P0001", message: code, details } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_operations", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    assertEquals([(err as unknown as { status: number }).status, (err as unknown as { code: string }).code], [400, code], code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
  }
});

// the automations step by plan (sql/zella_automation_plan_rules.sql, D-311): the words, and the automation named
Deno.test("an automation the plan doesn't include, or a choice not offered, is said in words and named", async () => {
  for (const [code, details, words] of [
    ["AUTOMATION_NOT_IN_PLAN", "New lead callback", /^This automation isn't in the business's plan\. Switch it off, add its pack on the Add ons step, or choose a plan that includes it\. Nothing was saved\.$/],
    ["AUTOMATION_SETTING_INVALID", "no_show_follow_up", /^One of this automation's choices isn't offered\. Choose one from the list\. Nothing was saved\.$/],
  ] as const) {
    const c = caller({ error: { code: "P0001", message: code, details } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_automations", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    const e = err as unknown as { status: number; code: string; automation?: string };
    assertEquals([e.status, e.code, e.automation], [400, code, details], code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
  }
  const bare = caller({ error: { code: "P0001", message: "AUTOMATION_NOT_IN_PLAN" } });
  const err = await assertRejects(() => setupSave(bare.client, "setup_save_automations", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
  assertEquals("automation" in err, false);
});

Deno.test("a plan's languages and a refused voice say why, from the refusal's detail", async () => {
  const plan = caller({ error: { code: "P0001", message: "PLAN_LANGUAGES", details: JSON.stringify({ allowance: 1, plan_languages: ["en-US"] }) } });
  const e1 = await assertRejects(() => setupSave(plan.client, "setup_save_receptionist", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
  assertEquals(/This plan includes 1 language/.test(e1.message), true, e1.message);
  const voice = caller({ error: { code: "P0001", message: "VOICE_REFUSED", details: "UNKNOWN_VOICE" } });
  const e2 = await assertRejects(() => setupSave(voice.client, "setup_save_receptionist", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
  assertEquals(e2.message, "Pick a voice from the list.");
});

Deno.test("before the database update the save is refused, never done the older way", async () => {
  const c = caller({ error: { code: "PGRST202", message: "Could not find the function" } });
  const err = await assertRejects(() => setupSave(c.client, "setup_save_spam", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
  assertEquals([(err as unknown as { status: number }).status, (err as unknown as { code: string }).code], [503, "NOT_INSTALLED"]);
  assertEquals(/Nothing was saved/.test(err.message), true);
});

Deno.test("any other database error becomes generic words; the database's own text stays in the server log (CWE-209)", async () => {
  const c = caller({ error: { code: "23505", message: 'duplicate key value violates unique constraint "staff_members_pkey"' } });
  const err = await assertRejects(() => setupSave(c.client, "setup_save_spam", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR));
  assertEquals((err as Error).message, "The setup save failed. Nothing was saved.");
  assertEquals((err as Error).message.includes("staff_members"), false);
});

Deno.test("the live sync runs after the save: its problems are only a warning with today's words", async () => {
  const ok = caller({ data: { warnings: [] } });
  assertEquals(await liveSync(ok.client, A), {});
  assertEquals(ok.calls, [["zella_setup_live_sync", { p_business_id: A }]]);
  assertEquals(await liveSync(caller({ data: { warnings: ["language: GREETING_TEXT"] } }).client, A), { liveSyncWarning: LIVE_SYNC_WARNING });
  assertEquals(await liveSync(caller({ error: { code: "XX000", message: "down" } }).client, A), { liveSyncWarning: LIVE_SYNC_WARNING });
  const throwing = { rpc: () => { throw new Error("socket closed"); } } as unknown as SupabaseClient;
  assertEquals(await liveSync(throwing, A), { liveSyncWarning: LIVE_SYNC_WARNING });
  assertEquals(LIVE_SYNC_WARNING, "Saved. Some answers didn't reach the live receptionist yet; save this step again or check Settings.");
});

Deno.test("the edge function writes no setup data, marker or audit row itself for the nine saves", async () => {
  const index = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  const onboarding = await Deno.readTextFile(new URL("./onboarding.ts", import.meta.url));
  for (const gone of ["recordSavedStep", "ladderBefore", "mergeSetupData", "step_not_recorded", "syncSetupToLive", "transferPatch", "fallbackPatch", "savedStatus("]) {
    assertEquals(index.includes(gone), false, `index.ts still has ${gone}`);
  }
  for (const gone of ['from("staff_members").insert', 'from("spam_settings").upsert', 'rpc("zella_replace_business_hours"', "mergeSetupData"]) {
    assertEquals(onboarding.includes(gone), false, `onboarding.ts still has ${gone}`);
  }
  for (const action of ["setup_save_business", "setup_save_owner", "setup_save_terminology", "setup_save_receptionist", "setup_save_integrations", "setup_save_automations"]) {
    assertEquals(new RegExp(`^  ${action}: \\(`, "m").test(index), false, `AUDITED still writes ${action}`);
  }
  for (const action of ["setup_save_operations", "setup_save_team", "setup_save_spam"]) {
    assertEquals(new RegExp(`^    ${action}: \\(r\\) =>`, "m").test(onboarding), false, `onboarding audited still writes ${action}`);
  }
});

Deno.test("the saves are called with the server's client after the function's own admin checks, never the admin's token", async () => {
  const index = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(/const save: Save = \(name, args\) => setupSave\(adminClient, name, args, \{ ip: auditContext\.ip, user_agent: auditContext\.userAgent \}, InputError, user\.id\)/.test(index), true);
  assertEquals(/setupSave\(callerClient/.test(index), false);
  // the admin's session, permission and two step sign in are checked before any handler runs
  const gate = index.indexOf("const gate = mfaGate(");
  const permission = index.indexOf("const permission = permissionFor(action);");
  const handlers = index.indexOf("const save: Save = ");
  assertEquals(gate > 0 && permission > gate && handlers > permission, true);
});

Deno.test("owner and integrations saves answer the live sync's warning with the saved result, as the receptionist does", async () => {
  const index = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(index.match(/return \{ \.\.\.result, \.\.\.\(await liveSync\(admin, businessId\)\) \};/g)?.length, 3);
  assertEquals(/^  await liveSync\(admin, businessId\);/m.test(index), false, "no live sync answer is dropped");
});

Deno.test("an enabled daily report needs an hour chosen: missing or empty is refused, 0 (midnight) is kept", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { dailyReport } = await import("./index.ts");
  for (const hour of [null, "", undefined, " ", "8am", 24, -1, 1.5]) {
    assertThrows(() => dailyReport({ enabled: true, hour }), Error, "Choose the hour");
  }
  assertEquals(dailyReport({ enabled: true, hour: 0 }).hour, 0);
  assertEquals(dailyReport({ enabled: true, hour: "7" }).hour, 7);
  assertEquals(dailyReport({ enabled: false, hour: null }), { enabled: false });
});

Deno.test("the Phone save carries its spam settings, cleaned like the spam save's, so one save writes both (owner decision, 4 Dec 2026)", async () => {
  const { cleanSpam } = await import("./onboarding.ts");
  const spam = cleanSpam({ repeat_call_limit: 999, call_screening: "screen", sms_flood_limit: "x", extra: "dropped" }, (v: unknown, d = false) => (typeof v === "boolean" ? v : d));
  assertEquals([spam.repeat_call_limit, spam.call_screening, spam.sms_flood_limit, "extra" in spam], [50, "screen", 10, false]);
  const index = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  // step 3 in parts (D-302): Connections (or a save with no part) carries them; the Phone number part never does
  assertEquals(/\.\.\.\(part !== "phone" && fields\.spam && typeof fields\.spam === "object" && !Array\.isArray\(fields\.spam\) \? \{ spam: cleanSpam\(obj\(fields\.spam\), bool\) \} : \{\}\),/.test(index), true);
});


// #167 4794912789, #182 4794949679: a save whose answer was lost (a transport failure: no database error code) may have
// committed, so it is never called rolled back; a database refusal (a five character SQLSTATE) still is
Deno.test("a lost answer is 'could not be confirmed', never 'Nothing was saved'; a database error still says nothing was saved", async () => {
  for (const lost of [{ code: "", message: "TypeError: fetch failed" }, { message: "FetchError: network" }]) {
    const c = caller({ error: lost });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_owner", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR));
    assertEquals((err as Error).message, "The save couldn't be confirmed. Reload the page to check what was saved before you try again.");
    assertEquals((err as unknown as { code: string }).code, "SAVE_UNCONFIRMED");
    assertEquals((err as Error).message.includes("Nothing was saved"), false);
  }
  const thrown = { client: { rpc: async () => { throw new TypeError("fetch failed"); } } as unknown as SupabaseClient };
  const e2 = await assertRejects(() => setupSave(thrown.client, "setup_save_owner", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR));
  assertEquals((e2 as unknown as { code: string }).code, "SAVE_UNCONFIRMED");
  const refused = caller({ error: { code: "P0001", message: "some_unlisted_failure" } });
  const e3 = await assertRejects(() => setupSave(refused.client, "setup_save_owner", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR));
  assertEquals((e3 as Error).message, "The setup save failed. Nothing was saved.");
});

Deno.test("step 3's texting registration refusals are answered in words (D-303); nothing was saved", async () => {
  const cases: [string, RegExp][] = [
    ["TEXTING_DETAILS_INVALID", /^Something in the texting registration isn't one of the choices offered\. Nothing was saved\.$/],
    // owner, 15 Dec 2026 (D-304): the tax ID is an EIN the IRS issues, confirmed as the business's, never a sole proprietor's
    ["TAX_ID_INVALID", /^That isn't an EIN the IRS issues\. Check the number on the business's IRS letter\. Nothing was saved\.$/],
    ["TAX_ID_CONFIRMATION_REQUIRED", /^Tick to confirm this is the business's EIN, not a personal Social Security number\. Nothing was saved\.$/],
    ["TAX_ID_NOT_FOR_SOLE_PROPRIETOR", /^A sole proprietor registers without a tax ID\. Nothing was saved\.$/],
    ["MARKETING_NOT_AVAILABLE", /^Offers and promotions can't be texted at launch\. Untick them to save\. Nothing was saved\.$/],
    ["SAMPLE_TEXT_INVALID", /^The sample text must name the business and say how to stop, with the word STOP\. Nothing was saved\.$/],
    ["TEXTING_DETAILS_INCOMPLETE", /^Fill in every detail before asking to submit: legal name, address, business type, tax ID \(unless a sole proprietor\), the texts it sends, how customers agree and a sample text\. Nothing was saved\.$/],
    ["TEXTING_NOT_CHOSEN", /^This business is set not to text its customers\. Change that on the Phone number step to register\. Nothing was saved\.$/],
    ["TEXTING_REQUEST_OPEN", /^This registration is waiting for a decision, so it can't be changed now\. Nothing was saved\.$/],
  ];
  for (const [code, words] of cases) {
    const c = caller({ error: { code: "P0001", message: code } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_texting", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    assertEquals([(err as unknown as { status: number }).status, (err as unknown as { code: string }).code], [400, code], code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
  }
});

Deno.test("opening hours refusals are answered in words (D-306); nothing was saved", async () => {
  const cases: [string, RegExp][] = [
    ["HOURS_TOO_MANY", /^A day can have at most 3 opening times \(two breaks\)\. Nothing was saved\.$/],
    ["HOURS_OVERLAP", /^Two opening times on the same day overlap\. Fix the times so one ends before the next begins\. Nothing was saved\.$/],
  ];
  for (const [code, words] of cases) {
    const c = caller({ error: { code: "P0001", message: code } });
    const err = await assertRejects(() => setupSave(c.client, "setup_save_operations", { p_business_id: A, p_input: {} }, {}, InputError, ACTOR), InputError);
    assertEquals([(err as unknown as { status: number }).status, (err as unknown as { code: string }).code], [400, code], code);
    assertEquals(words.test(err.message), true, `${code}: ${err.message}`);
  }
});
