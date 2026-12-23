// Zella Voice - Outbound Calls: the attempt the database wrote down before the call is asked for (zella_call_attempt_begin,
// sql/zella_send_unknown.sql). Its id goes in the call's name, which Vapi returns in its list of calls, and in the
// assistant overrides' metadata, both documented; so a call whose answer is lost can be looked up. No attempt, no call:
// an item with an earlier attempt still open is never dialled again.
const plan = $('Plan').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const id = status >= 200 && status < 300 && b.ok === true && typeof b.attempt_id === 'string' && /^[0-9a-f-]{36}$/.test(b.attempt_id) ? b.attempt_id : null;
if (!id) return { json: { attempt_id: null, call: null } };
const over = plan.call.assistantOverrides || {};
return { json: { attempt_id: id, call: { ...plan.call, name: id, assistantOverrides: { ...over, metadata: { ...plan.call.metadata, zella_attempt: id } } } } };
