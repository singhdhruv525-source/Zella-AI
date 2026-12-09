// Zella Voice - Review Replies: Google's answer to the token exchange. An access token goes on to the one Google call;
// a refused sign-in (invalid_grant: the owner removed access or the token expired) is reported to the database,
// which asks the owner to connect Google again; anything else, a 401 included (Zella Voice's own client credentials,
// invalid_client, never the owner's sign-in), counts as a failed attempt and is retried later. A 401 from the Business
// Profile API itself, with the owner's fresh access token, is the owner's refusal and is reported by the workflow.
// Only a short name is kept, never Google's text.
const plan = $('__PLAN__').item.json;
const status = Number($json.statusCode);
const t = $json.body && typeof $json.body === 'object' && !Array.isArray($json.body) ? $json.body : {};
if (status >= 200 && status < 300 && typeof t.access_token === 'string' && t.access_token) {
  return { json: { token_fail: null, business_id: plan.business_id, access_token: t.access_token } };
}
return { json: { token_fail: t.error === 'invalid_grant' ? 'sign_in' : 'token_failed', business_id: plan.business_id, access_token: null } };
