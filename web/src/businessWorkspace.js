// Shared helpers for a business workspace: its words and receptionist status.

const FALLBACK_TERMS = {
  customer: "Customer", customers: "Customers", appointment: "Appointment",
  appointments: "Appointments", staff: "Staff member", staff_plural: "Staff",
  service: "Service", services: "Services", job: "Job", jobs: "Jobs",
};

// term("customers") → "Patients" for a dental clinic, "Customers" for a plumber.
export function makeTerm(workspace) {
  return (key) => workspace?.terminology?.[key] || FALLBACK_TERMS[key] || key;
}

// stop: zella_payment_stop_state (R12e). While the failed payment stop is enforced the receptionist isn't answering, so
// it never reads as Online (UX-1, NN-11). Nor while the stop isn't known: null before the first answer reads as
// "Checking…", and a failed or out of date read as "Status unknown" (CodeAnt on #683; wording: coordinator, option A).
export function receptionistState(workspace, stop) {
  if (stop?.paused) {
    return { label: "Paused for payment", tone: "warning", live: false, note: "Calls are being forwarded to your own phone until the plan is paid." };
  }
  const status = workspace.receptionist?.status;
  if (status === "active" && workspace.phone_connected) {
    if (!stop) return { label: "Checking…", tone: "", live: false, note: "" };
    if (stop.unknown || stop.stale) return { label: "Status unknown", tone: "", live: false, note: "We couldn't check the payment status." };
    return { label: "Online", tone: "success", live: true };
  }
  if (status === "paused") return { label: "Paused", tone: "warning", live: false };
  return { label: "Not live yet", tone: "", live: false };
}
