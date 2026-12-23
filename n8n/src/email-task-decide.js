// Zella Voice - Follow-up Emails: read the answer from "prepare" and decide what happens to this task.
const plan = $('Plan').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const skip = (reason) => ({ json: { task_id: plan.task_id, finish: { rpc: 'zella_skip_followup_task', body: { p_task_id: plan.task_id, p_reason: reason } } } });
const fail = (reason) => ({ json: { task_id: plan.task_id, finish: { rpc: 'zella_complete_followup_task', body: { p_task_id: plan.task_id, p_outcome: 'failed', p_notes: reason, p_retry_in_minutes: 15 } } } });

if (!(status >= 200 && status < 300)) return fail('The database call zella_prepare_email' + (status ? ' returned ' + status : ' gave no answer') + '.');
if (b.allowed !== true) return skip(String(b.reason || 'not_allowed').slice(0, 60));
if (b.live === true && !b.from) return fail('sender_address_not_set');
// Pacing (owner, 27 Nov 2026): a connected mailbox sends at most 20 emails a minute. The database says when the next
// one may go (pace_until); this follow up waits until then, its try given back (zella_business_email_paced).
if (typeof b.pace_until === 'string' && b.pace_until) {
  return { json: { task_id: plan.task_id, finish: { rpc: 'zella_business_email_paced', body: { p_item: 'task', p_id: plan.task_id, p_until: b.pace_until.slice(0, 40) } } } };
}
// what is logged and sent (email-decide-result.js, shared with email-decide.js); follow ups also carry the
// unsubscribe link, only when it is a plain https address
const ids = { task_id: plan.task_id };
const dedupeKey = 'task:' + plan.task_id;
const extra = { unsubscribe_url: typeof b.unsubscribe_url === 'string' && /^https:\/\/[^\s]+$/.test(b.unsubscribe_url) ? b.unsubscribe_url : null };
__EMAIL_DECIDE_RESULT__
