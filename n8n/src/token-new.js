// Zella Voice - did the mail or calendar provider hand out a new sign in (refresh token)? Microsoft does on every use, and
// each lives 90 days, so the new one is kept (zella_oauth_token_rotated, sql/zella_oauth_token_rotation.sql): the database
// swaps it in only while it still holds the one we sent. Google normally sends none; if it does, it is kept too. A copy of
// a booking refused for its sign in marks the calendar as needing to be connected again. The tokens pass through this run
// only; these workflows keep no execution data.
const plan = $('__PLAN__').item.json;
const sent = plan.token_form && typeof plan.token_form.refresh_token === 'string' ? plan.token_form.refresh_token : null;
const id = $('__ID_NODE__').item.json.__ID_FIELD__;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
let save = null;
if (sent && id && status >= 200 && status < 300 && typeof b.access_token === 'string' && typeof b.refresh_token === 'string' && b.refresh_token && b.refresh_token !== sent) {
  save = { rpc: 'zella_oauth_token_rotated', body: { p_kind: '__KIND__', p_id: id, p_sent: sent, p_new: b.refresh_token } };
} else if ('__KIND__' === 'calendar_queue' && sent && id && b.error === 'invalid_grant') {
  save = { rpc: 'zella_oauth_sign_in_refused', body: { p_kind: '__KIND__', p_id: id, p_sent: sent } };
}
return { json: { save } };
