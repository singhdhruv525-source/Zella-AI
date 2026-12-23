// Zella Voice - Outbound Calls: is our attempt among Vapi's calls, and has it ended? Matched only on our own attempt id
// (the call's name, or our metadata). An ended call becomes the same result its end-of-call report would have brought.
// Not found is reported as not found, never as "not made": the database decides when a person looks.
__VAPI_CALL_EVENTS__
const plan = $('Plan check').item.json;
const status = Number($json.statusCode);
const b = $json.body;
const obj = (v) => (v && typeof v === 'object' && !Array.isArray(v) ? v : {});
const ours = (x) => x.name === plan.attempt_id || obj(obj(x.assistantOverrides).metadata).zella_attempt === plan.attempt_id || obj(x.metadata).zella_attempt === plan.attempt_id;
const list = plan.known ? [obj(b)] : Array.isArray(b) ? b.map(obj) : [];
const call = list.find((x) => typeof x.id === 'string' && x.id && (plan.known ? x.id === plan.known : ours(x))) || null;
const complete = status >= 200 && status < 300 && (plan.known ? !!call : Array.isArray(b) && b.length < 100);
let result = null;
if (call && call.status === 'ended') {
  result = planCallEvent({ type: 'end-of-call-report', endedReason: call.endedReason, startedAt: call.startedAt, endedAt: call.endedAt, summary: call.summary,
    analysis: call.analysis, artifact: call.artifact, call: { id: call.id, metadata: { zella_source: plan.source, zella_id: plan.source_id } } }).record;
}
return { json: { record: { p_attempt: plan.attempt_id, p_status_code: Number.isFinite(status) && status >= 100 ? status : null, p_found: !!call, p_complete: complete,
  p_provider_call_id: call ? call.id.slice(0, 200) : null, p_outcome: result ? result.p_outcome : null, p_notes: result ? result.p_notes : null } } };
