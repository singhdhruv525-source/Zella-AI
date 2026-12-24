// Zella Voice - Message Sender: read the database's last check (zella_typed_begin) on one typed text or email, or one text of the
// AI's own. "send" comes with everything to send; "done" means the database already wrote why not, or when it goes.
const plan = $('Plan').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const end = (p_result, more = {}) => ({ json: { finish: { ...plan.claim, p_result, ...more } } });
// no answer: nothing was asked of a provider, so it is tried again
if (!(status >= 200 && status < 300)) return end('retry', { p_error: 'The database call zella_typed_begin' + (status ? ' returned ' + status : ' gave no answer') + '.', p_minutes: 5 });
if (b.state !== 'send') return end('settled');

if (b.channel === 'sms') {
  const phone = /^\+[1-9][0-9]{7,14}$/;
  if (!phone.test(String(b.to || '')) || !phone.test(String(b.from || '')) || typeof b.text !== 'string' || !b.text.trim()) return end('refused', { p_error: 'cannot_build_request' });
  return { json: { finish: null, channel: 'sms', message_id: plan.claim.p_message_id, telnyx: { from: b.from, to: b.to, text: b.text, type: 'SMS' } } };
}
if (!b.from || !b.to || typeof b.text !== 'string' || !b.text.trim()) return end('refused', { p_error: 'cannot_build_request' });
const one = (s) => String(s || '').replace(/[\s"<>]+/g, ' ').trim();
if (b.transport === 'gmail' || b.transport === 'outlook') {
  return { json: { finish: null, channel: 'email', message_id: plan.claim.p_message_id, transport: b.transport,
    mail: { from: b.from, from_name: one(b.from_name), to: b.to, reply_to: b.reply_to, subject: b.subject, text: b.text, html: b.html } } };
}
const name = one(b.from_name);
const resend = { from: name ? name + ' <' + b.from + '>' : b.from, to: [b.to], subject: b.subject, text: b.text, html: b.html };
if (b.reply_to) resend.reply_to = b.reply_to;
return { json: { finish: null, channel: 'email', message_id: plan.claim.p_message_id, transport: 'resend', resend } };
