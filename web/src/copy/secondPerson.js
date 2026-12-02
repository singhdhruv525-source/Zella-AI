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
  if (!approver) return "A Zella Voice owner or an approving admin decides this.";
  return "";
}

// An evaluation's state for an AI model value, in words.
export const EVAL_STATE = {
  passed: { text: "Passed its evaluation", tone: "success" },
  failed: { text: "Failed its latest evaluation", tone: "danger" },
  none: { text: "Needs a passing evaluation", tone: "warning" },
};
export const evalState = (state) => EVAL_STATE[state] ?? EVAL_STATE.none;
