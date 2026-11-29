// Pure part of the two step sign in gate (mfa.js useMfaGate), tested in web/tests/mfaGate.test.mjs.
// The gate's answer for the person signed in now: an answer kept for someone else counts as still checking, so a new
// account signing in over another never inherits the previous person's "ok".
export function gateState(answer, uid, signedIn) {
  if (answer?.uid === uid) return answer.state;
  return signedIn ? "checking" : "ok";
}
