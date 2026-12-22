// Zella Voice - SMS Sender: turn Telnyx's answer into the message update and the reminder result.
// Telnyx's response text is never stored, only its status and its error code.
// A rate limit (429) is named as such, as follow-up texts do, and the reminder waits 30 minutes (D-129,
// sql/zella_reminder_retry_wait.sql); any other refusal waits the database's usual 10 minutes.
// No answer (the request timed out or failed, so Send via Telnyx hands its error here) means the result is lost and the
// text may have gone out (ARC-4: unknown, never retried blindly). The reminder is held in the database as 'unknown'
// (zella_hold_reminder, sql/zella_reminder_unknown.sql, through the envelope finish like every reminder finish): the
// stuck-work sweep and the claim leave it alone, and the database raises one urgent alert naming it. The message gets no
// update: it stays as logged, since it may have been sent.
__TELNYX_RESULT__
const prev = $('After log').item.json;
const status = Number($json.statusCode);
// no HTTP status (missing, null, '' or 0: a network failure, as website-parse.js marks it) is no answer (CodeAnt on #677)
if (!(Number.isFinite(status) && status >= 100)) {
  return {
    json: {
      reminder_id: prev.reminder_id,
      hold: true,
      finish: { rpc: 'zella_hold_reminder', body: { p_reminder_id: prev.reminder_id, p_reason: 'No answer from the provider (timed out); the text may have been sent.' } },
    },
  };
}
const t = telnyxResult($json);

return {
  json: {
    reminder_id: prev.reminder_id,
    update: { p_id: prev.message_id, ...t.update },
    // opted out at Telnyx: skipped like any opt out, never tried again
    finish: t.blocked ? { rpc: 'zella_skip_reminder', body: { p_reminder_id: prev.reminder_id, p_reason: 'opted_out' } }
      : { rpc: 'zella_complete_reminder', body: t.ok ? { p_reminder_id: prev.reminder_id, p_ok: true }
        : { p_reminder_id: prev.reminder_id, p_ok: false, p_error: t.error, ...(t.status === 429 ? { p_retry_in_minutes: 30 } : {}) } },
  },
};
