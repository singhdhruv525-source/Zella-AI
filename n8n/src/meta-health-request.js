// Zella Voice - Meta Health: ask Meta who the token belongs to (a cheap call that fails if the token is dead) and which permissions it has.
const plan = $('Plan').item.json;
const t = $json.body;
const token = typeof t === 'string' && t.length >= 20 && t.length < 1000 ? t : null;
// only an answer without a token means the page has to be reconnected; no answer, or an error of our own database, doesn't
const read = Number($json.statusCode) >= 200 && Number($json.statusCode) < 300;
if (!token) return { json: { ...plan, fail: { p_page_id: plan.page_id, p_ok: false, p_permissions: null, p_auth_failed: read, p_error: read ? 'no_token' : 'database_no_answer' } } };
return { json: { ...plan, fail: null, auth: 'Bearer ' + token, url: '__META_GRAPH__me?fields=id,name' } };
