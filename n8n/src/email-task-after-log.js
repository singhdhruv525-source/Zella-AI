// Zella Voice - Follow-up Emails: after the message is logged, decide whether to really send.
// A repeat of the same task is never sent twice. In dry-run nothing is sent.
__EMAIL_UNSURE__
const d = $('Decide').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const done = (rpc, body) => ({ json: { task_id: d.task_id, finish: { rpc, body } } });
const complete = (outcome, notes) => done('zella_complete_followup_task', { p_task_id: d.task_id, p_outcome: outcome, p_notes: notes, p_retry_in_minutes: 15 });

if (!(status >= 200 && status < 300)) return complete('failed', 'The database call zella_log_outbound_email' + (status ? ' returned ' + status : ' gave no answer') + '.');
// logged by an earlier try that was never answered: the same email under the same key, whatever this run brings
// (zella_email_send_begin decides; ARC-4)
const again = b.duplicate === true && b.status === 'queued';
if (again && d.live !== true) {
  const u = emailUnsure(d, b.id, true, 'Email was switched off before an earlier try was answered; the email may have been sent.', 15);
  return done(u.rpc, u.body);
}
if (b.duplicate === true && !again) {
  if (b.status === 'sent' || b.status === 'delivered') return complete('email_sent', null);
  // opted out or cancelled since it was prepared (sql/zella_opt_out_at_send.sql): never sent, and the database has finished it
  const why = b.status === 'blocked' && typeof b.reason === 'string' && /^[a-z_]{1,40}$/.test(b.reason) ? b.reason : 'duplicate_suppressed';
  return done('zella_skip_followup_task', { p_task_id: d.task_id, p_reason: why });
}
if (d.live !== true) return done('zella_skip_followup_task', { p_task_id: d.task_id, p_reason: 'dry_run: no email was sent' });

// the business's own mailbox (Gmail, Outlook): the mailbox path sends it (mailbox-plan.js, mailbox-build.js)
if (!again && (d.transport === 'gmail' || d.transport === 'outlook')) {
  return { json: { task_id: d.task_id, message_id: b.id, finish: null, transport: d.transport,
    mail: { from: d.from, from_name: d.from_name, to: d.to, reply_to: d.reply_to, subject: d.subject, text: d.text, html: d.html, unsubscribe_url: d.unsubscribe_url } } };
}
const name = String(d.from_name || '').replace(/[\r\n"<>]+/g, ' ').trim();
const resend = { from: name ? name + ' <' + d.from + '>' : d.from, to: [d.to], subject: d.subject, text: d.text, html: d.html };
// Replies go to the business's own inbox (owner, 26 Nov 2026).
if (d.reply_to) resend.reply_to = d.reply_to;
// Marketing email carries an unsubscribe header for mail apps as well as the link in the body.
if (d.unsubscribe_url) resend.headers = { 'List-Unsubscribe': '<' + d.unsubscribe_url + '>' };
return { json: { task_id: d.task_id, message_id: b.id, finish: null, transport: 'resend', resend } };
