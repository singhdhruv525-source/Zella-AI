import { LANDING_URL } from "./supabase";
import { authCode, authErrorIs, isBreachedPassword } from "./authCodes";

// Plain-language versions of the errors Supabase sign-in returns, told apart by error.code first (authCodes.js).
export function friendlyAuthError(error) {
  const message = String(error?.message ?? error ?? "");
  if (authErrorIs(error, "wrongPassword")) {
    return "That email or password doesn't match. Try again, or reset your password.";
  }
  if (authErrorIs(error, "emailNotConfirmed")) {
    return "This email hasn't been confirmed yet. Open the link in your invitation email first, or use Forgot your password to get a new link.";
  }
  if (authErrorIs(error, "tooMany")) {
    return "Too many emails were sent to this address in a short time. Wait a minute and try again.";
  }
  if (authErrorIs(error, "samePassword")) {
    return "Choose a password you haven't used here before.";
  }
  if (isBreachedPassword(error)) {
    return "That password has appeared in a data breach. Choose a different one.";
  }
  // (only by its code: without one, "refresh token" and "expired" below keep the link words, as before)
  if (authCode(error) && authErrorIs(error, "sessionEnded")) {
    return "Your session ended. Please sign in again.";
  }
  if (authErrorIs(error, "linkExpired")) {
    return "This link has expired or was already used. Ask for a new one, or use Forgot your password.";
  }
  if (error?.name === "AuthRetryableFetchError" || (!authCode(error) && /fetch|network|failed to load/i.test(message))) {
    return "Couldn't reach Zella Voice. Check your internet connection and try again.";
  }
  return message || "That didn't work. Check your connection and try again.";
}

// What an email link brought the person here with. Supabase links arrive in two
// shapes: the older "#access_token=...&type=invite" (or "#error_code=..."), and the
// safer "?token_hash=...&type=invite", which is only used when the person presses
// a button, so mail scanners that open links can't use it up first.
export function readEmailLink() {
  const hash = new URLSearchParams((LANDING_URL.hash || window.location.hash || "").replace(/^#/, ""));
  const query = new URLSearchParams(LANDING_URL.search || window.location.search || "");
  const pick = (key) => hash.get(key) ?? query.get(key);
  const code = pick("error_code");
  return {
    tokenHash: query.get("token_hash"),
    type: pick("type"),
    error: code
      ? code === "otp_expired"
        ? "This link has expired or was already used. Email links work only once, and some mail apps open links early to scan them."
        : code === "access_denied" ? "Access to this link was denied." : "This link could not be used."
      : "",
  };
}

export const EMAIL_LINK_TYPES = ["invite", "recovery", "signup", "magiclink", "email", "email_change"];
