// Pure part of the two step sign in gate (mfa.js useMfaGate), tested in web/tests/mfaGate.test.mjs.
// The gate's answer for the person signed in now: an answer kept for someone else counts as still checking, so a new
// account signing in over another never inherits the previous person's "ok".
export function gateState(answer, uid, signedIn) {
  if (answer?.uid === uid) return answer.state;
  return signedIn ? "checking" : "ok";
}

// While the same person is checked again (a token refresh, coming back to the tab) an open gate stays open, so the screen
// and a half typed form are kept: "rechecking" while the check runs, "unconfirmed" when it couldn't be made (tried again
// by itself, and never read as passed). A code now needed, or no session any more, shuts it at once.
const OPEN = ["ok", "rechecking", "unconfirmed"];
export const gateIsOpen = (state) => OPEN.includes(state);
export function gateNext(state, event) {
  if (event === "pass") return "ok";
  if (event === "code") return "needs_code";
  if (event === "gone") return "error";
  if (!gateIsOpen(state)) return event === "start" ? "checking" : "error";
  return event === "fail" || state === "unconfirmed" ? "unconfirmed" : "rechecking";
}
