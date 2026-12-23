// Zella Voice - what Telnyx's answer to one text means, read once for reminders, follow-ups and staff texts (inlined into
// their After send steps, ARC-7). Only its status and its error code are kept, never its text.
// hold: no clear answer, so the text may have gone out (ARC-4): no HTTP status at all (missing, null, '' or 0: a timeout or a
// network failure; Send via Telnyx hands its error here), or anything but a definite refusal: accepted with no message id, a
// redirect, a 408, a 5xx with or without a Telnyx code (10007 "Unexpected error": Telnyx may have taken it, and a text has no
// key to ask with again; https://developers.telnyx.com/docs/development/api-fundamentals/api-errors). Only a 4xx other than
// 408 is a refusal. It is held in the database with one alert, never marked failed and never sent again by itself. Its
// message gets no update: it stays as logged.
// blocked: Telnyx error 40300, "Blocked due to STOP message": the person opted out. The message is kept as blocked, never
// failed, so nothing tries it again, and the database records the opt out (zella_update_outbound_sms,
// sql/zella_sms_stop_words.sql; NN-8). https://developers.telnyx.com/docs/messaging/messages/advanced-opt-in-out
function telnyxResult(answer) {
  const status = Number(answer.statusCode);
  const b = answer.body && typeof answer.body === 'object' ? answer.body : {};
  const codes = (Array.isArray(b.errors) ? b.errors : []).map((e) => (e && e.code ? String(e.code).slice(0, 20) : '')).filter(Boolean);
  const externalId = b.data && b.data.id ? String(b.data.id) : null;
  const ok = status >= 200 && status < 300 && !!externalId;
  const answered = Number.isFinite(status) && status >= 100;
  const blocked = !ok && codes.includes('40300');
  const refused = blocked || (status >= 400 && status < 500 && status !== 408);
  const hold = ok || refused ? null : !answered ? 'No answer from the provider (timed out); the text may have been sent.'
    : 'No clear answer from the provider (' + status + '); the text may have been sent.';
  const error = ok ? null : blocked ? 'Not sent: this person opted out of texts (Telnyx code 40300).'
    : status === 429 ? 'Rate limited (429).' : 'Telnyx returned ' + status + (codes[0] ? ' (code ' + codes[0] + ')' : '') + '.';
  return { status, ok, hold, blocked, error, update: { p_status: ok ? 'sent' : blocked ? 'blocked' : 'failed', p_external_id: externalId, p_error: error } };
}
