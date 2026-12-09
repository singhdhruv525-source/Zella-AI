// Zella Voice - Review Replies: after the database handed out this business's Google sign-in for the fetch or post the
// worker holds right now (zella_google_profile_credentials; D-87), get ready to ask Google for a short-lived access
// token. Anything else (no claim, not connected, reviews_live off) stops here and is reported as a failed attempt.
// The key comes with the sign-in it is from (sign_in); a refusal names it, so a late refusal for an earlier sign-in's
// token changes nothing once the owner connected again (zella_google_profile_refused).
// The refresh token passes through this run only; this workflow keeps no execution data.
const plan = $('__PLAN__').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' && !Array.isArray($json.body) ? $json.body : {};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
if (!(status >= 200 && status < 300) || typeof b.refresh_token !== 'string' || !b.refresh_token || typeof b.sign_in !== 'string' || !UUID.test(b.sign_in)) {
  return { json: { key_fail: 'no_key', business_id: plan.business_id, token_form: null, sign_in: null } };
}
return { json: { key_fail: null, business_id: plan.business_id, token_form: { refresh_token: b.refresh_token }, sign_in: b.sign_in } };
