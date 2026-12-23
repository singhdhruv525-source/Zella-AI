// Checking again who is signed in, and what they may open, while the person keeps working (mfa.js, BusinessApp.jsx).
// A check that couldn't be made keeps the screen, is tried again by itself, and is said once it goes on; it never counts
// as passed. Any answer from the server that refuses still closes the screen. Tested in web/tests/keepForms.test.mjs.

// How long to wait before trying again, by how many times in a row it has failed.
const WAITS = [5000, 15000, 30000, 60000];
export const retryDelay = (fails) => WAITS[Math.min(Math.max(fails, 1), WAITS.length) - 1];

// The failure from which the person is told: one lost request isn't worth a message.
export const AFTER = 2;

// True when a database read couldn't be made (no connection, the server busy or down). False for any answer that
// refuses or can't be explained that way: signed out, a code needed, not allowed.
export function couldNotLoad(error, status) {
  if (!error) return false;
  if (status === 0) return true;
  return status === 408 || status === 429 || (typeof status === "number" && status >= 500);
}

// True when the server answered with a clear no (not allowed, signed out, a code needed, no longer there): nothing read
// before may stay on screen then. False when the read couldn't be made, or nothing says why it failed.
export function refused(error, status) {
  if (!error || couldNotLoad(error, status)) return false;
  return typeof status === "number" || Boolean(error.code);
}
