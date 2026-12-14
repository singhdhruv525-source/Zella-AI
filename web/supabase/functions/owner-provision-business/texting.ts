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
  };
}
