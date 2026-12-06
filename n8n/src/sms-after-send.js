// Zella Voice - SMS Sender: turn Telnyx's answer into the message update and the reminder result.
// Telnyx's response text is never stored, only its status and its error code.
// A rate limit (429) is named as such, as follow-up texts do, and the reminder waits 30 minutes (D-129,
// sql/zella_reminder_retry_wait.sql); any other refusal waits the database's usual 10 minutes.
// No answer (the request timed out or failed, so Send via Telnyx hands its error here) means the result is lost and the
// text may have gone out (ARC-4: unknown, never retried blindly). The reminder is held: no message update and no
// finish, so it stays claimed and nothing sends it again, and one urgent platform alert asks a person to check Telnyx.
const prev = $('After log').item.json;
const status = Number($json.statusCode);
// no HTTP status (missing, null, '' or 0: a network failure, as website-parse.js marks it) is no answer (CodeAnt on #677)
if (!(Number.isFinite(status) && status >= 100)) {
  // the affected business comes only from the reminder's own claim envelope (Plan), never from Telnyx's answer (OBS-2)
  const env = $('Plan').item.json.envelope || {};
  return {
    json: {
      reminder_id: prev.reminder_id,
      hold: true,
      alert: {
        p_kind: 'workflow_failed',
        p_title: 'Reminder text: no answer from Telnyx',
        p_severity: 'urgent',
        p_business_id: env.p_business_id ?? null,
        p_detail: 'No answer from the provider (timed out). The text may have been sent. The reminder is held and is not sent again automatically: check the message at Telnyx before anyone sends it again.',
        p_dedupe_key: 'sms-sender|no answer|' + prev.reminder_id,
        p_meta: { workflow: 'Zella Voice - SMS Sender', reminder_id: prev.reminder_id, message_id: prev.message_id, outcome: 'unknown' },
      },
    },
  };
}
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const externalId = b.data && b.data.id ? String(b.data.id) : null;
const ok = status >= 200 && status < 300 && !!externalId;
const code = Array.isArray(b.errors) && b.errors[0] && b.errors[0].code ? ' (code ' + String(b.errors[0].code).slice(0, 20) + ')' : '';
const error = ok ? null : status === 429 ? 'Rate limited (429); trying again later.' : 'Telnyx returned ' + status + code + '.';

return {
  json: {
    reminder_id: prev.reminder_id,
    update: { p_id: prev.message_id, p_status: ok ? 'sent' : 'failed', p_external_id: externalId, p_error: error },
    finish: { rpc: 'zella_complete_reminder', body: ok ? { p_reminder_id: prev.reminder_id, p_ok: true }
      : { p_reminder_id: prev.reminder_id, p_ok: false, p_error: error, ...(status === 429 ? { p_retry_in_minutes: 30 } : {}) } },
  },
};
