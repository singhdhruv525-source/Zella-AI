// Shared helpers for a business workspace: its words and receptionist status.

const FALLBACK_TERMS = {
  customer: "Customer", customers: "Customers", appointment: "Appointment",
  appointments: "Appointments", staff: "Staff member", staff_plural: "Staff",
  service: "Service", services: "Services", job: "Job", jobs: "Jobs",
  booking: "Appointment", bookings: "Appointments", lead: "Lead", leads: "Leads",
  plan: "Recurring visit", plans: "Recurring visits",
};

const word = (map, key) => {
  const v = map?.[key];
  return typeof v === "string" && v.trim() ? v : null;
};

// term("customers") → "Patients" for a dental clinic, "Customers" for a plumber. The business's own override wins,
// then the industry's word, then the generic word; never undefined.
export function makeTerm(workspace) {
  return (key) => word(workspace?.terminology_overrides, key) ?? word(workspace?.terminology, key) ?? FALLBACK_TERMS[key] ?? key;
}

// The same word for use mid sentence ("Book a reservation"): first letter lowered, unless it starts with an acronym
// such as HVAC.
export function termSentence(term) {
  return (key) => {
    const w = term(key);
    return /^[A-Z]{2,}\b/.test(w) ? w : w.charAt(0).toLowerCase() + w.slice(1);
  };
}

export function receptionistState(workspace) {
  const status = workspace.receptionist?.status;
  if (status === "active" && workspace.phone_connected) return { label: "Online", tone: "success", live: true };
  if (status === "paused") return { label: "Paused", tone: "warning", live: false };
  return { label: "Not live yet", tone: "", live: false };
}
