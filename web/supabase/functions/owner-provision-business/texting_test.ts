// Step 3's Texting registration save (D-303): the request carries only the fields the database checks, trimmed and
// capped, and the database decides (sql/zella_texting_details.sql).
import { assertEquals } from "jsr:@std/assert@1";
import { cleanTexting } from "./texting.ts";

Deno.test("only the registration's own fields go to the database, trimmed and capped", () => {
  const out = cleanTexting({ businessType: " llc ", taxId: " 12-3456789 ", useCases: ["appointments", 3, "replies"], optIn: "x".repeat(600),
    sampleText: " Hi STOP ", askToSubmit: true, extra: "dropped" });
  assertEquals(out, { business_type: "llc", tax_id: "12-3456789", use_cases: ["appointments", "replies"], opt_in: "x".repeat(500),
    sample_text: "Hi STOP", ask_to_submit: true, ein_confirmed: false });
});

Deno.test("asking to submit is only an explicit true", () => {
  assertEquals(cleanTexting({ askToSubmit: "yes" }).ask_to_submit, false);
  assertEquals(cleanTexting({}).use_cases, []);
});

// CodeAnt 4921287754: setup_load and business_detail are read with businesses.view, so the saved tax ID (EIN) goes out
// only as whether one is saved and its last 4 digits, for every reader; the full number stays in the database.
import type { SupabaseClient } from "@supabase/supabase-js";
import { loadTexting, taxIdView, withTaxIdChoice } from "./texting.ts";

const B = "11111111-1111-4111-8111-111111111111";
type Answer = { data?: unknown; error?: { code?: string; message?: string } | null };
function reader(answers: Record<string, Answer>) {
  const reads: [string, string][] = [];
  const from = (table: string) => {
    let cols = "";
    const q = {
      select: (c: string) => { cols = c; reads.push([table, c]); return q; },
      eq: () => q,
      maybeSingle: async () => ({ data: answers[table]?.data ?? null, error: answers[table]?.error ?? null }),
    };
    void cols;
    return q;
  };
  return { client: { from } as unknown as SupabaseClient, reads };
}

Deno.test("the tax ID is shown only as saved or not and its last 4 digits", () => {
  assertEquals(taxIdView({ business_type: "llc", tax_id: "12-3456789" }), { business_type: "llc", tax_id_saved: true, tax_id_last4: "6789" });
  assertEquals(taxIdView({ business_type: "sole_proprietor", tax_id: null }), { business_type: "sole_proprietor", tax_id_saved: false, tax_id_last4: null });
  assertEquals(taxIdView(null), null);
});

Deno.test("the setup read never returns the full tax ID", async () => {
  const r = reader({ texting_registration_details: { data: { business_type: "llc", tax_id: "12-3456789", use_cases: ["replies"] } },
    texting_registrations: { data: { status: "not_started" } } });
  const out = await loadTexting(r.client, B);
  assertEquals(JSON.stringify(out).includes("3456789"), false);
  assertEquals(out?.details, { business_type: "llc", tax_id_saved: true, tax_id_last4: "6789", use_cases: ["replies"] });
  assertEquals(out?.registration, { status: "not_started" });
});

// CodeAnt 4921287764: texting_registrations is older than the details file, so the form (whose save needs that file) is
// offered only when the details table can be read
Deno.test("texting is unavailable unless the details table can be read", async () => {
  const missing = { code: "PGRST205", message: "Could not find the table 'public.texting_registration_details'" };
  assertEquals(await loadTexting(reader({ texting_registration_details: { error: missing }, texting_registrations: { data: { status: "approved" } } }).client, B), null);
  assertEquals(await loadTexting(reader({ texting_registration_details: { error: missing }, texting_registrations: { error: { code: "42P01" } } }).client, B), null);
  // nothing saved yet, table there: the form is offered
  assertEquals(await loadTexting(reader({ texting_registrations: { error: { code: "42P01" } } }).client, B), { details: null, registration: null });
});

// the database keeps the saved tax ID itself, under its row lock (sql/zella_texting_details.sql): the edge sends
// keep_tax_id instead of reading the saved one and sending it back, so a replace made meanwhile is never undone
Deno.test("a save without a new tax ID asks the database to keep the saved one", () => {
  const kept = withTaxIdChoice(cleanTexting({ businessType: "llc", taxId: "" }));
  assertEquals(kept.keep_tax_id, true);
  assertEquals("tax_id" in kept, false);
  // the masked value the screen shows is not a new tax ID either
  assertEquals(withTaxIdChoice(cleanTexting({ taxId: "•••••6789" })).keep_tax_id, true);
  assertEquals(withTaxIdChoice(cleanTexting({ taxId: "**-***6789" })).keep_tax_id, true);
  // text with no digits (a stray hyphen or spaces) is not a new tax ID either, so it never clears the saved one
  for (const taxId of ["-", " - ", "--", "  "]) assertEquals(withTaxIdChoice(cleanTexting({ taxId })).keep_tax_id, true, taxId);
  // a new one replaces it
  const fresh = withTaxIdChoice(cleanTexting({ taxId: "98-7654321" }));
  assertEquals([fresh.keep_tax_id, fresh.tax_id], [false, "98-7654321"]);
});

Deno.test("the function reads texting through loadTexting and saves through withTaxIdChoice", () => {
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  assertEquals(src.includes('from("texting_registration_details")'), false);
  assertEquals(/texting: await loadTexting\(admin, businessId\)/.test(src), true);
  assertEquals(/save\("setup_save_texting", \{ p_business_id: businessId, p_input: withTaxIdChoice\(cleanTexting\(/.test(src), true);
});

// CodeAnt 4921442135: a details read that fails (the table is there) is not "nothing saved yet": the screen must not show
// a blank form that a save would write over the saved details with
Deno.test("a failed details read says so, apart from a missing table and from nothing saved", async () => {
  const out = await loadTexting(reader({ texting_registration_details: { error: { code: "57014", message: "statement timeout" } },
    texting_registrations: { data: { status: "approved" } } }).client, B);
  assertEquals(out, { readFailed: true, details: null, registration: null });
  assertEquals(await loadTexting(reader({ texting_registration_details: { error: { code: "42P01" } } }).client, B), null);
  assertEquals((await loadTexting(reader({}).client, B))?.readFailed, undefined);
});

// CodeAnt nitpick on #837: the answer to asking to submit names who asked (the admin the save ran for), so the screen
// never takes it from its own lookup
Deno.test("asking to submit answers with who asked", () => {
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  const at = src.indexOf("setup_save_texting: async () => {");
  const body = src.slice(at, src.indexOf("setup_save_modules:", at));
  assertEquals(/r\?\.requestStatus === "waiting_approval" \? \{ \.\.\.r, requestedBy: user\.id \} : r/.test(body), true);
});

// CodeAnt on #837 (texting.ts ~47): a failed read of the phone networks' status is not "no status": an approved or
// declined registration would show as pending. It is told apart like a failed details read; a missing table stays "none"
Deno.test("a failed registration status read says so", async () => {
  const out = await loadTexting(reader({ texting_registration_details: { data: { business_type: "llc" } },
    texting_registrations: { error: { code: "57014", message: "statement timeout" } } }).client, B);
  assertEquals(out, { readFailed: true, details: null, registration: null });
  assertEquals((await loadTexting(reader({ texting_registrations: { error: { code: "42P01" } } }).client, B))?.readFailed, undefined);
});

// Owner, 15 Dec 2026 (D-304): a new tax ID goes with the admin's tick that it is the business's EIN, not a personal
// Social Security number (ein_confirmed); a kept one needs no new tick; a sole proprietor sends no tax ID and keeps none
Deno.test("the EIN tick goes with a new tax ID only, and a sole proprietor sends no tax ID at all", () => {
  const fresh = withTaxIdChoice(cleanTexting({ businessType: "llc", taxId: "98-7654321", einConfirmed: true }));
  assertEquals([fresh.tax_id, fresh.keep_tax_id, fresh.ein_confirmed], ["98-7654321", false, true]);
  assertEquals(withTaxIdChoice(cleanTexting({ businessType: "llc", taxId: "98-7654321" })).ein_confirmed, false);
  assertEquals(withTaxIdChoice(cleanTexting({ businessType: "llc", taxId: "98-7654321", einConfirmed: "yes" })).ein_confirmed, false);
  const kept = withTaxIdChoice(cleanTexting({ businessType: "llc", taxId: "", einConfirmed: true }));
  assertEquals([kept.keep_tax_id, "tax_id" in kept, "ein_confirmed" in kept], [true, false, false]);
  for (const taxId of ["98-7654321", "", "•••••6789"]) {
    const sole = withTaxIdChoice(cleanTexting({ businessType: "sole_proprietor", taxId, einConfirmed: true }));
    assertEquals([sole.keep_tax_id, "tax_id" in sole, "ein_confirmed" in sole], [false, false, false], taxId);
  }
});
