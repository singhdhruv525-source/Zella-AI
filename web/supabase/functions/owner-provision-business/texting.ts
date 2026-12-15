// Create Business step 3, Texting registration (D-303; approved mock-up create-texting): the details the US phone
// networks need, saved by zella_setup_save_texting, which checks them and, when asked, locks them for a second Zella
// Voice owner's decision (sql/zella_texting_details.sql). Nothing here is sent to Telnyx.
type Json = Record<string, unknown>;
const text = (v: unknown, max: number) => (typeof v === "string" ? v.trim().slice(0, max) : "");

export function cleanTexting(input: Json) {
  return {
    business_type: text(input.businessType, 40),
    tax_id: text(input.taxId, 20),
    use_cases: (Array.isArray(input.useCases) ? input.useCases : []).filter((u): u is string => typeof u === "string").slice(0, 10),
    opt_in: text(input.optIn, 500),
    sample_text: text(input.sampleText, 320),
    ask_to_submit: input.askToSubmit === true,
    // the admin's tick that a new tax ID is the business's EIN, not a personal Social Security number (D-304)
    ein_confirmed: input.einConfirmed === true,
  };
}

// The setup reads (setup_load, business_detail) need only businesses.view, so the saved tax ID (EIN) leaves the server
// only as whether one is saved and its last 4 digits, for every reader (PRV-2; CodeAnt 4921287754). The screen shows
// "Saved, ending 6789" with a way to replace it; a save without a new one keeps it (withTaxIdChoice, keep_tax_id).
export function taxIdView(details: Json | null): Json | null {
  if (!details) return null;
  const { tax_id, ...rest } = details;
  const digits = typeof tax_id === "string" ? tax_id.replace(/\D/g, "") : "";
  return { ...rest, tax_id_saved: digits.length > 0, tax_id_last4: digits ? digits.slice(-4) : null };
}

// step 3's texting registration (D-303): the saved details and the phone networks' status. null (the form isn't offered)
// unless the details table exists; { readFailed: true } when it is there but couldn't be read: texting_registrations is older than sql/zella_texting_details.sql, whose save
// function the form needs (CodeAnt 4921287764).
// deno-lint-ignore no-explicit-any
export async function loadTexting(admin: any, businessId: string) {
  const [details, registration] = await Promise.all([
    admin.from("texting_registration_details")
      .select("business_type, tax_id, use_cases, opt_in, sample_text, request_status, requested_by, requested_at, decided_at, decline_reason")
      .eq("business_id", businessId).maybeSingle(),
    admin.from("texting_registrations").select("status, submitted_at, approved_at, rejected_at, rejection_reason").eq("business_id", businessId).maybeSingle(),
  ]);
  if (details.error) {
    // the file isn't applied: the screen says it can't be set up yet
    if (["42P01", "PGRST205"].includes(details.error.code ?? "")) return null;
    // the table is there but the read failed: never "nothing saved yet", so the screen shows no form a save would write
    // over the saved details with (CodeAnt 4921442135)
    console.error("Texting details read failed", details.error);
    return { readFailed: true, details: null, registration: null };
  }
  // the networks' status: a missing table is "none yet"; any other failed read is told apart, never shown as no status
  // (an approved or declined registration would look pending; CodeAnt on #837)
  if (registration.error && !["42P01", "PGRST205"].includes(registration.error.code ?? "")) {
    console.error("Texting registration read failed", registration.error);
    return { readFailed: true, details: null, registration: null };
  }
  return { details: taxIdView(details.data ?? null), registration: registration.error ? null : registration.data ?? null };
}

// The screen never holds the saved tax ID, so it sends none (or the masked one) when it isn't being replaced. The
// database keeps the saved one itself, under the row lock its save takes (keep_tax_id, sql/zella_texting_details.sql),
// so a replace made at the same moment is never undone by sending an old value back.
const MASKED = /[•*]/;
export function withTaxIdChoice(input: Json): Json {
  const { tax_id, ein_confirmed, ...rest } = input;
  // a sole proprietor registers without a tax ID: none is sent and none is kept (owner, 15 Dec 2026, D-304)
  if (input.business_type === "sole_proprietor") return { ...rest, keep_tax_id: false };
  // a new tax ID has digits and no mask, and goes with the EIN tick; anything else (empty, masked, a stray hyphen)
  // keeps the saved one, which needs no new tick (CodeAnt on #837; D-304)
  if (typeof tax_id === "string" && /\d/.test(tax_id) && !MASKED.test(tax_id)) return { ...rest, tax_id, ein_confirmed, keep_tax_id: false };
  return { ...rest, keep_tax_id: true };
}
