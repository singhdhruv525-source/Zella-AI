// Zella Voice - what Telnyx's answer to one text means, read once for reminders, follow-ups and staff texts (inlined into
// their After send steps, ARC-7). Only its status and its error code are kept, never its text.
// blocked: Telnyx error 40300, "Blocked due to STOP message": the person opted out. The message is kept as blocked, never
// failed, so nothing tries it again, and the database records the opt out (zella_update_outbound_sms,
// sql/zella_sms_stop_words.sql; NN-8). https://developers.telnyx.com/docs/messaging/messages/advanced-opt-in-out
function telnyxResult(answer) {
  const status = Number(answer.statusCode);
  const b = answer.body && typeof answer.body === 'object' ? answer.body : {};
  const codes = (Array.isArray(b.errors) ? b.errors : []).map((e) => (e && e.code ? String(e.code).slice(0, 20) : '')).filter(Boolean);
  const externalId = b.data && b.data.id ? String(b.data.id) : null;
  const ok = status >= 200 && status < 300 && !!externalId;
  const blocked = !ok && codes.includes('40300');
  const error = ok ? null : blocked ? 'Not sent: this person opted out of texts (Telnyx code 40300).'
    : status === 429 ? 'Rate limited (429); trying again later.' : 'Telnyx returned ' + status + (codes[0] ? ' (code ' + codes[0] + ')' : '') + '.';
  return { status, ok, blocked, error, update: { p_status: ok ? 'sent' : blocked ? 'blocked' : 'failed', p_external_id: externalId, p_error: error } };
}
