// Step 3's Texting registration save (D-303): the request carries only the fields the database checks, trimmed and
// capped, and the database decides (sql/zella_texting_details.sql).
import { assertEquals } from "jsr:@std/assert@1";
import { cleanTexting } from "./texting.ts";

Deno.test("only the registration's own fields go to the database, trimmed and capped", () => {
  const out = cleanTexting({ businessType: " llc ", taxId: " 12-3456789 ", useCases: ["appointments", 3, "replies"], optIn: "x".repeat(600),
    sampleText: " Hi STOP ", askToSubmit: true, extra: "dropped" });
  assertEquals(out, { business_type: "llc", tax_id: "12-3456789", use_cases: ["appointments", "replies"], opt_in: "x".repeat(500),
    sample_text: "Hi STOP", ask_to_submit: true });
});

Deno.test("asking to submit is only an explicit true", () => {
  assertEquals(cleanTexting({ askToSubmit: "yes" }).ask_to_submit, false);
  assertEquals(cleanTexting({}).use_cases, []);
});

// CodeAnt 4921287754: setup_load and business_detail are read with businesses.view, so the saved tax ID (EIN) goes out
// only as whether one is saved and its last 4 digits, for every reader; the full number stays in the database.
import type { SupabaseClient } from "@supabase/supabase-js";
import { keepSavedTaxId, loadTexting, taxIdView } from "./texting.ts";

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

Deno.test("a save without a new tax ID keeps the saved one", async () => {
  const saved = reader({ texting_registration_details: { data: { tax_id: "12-3456789" } } });
  const input = cleanTexting({ businessType: "llc", taxId: "" });
  assertEquals((await keepSavedTaxId(saved.client, B, input)).tax_id, "12-3456789");
  // the masked value the screen shows is not a new tax ID either
  assertEquals((await keepSavedTaxId(saved.client, B, cleanTexting({ taxId: "•••••6789" }))).tax_id, "12-3456789");
  assertEquals((await keepSavedTaxId(saved.client, B, cleanTexting({ taxId: "**-***6789" }))).tax_id, "12-3456789");
  // a new one replaces it, without reading the saved one
  const fresh = reader({ texting_registration_details: { data: { tax_id: "12-3456789" } } });
  assertEquals((await keepSavedTaxId(fresh.client, B, cleanTexting({ taxId: "98-7654321" }))).tax_id, "98-7654321");
  assertEquals(fresh.reads, []);
  // nothing saved: the empty value goes to the database, which decides
  assertEquals((await keepSavedTaxId(reader({}).client, B, input)).tax_id, "");
});

Deno.test("a failed read of the saved tax ID saves nothing", async () => {
  const broken = reader({ texting_registration_details: { error: { code: "XX000", message: "boom" } } });
  let threw = false;
  try { await keepSavedTaxId(broken.client, B, cleanTexting({ taxId: "" })); } catch { threw = true; }
  assertEquals(threw, true);
});

Deno.test("the function reads texting through loadTexting and saves through keepSavedTaxId", () => {
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  assertEquals(src.includes('from("texting_registration_details")'), false);
  assertEquals(/texting: await loadTexting\(admin, businessId\)/.test(src), true);
  assertEquals(/save\("setup_save_texting", \{ p_business_id: businessId, p_input: await keepSavedTaxId\(adminClient, businessId, cleanTexting\(/.test(src), true);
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
