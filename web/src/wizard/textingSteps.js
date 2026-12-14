// Create a business, step 3's Texting registration (D-303; approved mock-up create-texting): what the screen shows,
// worked out from what the server saved (texting_registration_details, texting_registrations). Pure.

export const emptyTexting = () => ({ businessType: "", taxId: "", useCases: ["appointments", "replies", "missed_calls"], optIn: "", sampleText: "" });

// name: the business's name; with nothing saved the wording is written in here, as the data loads, so opening the step
// is never an unsaved change
export function textingFromServer(texting, name = "The business") {
  const d = texting?.details;
  if (!d) return { ...emptyTexting(), optIn: defaultOptIn(name), sampleText: defaultSample(name) };
  return { businessType: d.business_type ?? "", taxId: d.tax_id ?? "", useCases: Array.isArray(d.use_cases) ? d.use_cases : [],
    optIn: d.opt_in ?? "", sampleText: d.sample_text ?? "" };
}

// written for the business (the phone networks want the business named and a way to stop)
export const defaultOptIn = (name) => `Customers call or text ${name}, or book online and tick the text box. Every text names the business and says how to stop.`;
export const defaultSample = (name) => `${name}: your appointment is tomorrow at 9:00 AM. Reply STOP to opt out.`;

// the 6 stages, [title, detail, state] with state done, current, attention or todo (words, never only a colour: UX-14)
export function textingStages(details, registration) {
  const asked = details?.request_status;
  const reg = registration?.status ?? "not_started";
  const declined = asked === "declined";
  const approvedToSubmit = asked === "approved_to_submit";
  const networksApproved = approvedToSubmit && reg === "approved";
  const rejected = approvedToSubmit && reg === "rejected";
  return [
    ["Details collected", "Legal name, tax ID, address, website, what texts are sent", asked && !declined ? "done" : "current"],
    ["Approved to submit", declined ? `Declined: ${details.decline_reason ?? ""}` : "A second Zella Voice owner checks the details and the Telnyx fees",
      approvedToSubmit ? "done" : declined ? "attention" : asked === "waiting_approval" ? "current" : "todo"],
    ["Brand approved", rejected ? `Rejected: ${registration.rejection_reason ?? ""}` : "The phone networks check the business is real; usually a few days",
      networksApproved ? "done" : rejected ? "attention" : approvedToSubmit ? "current" : "todo"],
    ["Campaign approved", "What the business texts about, how customers agree, sample texts", networksApproved ? "done" : "todo"],
    ["Number added to the campaign", "Automatic once the campaign is approved", networksApproved ? "done" : "todo"],
    ["Texting ready", "Texts can be switched on for this business", networksApproved ? "done" : "todo"],
  ];
}
