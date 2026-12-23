// Zella Voice - Email Sender and Follow-up Emails: read what zella_email_send_begin froze. The request and its key come from
// the database, never from this run, so every try of one email is the same email under the same key (ARC-4).
__EMAIL_UNSURE__
const prev = $('After log').item.json;
const ids = prev.reminder_id ? { reminder_id: prev.reminder_id } : { task_id: prev.task_id };
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const read = status >= 200 && status < 300;

if (read && b.state === 'send' && typeof b.key === 'string' && b.key && b.request && typeof b.request === 'object') {
  return { json: { ...ids, message_id: prev.message_id, finish: null, again: b.again === true, key: b.key, resend: b.request } };
}
if (read && b.state === 'not_queued') {   // answered or resolved meanwhile
  return { json: { ...ids, finish: { rpc: '__SKIP_RPC__', body: { __SKIP_ID__: prev.reminder_id || prev.task_id, p_reason: 'duplicate_suppressed' } } } };
}
if (read && b.state === 'blocked') {   // opted out or cancelled since it was logged (sql/zella_opt_out_at_send.sql): nothing is sent
  const why = typeof b.reason === 'string' && /^[a-z_]{1,40}$/.test(b.reason) ? b.reason : 'opted_out';
  return { json: { ...ids, finish: { rpc: '__SKIP_RPC__', body: { __SKIP_ID__: prev.reminder_id || prev.task_id, p_reason: why } } } };
}
const hold = read && b.state === 'hold';
return { json: { ...ids, finish: emailUnsure(prev, prev.message_id, hold, hold ? String(b.reason || '').slice(0, 300) : 'The database call zella_email_send_begin' + (status ? ' returned ' + status : ' gave no answer') + '.', 15) } };
