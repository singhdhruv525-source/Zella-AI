// Zella Voice - Message Sender: read what zella_email_send_begin froze: the email and its key come from the database, so every try of
// one email is the same email under the same key (ARC-4).
const claim = $('Plan').item.json.claim;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const end = (p_result, p_error, p_minutes) => ({ json: { finish: { ...claim, p_result, ...(p_error ? { p_error } : {}), ...(p_minutes ? { p_minutes } : {}) } } });
if (!(status >= 200 && status < 300)) return end('again', 'The database call zella_email_send_begin' + (status ? ' returned ' + status : ' gave no answer') + '.', 5);
if (b.state === 'send' && typeof b.key === 'string' && b.key && b.request && typeof b.request === 'object') {
  return { json: { finish: null, again: b.again === true, key: b.key, resend: b.request } };
}
if (b.state === 'hold') return end('unknown', String(b.reason || '').slice(0, 300));
return end('settled');   // answered meanwhile, or the person opted out: the database wrote it
