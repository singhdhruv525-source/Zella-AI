// Zella Voice - Outbound Calls: look up a call attempt that has no answer (zella_call_attempts_to_check). With the
// provider's id, that one call; without it, the calls of the same assistant created in the few minutes around the attempt
// (Vapi can't filter by our own id, so the next step matches it; the phone number is never used to match).
const c = $json;
const ok = (v, re) => (typeof v === 'string' && re.test(v) ? v : null);
const attempt = ok(c.attempt_id, /^[0-9a-f-]{36}$/), key = /^[A-Za-z0-9_-]{6,100}$/, time = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/;
if (!attempt) return { json: { skip: true } };
const base = { skip: false, attempt_id: attempt, source: c.source, source_id: c.source_id };
const known = ok(c.provider_call_id, key);
if (known) return { json: { ...base, known, url: 'https://api.vapi.ai/call/' + known } };
const from = ok(c.from, time), to = ok(c.to, time), assistant = ok(c.assistant_id, key);
if (!from || !to) return { json: { skip: true } };
return { json: { ...base, known: null, url: 'https://api.vapi.ai/call?' + (assistant ? 'assistantId=' + assistant + '&' : '') + 'createdAtGe=' + encodeURIComponent(from) + '&createdAtLe=' + encodeURIComponent(to) + '&limit=100' } };
