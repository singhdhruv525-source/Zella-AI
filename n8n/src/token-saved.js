// Zella Voice - was the new sign in kept? If not, the earlier one still works for now and the next run brings another, so
// the connection goes on; an alert says so, with no token and no provider text (SEC-14).
const status = Number($json.statusCode);
const answer = typeof $json.body === 'string' ? $json.body : '';
if (status >= 200 && status < 300 && /^[a-z_]{1,30}$/.test(answer) && answer !== 'bad_token') return { json: { alert: null } };
return { json: { alert: {
  p_kind: 'oauth_token_not_saved', p_severity: 'urgent', p_title: "A connection's renewed sign in couldn't be saved",
  p_detail: '__WHAT__: the provider renewed the sign in, but saving it failed (' + (answer === 'bad_token' ? 'not readable' : Number.isFinite(status) && status >= 100 ? status : 'no answer') + '). The connection still works for now. If this keeps happening it will stop within 90 days.',
  p_dedupe_key: 'oauth_token_not_saved:__KIND__',
} } };
