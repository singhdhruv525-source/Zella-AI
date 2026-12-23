// Zella Voice - SMS Sender: read the answer from "prepare" and decide what happens to this reminder.
// Either it goes on to be logged (and maybe sent), or it is finished here: skipped with a reason, or failed.
const plan = $('Plan').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const finishSkip = (reason) => ({ json: { reminder_id: plan.reminder_id, finish: { rpc: 'zella_skip_reminder', body: { p_reminder_id: plan.reminder_id, p_reason: reason } } } });
const finishFail = (reason) => ({ json: { reminder_id: plan.reminder_id, finish: { rpc: 'zella_complete_reminder', body: { p_reminder_id: plan.reminder_id, p_ok: false, p_error: reason } } } });

if (!(status >= 200 && status < 300)) return finishFail('The database call zella_prepare_sms' + (status ? ' returned ' + status : ' gave no answer') + '.');
if (b.allowed !== true) return finishSkip(String(b.reason || 'not_allowed').slice(0, 60));
if (b.live === true && !b.from) return finishFail('sender_number_not_set');

// what is logged and sent (sms-decide-result.js, shared with sms-task-decide.js)
const ids = { reminder_id: plan.reminder_id };
const dedupeKey = 'reminder:' + plan.reminder_id;
__SMS_DECIDE_RESULT__
