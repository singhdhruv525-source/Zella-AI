// The unsubscribe link in a marketing email, /u/<code> (Unsubscribe.jsx). Pure, so it is tested without a browser.
// A code is 64 characters; links sent before Dec 2026 have 32. Each works for a year from its email (owner, D-362).
export const UNSUBSCRIBE_PATH = /^\/u\/([0-9a-fA-F]{32}|[0-9a-fA-F]{64})\/?$/;

export const unsubscribeCode = (path) => (UNSUBSCRIBE_PATH.exec(String(path ?? "")) || [])[1] || "";

// What the page shows after looking the link up. No answer is not the same as a wrong link: the person can still
// unsubscribe once Zella Voice answers. "busy": the link is fine; it was opened too often in a short time.
export function afterLookup({ data, error } = {}) {
  if (error) return "unreachable";
  if (data?.ok) return "ready";
  return data?.reason === "busy" ? "busy" : data?.reason === "expired" ? "expired" : "invalid";
}

// After pressing Unsubscribe: "done" only when the server says it is recorded; a link that is too old never is
export function afterSave({ data, error } = {}) {
  if (!error && data?.ok) return "done";
  return !error && data?.reason === "expired" ? "expired" : "error";
}
