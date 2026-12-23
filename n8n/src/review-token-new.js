// Zella Voice - Review Replies: did Google hand out a new sign-in (refresh token) for this business's profile? It normally sends
// none; if it does, it is kept before the fetch or the post goes on (zella_google_profile_token_rotated,
// sql/zella_google_profile_token_kept.sql): the database swaps it in only while it still holds the one we sent, for the
// sign-in our key came with. A refusal is reported by its own box, after the answer is read. The tokens pass through this run
// only; this workflow keeps no execution data.
const key = $('__PLAN__').item.json;
const sent = key.token_form && typeof key.token_form.refresh_token === 'string' ? key.token_form.refresh_token : null;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const renewed = sent && key.business_id && key.sign_in && status >= 200 && status < 300 && typeof b.access_token === 'string'
  && typeof b.refresh_token === 'string' && b.refresh_token && b.refresh_token !== sent;
return { json: { save: renewed ? { rpc: 'zella_google_profile_token_rotated', body: { p_business_id: key.business_id, p_sign_in: key.sign_in, p_sent: sent, p_new: b.refresh_token } } : null } };
