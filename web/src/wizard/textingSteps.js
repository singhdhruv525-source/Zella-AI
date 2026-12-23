// Create a business, step 3's Texting registration (D-303; approved mock-up create-texting): what the screen shows,
// worked out from what the server saved (texting_registration_details, texting_registrations). Pure.

export const emptyTexting = () => ({ businessType: "", taxId: "", useCases: ["appointments", "replies", "missed_calls"], optIn: "", sampleText: "" });

// name: the business's name; with nothing saved the wording is written in here, as the data loads, so opening the step
// is never an unsaved change
export function textingFromServer(texting, name = "The business") {
  const d = texting?.details;
  if (!d) return { ...emptyTexting(), optIn: defaultOptIn(name), sampleText: defaultSample(name) };
  // the tax ID is never on the form: the server sends only whether one is saved and its last 4 digits (savedTaxIdWords),
  // and an empty one keeps the saved one (CodeAnt 4921287754)
  return { businessType: d.business_type ?? "", taxId: "", useCases: Array.isArray(d.use_cases) ? d.use_cases : [],
    optIn: d.opt_in ?? "", sampleText: d.sample_text ?? "" };
}

// "Saved, ending 6789", or null when no tax ID is saved
export const savedTaxIdWords = (details) => (details?.tax_id_saved && details.tax_id_last4 ? `Saved, ending ${details.tax_id_last4}` : null);

// What asking to submit saved: the details as the server now has them (a new tax ID only by its last 4 digits) and the
// saved snapshot, which is what was sent, holding no tax ID once it is saved. Nothing here is for the fields on screen:
// they keep what is there now (keepTyped; CodeAnt 4921743671).
export function afterAsk(info, sent, answer) {
  const digits = String(sent.taxId ?? "").replace(/\D/g, "");
  // who asked is the server's answer (the admin the save ran for), never the screen's own lookup (CodeAnt on #837)
  const details = { ...(info?.details ?? {}), request_status: answer?.requestStatus, requested_by: answer?.requestedBy ?? null,
    ...(digits ? { tax_id_saved: true, tax_id_last4: digits.slice(-4) } : {}) };
  return { info: { ...(info ?? {}), details }, saved: { ...sent, taxId: "" } };
}

// What a waiting request shows to the signed in admin (me: undefined while the lookup runs, null when it failed): the
// decision only to a known admin who isn't the one who asked; the database refuses the one who asked either way.
// null when nothing waits for a decision.
export function decisionView(details, me) {
  if (details?.request_status !== "waiting_approval") return null;
  if (me === undefined) return "checking";
  if (!me || !details.requested_by) return "unknown";
  return me === details.requested_by ? "asker" : "decide";
}

// The fields on screen after a successful ask: what is there now, never the values captured when it was sent. Only a tax
// ID that is the one just saved leaves the form, as it is shown masked from now on.
export const keepTyped = (current, sent) => ({ ...current, taxId: current.taxId === sent.taxId ? "" : current.taxId });

// The step's server state after asking or deciding, on the screen and in what the wizard counts as saved, so neither
// leaves unsaved changes (a draft save after asking is refused as TEXTING_REQUEST_OPEN). texting: the form, when it was
// saved too.
export const textingCommitted = (snapshot, info, texting) => ({ ...snapshot, textingInfo: info, ...(texting ? { texting } : {}) });

// written for the business (the phone networks want the business named and a way to stop)
export const defaultOptIn = (name) => `Customers call or text ${name}, or book online and tick the text box. Every text names the business and says how to stop.`;
export const defaultSample = (name) => `${name}: your appointment is tomorrow at 9:00 AM. Reply STOP to opt out.`;

// What the database still needs before it lets the details be asked to submit, in its own order and names
// (zella_setup_save_texting, TEXTING_DETAILS_INCOMPLETE): the saved details (details, from the server, the tax ID only as
// saved or not) and the business from step 1
const blank = (v) => !String(v ?? "").trim();
export function missingTextingDetails(details, business) {
  const d = details ?? {}, b = business ?? {};
  const out = [];
  if (blank(b.legalName)) out.push("legal_name");
  if ([b.addressLine1, b.city, b.state, b.postalCode].some(blank)) out.push("address");
  if (blank(d.business_type)) out.push("business_type");
  if (d.business_type !== "sole_proprietor" && !d.tax_id_saved) out.push("tax_id");
  if (!Array.isArray(d.use_cases) || d.use_cases.length === 0) out.push("use_cases");
  if (blank(d.opt_in)) out.push("opt_in");
  if (blank(d.sample_text)) out.push("sample_text");
  return out;
}

// the 6 stages, [title, detail, state] with state done, current, attention or todo (words, never only a colour: UX-14).
// Details collected is done once asked (waiting or approved), or for a saved draft with every detail the database needs
// (CodeAnt on #837); business: step 1's answers
export function textingStages(details, registration, business = null) {
  const asked = details?.request_status;
  const reg = registration?.status ?? "not_started";
  const declined = asked === "declined";
  const approvedToSubmit = asked === "approved_to_submit";
  const networksApproved = approvedToSubmit && reg === "approved";
  const rejected = approvedToSubmit && reg === "rejected";
  return [
    ["Details collected", "Legal name, tax ID, address, website, what texts are sent",
      ["waiting_approval", "approved_to_submit"].includes(asked) || (asked === "draft" && missingTextingDetails(details, business).length === 0) ? "done" : "current"],
    ["Approved to submit", declined ? `Declined: ${details.decline_reason ?? ""}` : "A second Zella Voice owner checks the details and the Telnyx fees",
      approvedToSubmit ? "done" : declined ? "attention" : asked === "waiting_approval" ? "current" : "todo"],
    ["Brand approved", rejected ? `Rejected: ${registration.rejection_reason ?? ""}` : "The phone networks check the business is real; usually a few days",
      networksApproved ? "done" : rejected ? "attention" : approvedToSubmit ? "current" : "todo"],
    ["Campaign approved", "What the business texts about, how customers agree, sample texts", networksApproved ? "done" : "todo"],
    ["Number added to the campaign", "Automatic once the campaign is approved", networksApproved ? "done" : "todo"],
    ["Texting ready", "Texts can be switched on for this business", networksApproved ? "done" : "todo"],
  ];
}

// Review's Texting registration row, from what the server says (textingInfo) and step 1's business: done once a request
// is waiting or approved, or a saved draft has every detail the database needs (missingTextingDetails), the same rule as
// the step's Details collected (CodeAnt on #837); never when the details couldn't be read; null when texting
// registration isn't on this server
const REQUEST_WORDS = { draft: "Details saved, not asked to submit yet", waiting_approval: "Waiting for a second Zella Voice owner",
  approved_to_submit: "Approved to submit to the phone networks", declined: "Declined: change the details and ask again" };
export function textingRow(info, business = null) {
  if (!info) return null;
  const status = info.details?.request_status;
  const complete = status === "draft" && missingTextingDetails(info.details, business).length === 0;
  const ok = !info.readFailed && (["waiting_approval", "approved_to_submit"].includes(status) || complete);
  return { key: "texting", title: "Texting registration", ok, required: false,
    detail: info.readFailed ? "The details couldn't be read"
      : status === "draft" && !complete ? "Details saved, some still missing" : REQUEST_WORDS[status] ?? "Not started" };
}

// The tax ID guard (owner, 15 Dec 2026, D-304). A new tax ID has digits and no mask (as the edge function reads it);
// it needs the admin's tick that it is the business's EIN, not a personal Social Security number. A kept one needs no
// new tick, and a sole proprietor never has the field: none is sent for them.
export const newTaxId = (taxId) => /\d/.test(String(taxId ?? "")) && !/[•*]/.test(String(taxId));
export const taxIdShown = (businessType) => businessType !== "sole_proprietor";
export function textingTaxProblem(value) {
  if (!taxIdShown(value?.businessType) || !newTaxId(value?.taxId) || value.einConfirmed === true) return "";
  return "Tick to confirm this is the business's EIN, not a personal Social Security number.";
}
