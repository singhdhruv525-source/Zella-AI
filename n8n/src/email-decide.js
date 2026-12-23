// Zella Voice - Email Sender: read the answer from "prepare" and decide what happens to this reminder.
// Either it goes on to be logged (and maybe sent), or it is finished here: skipped with a reason, or failed.
const plan = $('Plan').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const finishSkip = (reason) => ({ json: { reminder_id: plan.reminder_id, finish: { rpc: 'zella_skip_reminder', body: { p_reminder_id: plan.reminder_id, p_reason: reason } } } });
const finishFail = (reason) => ({ json: { reminder_id: plan.reminder_id, finish: { rpc: 'zella_complete_reminder', body: { p_reminder_id: plan.reminder_id, p_ok: false, p_error: reason } } } });

if (!(status >= 200 && status < 300)) return finishFail('The database call zella_prepare_email' + (status ? ' returned ' + status : ' gave no answer') + '.');
if (b.allowed !== true) return finishSkip(String(b.reason || 'not_allowed').slice(0, 60));
if (b.live === true && !b.from) return finishFail('sender_address_not_set');
// Pacing (owner, 27 Nov 2026): a connected mailbox sends at most 20 emails a minute. The database says when the next
// one may go (pace_until); this reminder waits until then, its try given back (zella_business_email_paced). It is
// never sent from the fallback because of pacing.
if (typeof b.pace_until === 'string' && b.pace_until) {
  return { json: { reminder_id: plan.reminder_id, finish: { rpc: 'zella_business_email_paced', body: { p_item: 'reminder', p_id: plan.reminder_id, p_until: b.pace_until.slice(0, 40) } } } };
}
// what is logged and sent (email-decide-result.js, shared with email-task-decide.js)
const ids = { reminder_id: plan.reminder_id };
const dedupeKey = 'reminder:' + plan.reminder_id;
const extra = {};
__EMAIL_DECIDE_RESULT__
