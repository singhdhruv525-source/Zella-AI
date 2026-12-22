// Zella Voice - Follow-up Texts: turn Telnyx's answer into the message update and the task result.
// Telnyx's response text is never stored, only its status and its error code.
__TELNYX_RESULT__
const prev = $('After log').item.json;
const t = telnyxResult($json);
// held as unknown through the envelope finish (sql/zella_text_unknown.sql), with no message update (ARC-4)
if (t.hold) {
  return { json: { task_id: prev.task_id, hold: true, finish: { rpc: 'zella_hold_followup_task', body: { p_task_id: prev.task_id, p_reason: t.hold } } } };
}

return {
  json: {
    task_id: prev.task_id,
    update: { p_id: prev.message_id, ...t.update },
    // opted out at Telnyx: skipped like any opt out, never tried again
    finish: t.blocked ? { rpc: 'zella_skip_followup_task', body: { p_task_id: prev.task_id, p_reason: 'opted_out' } }
      : { rpc: 'zella_complete_followup_task', body: { p_task_id: prev.task_id, p_outcome: t.ok ? 'sms_sent' : 'failed', p_notes: t.error, p_retry_in_minutes: t.status === 429 ? 30 : 15 } },
  },
};
