import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { KNOWN_LIMIT, loadOnboarding, onboardingHandlers, type OnboardingKit } from "./onboarding.ts";
const B = "11111111-2222-3333-4444-555555555555";
class InputError extends Error {}
const kit = {
  text: (v: unknown) => typeof v === "string" ? v : "", bool: (v: unknown, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v: unknown) => v && typeof v === "object" ? v : {}, requireId: () => B,
  getBusiness: async () => ({}), getReceptionist: async () => ({ agent: { id: "a" }, config: null }), InputError,
} as unknown as OnboardingKit;
Deno.test("invalid operations and team cannot write", async () => {
  const admin = { from: () => { throw new Error("unexpected write"); }, rpc: () => { throw new Error("unexpected RPC"); } } as unknown as SupabaseClient;
  for (const value of [undefined, null, [], "bad"]) {
    const { handlers } = onboardingHandlers(admin, { operations: value }, "u", kit);
    await assertRejects(handlers.setup_save_operations, InputError);
  }
  for (const value of [undefined, null, {}, Array(51).fill({})]) {
    const { handlers } = onboardingHandlers(admin, { team: value }, "u", kit);
    await assertRejects(handlers.setup_save_team, InputError);
  }
});
// The setup saves write only through their database function (one transaction: sql/zella_setup_saves.sql), never the
// tables directly; a failure of that save stops the step and nothing else is written.
const noWrites = { from: () => { throw new Error("unexpected write"); }, rpc: () => { throw new Error("unexpected RPC"); } } as unknown as SupabaseClient;
Deno.test("hours and services go to their one database save, built from the request; its failure stops the step", async () => {
  const saves: [string, unknown][] = [];
  const saving = { ...kit, save: async (action: string, args: unknown) => { saves.push([action, args]); return { businessId: B, hours: 1 }; } } as unknown as OnboardingKit;
  const result = await onboardingHandlers(noWrites, { operations: { hours: { mon: { open: "09:00", close: "17:00" } }, about: "Hi", appointments: false } }, "u", saving).handlers.setup_save_operations();
  assertEquals(result, { businessId: B, hours: 1 });
  assertEquals(saves.length, 1, "one save, so one audit row (#182 4794949666)");
  const [action, args] = saves[0] as [string, { p_business_id: string; p_input: Record<string, unknown> }];
  assertEquals([action, args.p_business_id], ["setup_save_operations", B]);
  assertEquals(args.p_input.hours, [{ weekday: 1, opens: "09:00", closes: "17:00" }]);
  assertEquals(args.p_input.booking, null);
  assertEquals((args.p_input.knowledge as Record<string, unknown>).about, "Hi");
  const failing = { ...kit, save: async () => { throw new Error("insert failed"); } } as unknown as OnboardingKit;
  await assertRejects(onboardingHandlers(noWrites, { operations: {} }, "u", failing).handlers.setup_save_operations, Error, "insert failed");
});
// sql/zella_operations_save_rules.sql: services and booking choices reach the database as typed, so it decides and
// says why; nothing is cut short or swapped for a default without a word
Deno.test("hours and services: services and booking choices are passed on as typed, not cut or swapped", async () => {
  const saves: [string, { p_input: Record<string, unknown> }][] = [];
  const saving = { ...kit, save: async (action: string, args: unknown) => { saves.push([action, args as { p_input: Record<string, unknown> }]); return {}; } } as unknown as OnboardingKit;
  const long = "n".repeat(130);
  const many = Array.from({ length: 101 }, (_, i) => ({ name: `Service ${i}` }));
  await onboardingHandlers(noWrites, { operations: { hours: {}, about: "Hi", services: [{ name: long }, { name: "", price: "$20" }, { name: "" }, ...many],
    booking: { defaultMinutes: 1000, arrivalWindowMinutes: 45 } } }, "u", saving).handlers.setup_save_operations();
  const input = saves[0][1].p_input;
  const services = (input.knowledge as { services: { name: string; price: string }[] }).services;
  assertEquals(services[0].name, long, "a long name reaches the database whole");
  assertEquals([services[1].name, services[1].price], ["", "$20"], "a service without a name but with a price reaches the database");
  assertEquals(services.length, 103, "only the wholly empty row is skipped; over 100 reach the database");
  const booking = input.booking as Record<string, number>;
  assertEquals([booking.default_minutes, booking.arrival_window_minutes, booking.buffer_minutes, booking.min_notice_hours, booking.max_days_ahead], [1000, 45, 0, 2, 60]);
});
// CodeAnt on #852: a list longer than the request bound is refused in words, never cut to its first rows; a booking
// choice that isn't a number (a list, an object, true, a word) is passed on as refused (-1), never read as 0
Deno.test("hours and services: an over long services list is refused whole, and a booking choice must be a number", async () => {
  const saves: { p_input: Record<string, unknown> }[] = [];
  const saving = { ...kit, save: async (_a: string, args: unknown) => { saves.push(args as { p_input: Record<string, unknown> }); return {}; } } as unknown as OnboardingKit;
  const huge = Array.from({ length: 1001 }, (_, i) => ({ name: `Service ${i}` }));
  await assertRejects(() => onboardingHandlers(noWrites, { operations: { hours: {}, services: huge } }, "u", saving).handlers.setup_save_operations(),
    Error, "A business can list up to 100 services. Remove some to save. Nothing was saved.");
  assertEquals(saves.length, 0, "nothing reached the database");
  await onboardingHandlers(noWrites, { operations: { hours: {}, services: [],
    booking: { defaultMinutes: [], bufferMinutes: {}, minNoticeHours: true, maxDaysAhead: "sixty", arrivalWindowMinutes: [60] } } }, "u", saving).handlers.setup_save_operations();
  const b = saves[0].p_input.booking as Record<string, number>;
  assertEquals([b.default_minutes, b.buffer_minutes, b.min_notice_hours, b.max_days_ahead, b.arrival_window_minutes], [-1, -1, -1, -1, -1]);
  saves.length = 0;
  await onboardingHandlers(noWrites, { operations: { hours: {}, services: [], booking: { defaultMinutes: "45", bufferMinutes: 5 } } }, "u", saving).handlers.setup_save_operations();
  const c = saves[0].p_input.booking as Record<string, number>;
  assertEquals([c.default_minutes, c.buffer_minutes], [45, 5], "a number, or a number as digits, is passed on");
  // a choice sent as null or empty is refused (-1), never swapped for the default; only one not sent at all takes it
  saves.length = 0;
  await onboardingHandlers(noWrites, { operations: { hours: {}, services: [], booking: { defaultMinutes: null, bufferMinutes: "", maxDaysAhead: 30 } } }, "u", saving).handlers.setup_save_operations();
  const d = saves[0].p_input.booking as Record<string, number>;
  assertEquals([d.default_minutes, d.buffer_minutes, d.min_notice_hours, d.max_days_ahead, d.arrival_window_minutes], [-1, -1, 2, 30, 0]);
});
Deno.test("the team and spam saves go to their database save with the palette, the days and clamped settings", async () => {
  const saves: [string, Record<string, unknown>][] = [];
  const saving = { ...kit, EMAIL_RE: /@/, optionalPhone: () => "", save: async (action: string, args: Record<string, unknown>) => { saves.push([action, args]); return {}; } } as unknown as OnboardingKit;
  await onboardingHandlers(noWrites, { team: [{ name: "Ann" }] }, "u", saving).handlers.setup_save_team();
  await onboardingHandlers(noWrites, { spam: { repeat_call_limit: 999, call_screening: "screen" } }, "u", saving).handlers.setup_save_spam();
  const team = saves[0][1].p_input as Record<string, unknown>;
  assertEquals([saves[0][0], (team.days as string[]).join(","), (team.colors as string[]).length], ["setup_save_team", "sun,mon,tue,wed,thu,fri,sat", 6]);
  const spam = saves[1][1].p_input as Record<string, unknown>;
  assertEquals([saves[1][0], spam.repeat_call_limit, spam.call_screening, "business_id" in spam], ["setup_save_spam", 50, "screen", false]);
});
// CodeAnt on #840 (onboarding.ts:183): a name, role, phone or email goes on exactly as the screen sent it, spaces too,
// so a field saved before the rule and kept unchanged reaches the database unchanged; a row with no name is left out
Deno.test("the team save sends each field exactly as the screen sent it, never trimmed", async () => {
  const saves: [string, Record<string, unknown>][] = [];
  const saving = { ...kit, save: async (action: string, args: Record<string, unknown>) => { saves.push([action, args]); return {}; } } as unknown as OnboardingKit;
  const team = [{ name: "  " }, { name: " Ann Lee ", title: " Colorist ", phone: " 5125550142 ", email: " old@@example " }];
  await onboardingHandlers(noWrites, { businessId: "b1000000-0000-4000-8000-000000000001", team }, "u", saving).handlers.setup_save_team();
  const sent = (saves[0][1].p_input as { team: Record<string, unknown>[] }).team;
  assertEquals(sent.map((p) => [p.name, p.title, p.phone, p.email]), [[" Ann Lee ", " Colorist ", " 5125550142 ", " old@@example "]]);
});
// CodeAnt on #840 (onboarding.ts:196): a value saved before the rule that is longer than any cap goes on whole; cut
// short, the database would see it as changed, check it, and refuse the whole team save
Deno.test("the team save never cuts a field short, however long", async () => {
  const saves: [string, Record<string, unknown>][] = [];
  const saving = { ...kit, save: async (action: string, args: Record<string, unknown>) => { saves.push([action, args]); return {}; } } as unknown as OnboardingKit;
  const name = "N".repeat(700), title = "T".repeat(600), phone = "+44 20 7123 4567 extension 1234567890 12345", email = `${"e".repeat(600)}@example.com`;
  await onboardingHandlers(noWrites, { businessId: B, team: [{ id: "c7d00000-0000-4000-8000-0000000000c1", name, title, phone, email }] }, "u", saving).handlers.setup_save_team();
  const sent = (saves[0][1].p_input as { team: Record<string, unknown>[] }).team;
  assertEquals(sent.map((p) => [p.name, p.title, p.phone, p.email]), [[name, title, phone, email]]);
});
// CodeAnt on #840 (onboarding.ts:198): a person is left out only when the database would leave them out (its trim takes
// spaces, tabs, new lines, returns, form feeds and vertical tabs only); a name of a non-breaking space is a name there, so
// it goes on (left out, its id stays known and the save would switch that member off)
Deno.test("the team save leaves out only a name the database counts as empty", async () => {
  const saves: [string, Record<string, unknown>][] = [];
  const saving = { ...kit, save: async (action: string, args: Record<string, unknown>) => { saves.push([action, args]); return {}; } } as unknown as OnboardingKit;
  const id = "c7d00000-0000-4000-8000-0000000000d1";
  await onboardingHandlers(noWrites, { businessId: B, known: [id], team: [{ id, name: "\u00a0" }, { name: " \t\n\r\f\v" }, { name: "v" }] }, "u", saving).handlers.setup_save_team();
  const sent = (saves[0][1].p_input as { team: Record<string, unknown>[] }).team;
  assertEquals(sent.map((p) => p.name), ["\u00a0", "v"]);
});
// D-308: the staff rule is the database's; the edge cuts nothing short and names the refused person by their place
Deno.test("the team save sends each named person as typed and names a refused one by their place on screen", async () => {
  const sent: Record<string, unknown>[][] = [];
  const long = "n".repeat(130);
  const refusing = { ...kit, text: (v: unknown, max = 500) => typeof v === "string" ? v.trim().slice(0, max) : "",
    save: async (_action: string, args: Record<string, unknown>) => {
      sent.push((args.p_input as { team: Record<string, unknown>[] }).team);
      throw Object.assign(new InputError("Enter a US phone number with its area code for this person, or leave it empty. Nothing was saved."), { code: "STAFF_PHONE_NOT_US", member: 1 });
    } } as unknown as OnboardingKit;
  // the screen's list: a blank row (left out), a long name, then the refused phone
  const team = [{ name: "  " }, { name: long, title: "Senior stylist" }, { name: "Sam Patel", phone: "+14165550199", email: "Sam@Example.COM" }];
  const err = await assertRejects(onboardingHandlers(noWrites, { businessId: B, team }, "u", refusing).handlers.setup_save_team, InputError);
  assertEquals((err as unknown as { member: number }).member, 2, "the refused person's place on screen, not in what was sent");
  // the email goes on exactly as the screen sent it: the screen tidies a changed one (finishPerson) and keeps one saved
  // before the rule exactly as saved, so lower casing here would turn a kept email into a change (CodeAnt on #840)
  assertEquals(sent[0].map((p) => [String(p.name).length, p.phone, p.email]), [[130, "", ""], [9, "+14165550199", "Sam@Example.COM"]]);
});

Deno.test("document confirmation rejects missing and mismatched storage metadata before writes", async () => {
  const name = "11111111-2222-3333-4444-555555555555.pdf";
  for (const metadata of [undefined, { size: 1, mimetype: "application/pdf" }, { size: 2, mimetype: "text/html" }, { size: "2", mimetype: "application/pdf" }]) {
    const admin = { storage: { from: () => ({ list: async () => ({ data: [{ name, metadata }], error: null }) }) }, from: () => { throw new Error("unexpected write"); } } as unknown as SupabaseClient;
    const fields = { kind: "owner_identity", mimeType: "application/pdf", size: 2, path: `${B}/owner_identity/${name}` };
    await assertRejects(onboardingHandlers(admin, fields, "u", kit).handlers.setup_document_confirm, InputError, "metadata");
  }
});
Deno.test("document confirmation accepts matching storage metadata", async () => {
  const name = "11111111-2222-3333-4444-555555555555.pdf";
  const path = `${B}/owner_identity/${name}`;
  const document = { id: "doc", status: "pending_review" };
  let inserted: unknown;
  let replaced = false;
  const order: string[] = [];
  const admin = {
    storage: { from: (bucket: string) => {
      assertEquals(bucket, "business-documents");
      return { list: async (folder: string) => {
        assertEquals(folder, `${B}/owner_identity`);
        return { data: [{ name, metadata: { size: 2, mimetype: "application/pdf" } }], error: null };
      } };
    } },
    from: (table: string) => {
      assertEquals(table, "business_verification_documents");
      return {
        update: () => ({ eq: () => ({ eq: () => ({ neq: () => ({ neq: async (col: string, id: string) => { order.push("replace"); replaced = col === "id" && id === "doc"; return { error: null }; } }) }) }) }),
        insert: (row: unknown) => { order.push("insert"); inserted = row; return { select: () => ({ single: async () => ({ data: document, error: null }) }) }; },
      };
    },
  } as unknown as SupabaseClient;
  const result = await onboardingHandlers(admin, { kind: "owner_identity", fileName: name, mimeType: "application/pdf", size: 2, path }, "u", kit).handlers.setup_document_confirm();
  assertEquals(replaced, true, "the older ones are replaced, never the new row");
  assertEquals(order, ["insert", "replace"], "the new row goes in first");
  assertEquals(inserted, { business_id: B, kind: "owner_identity", file_path: path, file_name: name, mime_type: "application/pdf", size_bytes: 2, uploaded_by: "u" });
  assertEquals(result, { businessId: B, document });
});

Deno.test("document confirmation refused by the cleanup (FILE_REMOVED) keeps the earlier document", async () => {
  const name = "11111111-2222-3333-4444-555555555555.pdf";
  const path = `${B}/owner_identity/${name}`;
  let replacedAny = false;
  const admin = {
    storage: { from: () => ({ list: async () => ({ data: [{ name, metadata: { size: 2, mimetype: "application/pdf" } }], error: null }) }) },
    from: () => ({
      update: () => { replacedAny = true; return { eq: () => ({ eq: () => ({ neq: () => ({ neq: async () => ({ error: null }) }) }) }) }; },
      insert: () => ({ select: () => ({ single: async () => ({ data: null, error: { message: "FILE_REMOVED: this upload was removed as never confirmed" } }) }) }),
    }),
  } as unknown as SupabaseClient;
  await assertRejects(() => onboardingHandlers(admin, { kind: "owner_identity", fileName: name, mimeType: "application/pdf", size: 2, path }, "u", kit).handlers.setup_document_confirm(), InputError, "Upload the document again");
  assertEquals(replacedAny, false, "nothing marked replaced");
});

// #182 4794949531: a new team member is known by the client key the wizard gave it, never by its name and email; a key
// that isn't a UUID is refused before the save
Deno.test("the team save carries each member's client key; a malformed key is refused", async () => {
  const saves: [string, Record<string, unknown>][] = [];
  const saving = { ...kit, EMAIL_RE: /@/, optionalPhone: () => "", save: async (action: string, args: Record<string, unknown>) => { saves.push([action, args]); return {}; } } as unknown as OnboardingKit;
  const K = "c7d00000-0000-4000-8000-0000000000a1";
  await onboardingHandlers(noWrites, { team: [{ name: "Ann", key: K }, { name: "Bo", id: "x" }] }, "u", saving).handlers.setup_save_team();
  const team = (saves[0][1].p_input as { team: Record<string, unknown>[] }).team;
  assertEquals([team[0].key, team[1].key], [K, ""]);
  await assertRejects(() => onboardingHandlers(noWrites, { team: [{ name: "Ann", key: "not-a-key" }] }, "u", saving).handlers.setup_save_team());
});

// CodeAnt on #840 (4934469599): the save switches off only the members the screen loaded ("known"); the edge function
// passes the list on as UUID strings and refuses a malformed one before anything is saved
Deno.test("the team save passes on the members the screen knew about; a malformed one is refused before saving", async () => {
  const saves: [string, Record<string, unknown>][] = [];
  const saving = { ...kit, save: async (action: string, args: Record<string, unknown>) => { saves.push([action, args]); return {}; } } as unknown as OnboardingKit;
  const K1 = "c7d00000-0000-4000-8000-0000000000b1", K2 = "C7D00000-0000-4000-8000-0000000000B2";
  await onboardingHandlers(noWrites, { team: [{ name: "Ann", id: K1 }], known: [K1, K2] }, "u", saving).handlers.setup_save_team();
  assertEquals((saves[0][1].p_input as { known: unknown }).known, [K1, K2]);
  await onboardingHandlers(noWrites, { team: [{ name: "Ann" }] }, "u", saving).handlers.setup_save_team();
  assertEquals((saves[1][1].p_input as { known: unknown }).known, [], "absent: nobody is switched off");
  // every active member the screen loaded, more than 50 too (a business can have more, added in the CRM), up to the
  // read's own bound (CodeAnt on #840: a removed member past the 50th was never switched off)
  const many = Array.from({ length: KNOWN_LIMIT }, (_, i) => `c7d00000-0000-4000-8000-${String(i).padStart(12, "0")}`);
  await onboardingHandlers(noWrites, { team: [{ name: "Ann" }], known: many }, "u", saving).handlers.setup_save_team();
  assertEquals((saves[2][1].p_input as { known: unknown[] }).known.length, KNOWN_LIMIT);
  for (const known of [["not-a-uuid"], [K1, 7], "x", Array.from({ length: KNOWN_LIMIT + 1 }, () => K1)]) {
    await assertRejects(() => onboardingHandlers(noWrites, { team: [{ name: "Ann" }], known }, "u", saving).handlers.setup_save_team(),
      InputError, "Reload the page and try again. Nothing was saved.");
  }
  assertEquals(saves.length, 3, "a refused list saved nothing");
});

// the setup read loads at most KNOWN_LIMIT active members, so "known" always fits the save; past it the screen is told
// (teamMore) and shows only the first KNOWN_LIMIT (CodeAnt on #840)
Deno.test("the setup read loads the active team up to its bound and says when there are more", async () => {
  // a stand in for PostgREST: at most maxRows rows whatever the limit (max_rows), and the exact count when asked for
  const read = (rows: number, maxRows = 1000) => {
    const limits: number[] = [];
    const chain = (table: string): Record<string, unknown> => {
      const data = table === "staff_members" ? Array.from({ length: rows }, (_, i) => ({ id: `m${i}`, name: `P${i}` })) : [];
      let counted = false;
      const q: Record<string, unknown> = {
        select: (_c: string, o?: { count?: string }) => { counted = o?.count === "exact"; return q; }, eq: () => q, neq: () => q, order: () => q,
        limit: (n: number) => { limits.push(n); return q; },
        maybeSingle: async () => ({ data: null, error: null }),
        then: (ok: (v: unknown) => unknown) => Promise.resolve({
          data: table === "staff_members" ? data.slice(0, Math.min(limits.at(-1) ?? data.length, maxRows)) : data,
          count: counted ? data.length : null, error: null,
        }).then(ok),
      };
      return q;
    };
    return { admin: { from: chain } as unknown as SupabaseClient, limits };
  };
  const over = read(KNOWN_LIMIT + 5);
  const a = await loadOnboarding(over.admin, B, {});
  assertEquals([a.team.length, a.teamMore], [KNOWN_LIMIT, true]);
  const b = await loadOnboarding(read(60).admin, B, {});
  assertEquals([b.team.length, b.teamMore], [60, false]);
  const exact = await loadOnboarding(read(KNOWN_LIMIT).admin, B, {});
  assertEquals([exact.team.length, exact.teamMore], [KNOWN_LIMIT, false]);
  // CodeAnt on #840 (4935329898): PostgREST answers at most max_rows rows (1000, web/supabase/config.toml) whatever the
  // limit asks for, so "more" comes from the exact count, never from one row past the bound; a lower max_rows (here 400)
  // shows part of the team and says so, so the screen saves nothing
  const one = await loadOnboarding(read(KNOWN_LIMIT + 1).admin, B, {});
  assertEquals([one.team.length, one.teamMore], [KNOWN_LIMIT, true]);
  const low = await loadOnboarding(read(600, 400).admin, B, {});
  assertEquals([low.team.length, low.teamMore], [400, true]);
});
// CodeAnt on #852 (onboarding.ts:135): a refused service is named by its place on the screen's list, though wholly empty
// rows before it are skipped on the way; and a service that isn't an object reaches the database (which refuses it,
// SERVICE_NAME_REQUIRED), never silently dropped
Deno.test("hours and services: a refusal names the screen's row, and a service that isn't an object is not dropped", async () => {
  const sent: unknown[][] = [];
  const refusing = { ...kit, save: async (_a: string, args: unknown) => {
    const services = ((args as { p_input: { knowledge: { services: unknown[] } } }).p_input.knowledge.services);
    sent.push(services);
    throw Object.assign(new Error("SERVICE_NAME_REQUIRED"), { service: 1 });
  } } as unknown as OnboardingKit;
  const e = await assertRejects(() => onboardingHandlers(noWrites, { operations: { hours: {}, services: [{ name: "" }, { name: "Cut" }, { name: "", price: "$5" }] } }, "u", refusing)
    .handlers.setup_save_operations()) as { service?: number };
  assertEquals(sent[0].length, 2, "the wholly empty first row is skipped");
  assertEquals(e.service, 2, "the database's place 1 is the screen's row 2");
  await assertRejects(() => onboardingHandlers(noWrites, { operations: { hours: {}, services: [{ name: "Cut" }, "free text", 7, null, ["x"], true] } }, "u", refusing)
    .handlers.setup_save_operations());
  assertEquals(sent[1], [{ name: "Cut", description: "", price: "", duration: "" }, "free text", 7, null, ["x"], true]);
});
// CodeAnt on #852 (onboarding.ts:140, :146): a service whose name, description, price or length isn't text ({ price:
// 123 }, { name: "Cut", duration: 30 }) is refused (INVALID_INPUT, naming the screen's row), nothing saved: the database
// would read a number as its digits and keep it, so it is refused here, never skipped as blank nor stored as a number
Deno.test("hours and services: a service with fields that aren't text is refused, naming its row", async () => {
  const sent: unknown[] = [];
  const saving = { ...kit, save: async (_a: string, args: unknown) => { sent.push(args); return {}; } } as unknown as OnboardingKit;
  for (const bad of [{ price: 123 }, { name: "Cut", duration: 30 }, { name: 7 }]) {
    const e = await assertRejects(() => onboardingHandlers(noWrites, { operations: { hours: {}, services: [{ name: "" }, { name: "Trim" }, bad] } }, "u", saving)
      .handlers.setup_save_operations(), InputError) as { code?: string; service?: number };
    assertEquals([e.code, e.service], ["INVALID_INPUT", 2]);
  }
  assertEquals(sent.length, 0, "nothing reached the database");
});
// CodeAnt on #852 (onboarding.ts:130, :155): services sent but not a list, or a booking sent but not an object, is a
// malformed request, refused in words with nothing saved; never read as no services or the default booking
Deno.test("hours and services: services that aren't a list, or a booking that isn't an object, are refused", async () => {
  const saves: unknown[] = [];
  const saving = { ...kit, save: async (_a: string, args: unknown) => { saves.push(args); return {}; } } as unknown as OnboardingKit;
  for (const services of ["Cut", 3, { name: "Cut" }, true]) {
    const e = await assertRejects(() => onboardingHandlers(noWrites, { operations: { hours: {}, services } }, "u", saving).handlers.setup_save_operations(), InputError);
    assertEquals((e as { code?: string }).code, "INVALID_INPUT");
  }
  for (const booking of ["yes", 60, [30], true]) {
    await assertRejects(() => onboardingHandlers(noWrites, { operations: { hours: {}, services: [], booking } }, "u", saving).handlers.setup_save_operations(), InputError);
  }
  assertEquals(saves.length, 0, "nothing reached the database");
  // absent (or null) stays as before: no services, and the step's default booking
  await onboardingHandlers(noWrites, { operations: { hours: {}, services: null, booking: null } }, "u", saving).handlers.setup_save_operations();
  await onboardingHandlers(noWrites, { operations: { hours: {} } }, "u", saving).handlers.setup_save_operations();
  assertEquals(saves.length, 2);
});
