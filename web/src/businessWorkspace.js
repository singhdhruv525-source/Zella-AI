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
// it never reads as Online (UX-1, NN-11).
export function receptionistState(workspace, stop) {
  if (stop?.paused) {
    // calls go to the business's fallback number (D-76); no money or billing words below admin (D-152)
    return ["owner", "admin"].includes(workspace?.role)
      ? { label: "Paused for payment", tone: "warning", live: false, note: "Calls are going to your fallback number until the plan bill is paid." }
      : { label: "Service paused", tone: "warning", live: false, note: "Calls are going to the business's fallback number." };
  }
  const status = workspace.receptionist?.status;
  if (status === "active" && workspace.phone_connected) return { label: "Online", tone: "success", live: true };
  if (status === "paused") return { label: "Paused", tone: "warning", live: false };
  return { label: "Not live yet", tone: "", live: false };
}
