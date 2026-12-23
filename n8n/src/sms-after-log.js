// Zella Voice - SMS Sender: after the message is logged, decide whether to really send.
// A repeat of the same reminder is never sent twice. In dry-run nothing is sent.
const d = $('Decide').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const done = (rpc, body) => ({ json: { reminder_id: d.reminder_id, finish: { rpc, body } } });

if (!(status >= 200 && status < 300)) {
  return done('zella_complete_reminder', { p_reminder_id: d.reminder_id, p_ok: false, p_error: 'The database call zella_log_outbound_sms' + (status ? ' returned ' + status : ' gave no answer') + '.' });
}
if (b.duplicate === true) {
  if (b.status === 'sent' || b.status === 'delivered') return done('zella_complete_reminder', { p_reminder_id: d.reminder_id, p_ok: true });
  // logged by an earlier try whose result was never recorded (the run stopped): it may have gone out, so it is held (ARC-4)
  if (b.status === 'queued') return done('zella_hold_reminder', { p_reminder_id: d.reminder_id, p_reason: 'An earlier try was logged but its result was never recorded; the text may have been sent.' });
  // opted out or cancelled since it was prepared (sql/zella_opt_out_at_send.sql): never sent, and the database has finished it
  const why = b.status === 'blocked' && typeof b.reason === 'string' && /^[a-z_]{1,40}$/.test(b.reason) ? b.reason : 'duplicate_suppressed';
  return done('zella_skip_reminder', { p_reminder_id: d.reminder_id, p_reason: why });
}
if (d.live !== true) return done('zella_skip_reminder', { p_reminder_id: d.reminder_id, p_reason: 'dry_run: no text was sent' });

return { json: { reminder_id: d.reminder_id, message_id: b.id, finish: null, telnyx: { from: d.from, to: d.to, text: d.text, type: 'SMS' } } };
