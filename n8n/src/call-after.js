// Zella Voice - Outbound Calls: what Vapi answered when asked to place the call (zella_call_attempt_result).
// Accepted with an id -> placed (the result arrives later from Vapi's end-of-call report). A clear refusal (a 4xx) -> a
// failed try, so the normal retry rules apply. Anything else (no answer, a 5xx, a 408, accepted with no id) -> unknown: the
// phone may be ringing, so it is looked up at Vapi by our own attempt id and never dialled again by itself (ARC-4).
const prev = $('Add attempt').item.json;
const status = Number($json.statusCode);
const body = $json.body && typeof $json.body === 'object' ? $json.body : {};
const result = (outcome, providerId, error) => ({ json: { record: { p_attempt: prev.attempt_id, p_outcome: outcome, p_provider_call_id: providerId, p_error: error } } });
if (status >= 200 && status < 300 && typeof body.id === 'string' && body.id) return result('placed', body.id.slice(0, 200), null);
if (status >= 400 && status < 500 && status !== 408) return result('refused', null, 'vapi_' + status);
return result('unknown', null, 'vapi_' + (Number.isFinite(status) && status >= 100 ? status : 'no_answer'));
