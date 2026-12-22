// What a Supabase Auth error means, by its error.code (Supabase: "Always use error.code and error.name ... not string
// matching on error messages"). The message is read only when there is no such code (an older server, no answer, an
// error that isn't from Auth) or when the code says nothing about the cause.
const MEANINGS = {
  // a wrong or run out code from an authenticator app, nothing else: the next app may be tried, and nothing was changed
  wrongMfaCode: { codes: ["mfa_verification_failed", "mfa_challenge_expired"], words: /invalid|expired/i },
  mfaOff: { codes: ["mfa_totp_enroll_not_enabled", "mfa_totp_verify_not_enabled"], words: /disabled|not enabled/i },
  needsMfaCode: { codes: ["insufficient_aal"], words: /aal2/i },
  signInAgain: { codes: ["reauthentication_needed", "reauthentication_not_valid", "reauth_nonce_missing"], words: /reauthenticat|recent/i },
  providerOff: { codes: ["provider_disabled", "oauth_provider_not_supported", "sso_provider_not_found", "saml_provider_disabled"],
    words: /not enabled|unsupported provider|provider is not|no sso provider/i },
  sessionEnded: { codes: ["session_not_found", "session_expired", "refresh_token_not_found", "refresh_token_already_used", "bad_jwt", "no_authorization"],
    words: /JWT expired|invalid JWT|refresh token/i },
  wrongPassword: { codes: ["invalid_credentials"], words: /invalid login|invalid credentials/i },
  emailNotConfirmed: { codes: ["email_not_confirmed"], words: /email not confirmed/i },
  tooMany: { codes: ["over_email_send_rate_limit", "over_request_rate_limit", "over_sms_send_rate_limit"], words: /rate limit|too many|only request this after|security purposes/i },
  samePassword: { codes: ["same_password"], words: /same password|different from the old/i },
  linkExpired: { codes: ["otp_expired", "flow_state_expired"], words: /expired|invalid.*(token|otp|link)|token.*(not found|expired)/i },
};
// codes Auth uses for many different causes
const SAYS_NOTHING = new Set(["unexpected_failure", "validation_failed", "bad_json"]);

// Auth's codes are lower case words (mfa_verification_failed); a database or function code (P0001, PGRST301,
// FRESH_CODE_REQUIRED) is not one of them
export function authCode(error) {
  const code = error?.code;
  return typeof code === "string" && /^[a-z][a-z0-9]*(_[a-z0-9]+)*$/.test(code) && !SAYS_NOTHING.has(code) ? code : null;
}

export function authErrorIs(error, meaning) {
  const { codes, words } = MEANINGS[meaning];
  const code = authCode(error);
  return code ? codes.includes(code) : words.test(String(error?.message ?? error ?? ""));
}

// A breached password. weak_password also covers one that is too short or too simple, so its reasons decide; without
// them, the words do.
export function isBreachedPassword(error) {
  if (Array.isArray(error?.reasons) && error.reasons.length) return error.reasons.includes("pwned");
  const code = authCode(error);
  return (!code || code === "weak_password") && /weak|pwned|leaked|known to be/i.test(String(error?.message ?? error ?? ""));
}
