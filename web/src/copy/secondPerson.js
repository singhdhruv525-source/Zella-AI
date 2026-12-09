// The words for a request that waits for a second person (owner decisions R1 and R2), defined once and reused on Users
// and access, Platform roles, Live switches and AI providers (BRD-4). A state always has its word (UX-14).

export const REQUEST_STATUS = {
  requested: { text: "Waiting for a second person", tone: "warning" },
  applied: { text: "Approved and applied", tone: "success" },
  rejected: { text: "Rejected", tone: "danger" },
  cancelled: { text: "Cancelled", tone: "" },
  expired: { text: "Expired, nothing changed", tone: "" },
};

export const requestStatus = (status) => REQUEST_STATUS[status] ?? { text: "Unknown state", tone: "" };

// Why the person looking can't decide a waiting request themselves.
export function whyNotYou(row, approver) {
  if (row.status !== "requested") return "";
  if (row.mine) return "You asked for this, so someone else decides it.";
  if (!approver) return "A Zella Voice owner decides this.";
  return "";
}

// An evaluation's state for an AI model value, in words.
export const EVAL_STATE = {
  passed: { text: "Passed its evaluation", tone: "success" },
  failed: { text: "Failed its latest evaluation", tone: "danger" },
  none: { text: "Needs a passing evaluation", tone: "warning" },
};
export const evalState = (state) => EVAL_STATE[state] ?? EVAL_STATE.none;

// What a failed guarded change says about whether anything changed: "Nothing was changed" only when the server
// answered with a refusal (a 4xx status). A lost or failed answer can't prove that, so it says so (UX-10, NN-11).
export function failureNote(err) {
  const status = Number(err?.status);
  if (status >= 400 && status < 500) return "Nothing was changed.";
  return "We couldn't confirm whether it was saved. Refresh the page to check before trying again.";
}

// A failure's words with exactly one statement of what happened (CodeAnt on #681): words the edge function answered (it
// gave a status) that already say nothing was changed are shown as they are; anything else gets failureNote. Raw text
// with no answer behind it proves nothing, so it keeps the "couldn't confirm" note. The admin pages that add the note
// themselves use this, as GuardConfirm uses guardErrorText.
const SAYS_OUTCOME = /\bnothing was (?:changed|saved|asked|sent|shown)\b|couldn't confirm/i;
export function failureText(err, fallback = "That didn't work.") {
  const words = String(err?.message || fallback).trim().replace(/([^.!?])$/, "$1.");
  if (Number(err?.status) >= 400 && SAYS_OUTCOME.test(words)) return words;
  return `${words} ${failureNote(err)}`;
}

// A list the server sent, or null when it is missing: a missing list is never shown as an empty one (UX-1).
export const listOrNull = (data, key) => (Array.isArray(data?.[key]) ? data[key] : null);

// What a decision on switching on did, from the server's answer (sql/zella_platform_approvers.sql): switching on needs
// the owner and the partner, so a first yes is saved and waits for the other one. An answer this page doesn't know is
// never reported as a rejection.
export function decideOutcome(r) {
  if (r?.status === "applied") return "Approved and on.";
  if (r?.status === "waiting") {
    return "Your yes is saved. It switches on once the other Zella Voice owner says yes too.";
  }
  if (r?.status === "expired") return "That request had expired. Nothing was changed.";
  if (r?.status === "rejected") return "Rejected. Nothing was changed.";
  return "Sent. Refresh the page to see where the request stands.";
}

// What an access decision did, from the server's answer (owner-provision-business access_request_decide). An owner
// change that applied but couldn't sign the person out keeps "applied" and says so, with the edge's words pointing to
// Sign out everywhere (review 6194759454, UX-1); an answer this page doesn't know is never reported as a rejection.
export function accessDecideNotice(r) {
  if (r?.status === "applied") {
    return r.sessionsWarning ? { text: `Approved and applied. ${r.sessionsWarning}`, tone: "warn" } : { text: "Approved and applied.", tone: "success" };
  }
  if (r?.status === "expired") return { text: "That request had expired. Nothing was changed.", tone: "success" };
  if (r?.status === "rejected") return { text: "Rejected. Nothing was changed.", tone: "success" };
  return { text: "Sent. Refresh the page to see where the request stands.", tone: "" };
}

// What an AI model decision did, from the server's answer. An answer this page doesn't know is never reported as a
// rejection (review 6182355085)
export function aiDecideOutcome(r) {
  if (r?.status === "applied") return "Approved and applied for every business.";
  if (r?.status === "expired") return "That request had expired. Nothing was changed.";
  if (r?.status === "rejected") return "Rejected. Nothing was changed.";
  return "Sent. Refresh the page to see where the request stands.";
}
