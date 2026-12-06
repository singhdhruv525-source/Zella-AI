const prev = $('After log').item.json;
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
let ok, externalId, error, refused = null;
if (prev.transport === 'gmail' || prev.transport === 'outlook') {
  const r = mailboxResult(prev.transport, status, $json.body, $json.mailbox_fail, prev.message_id);
  ok = r.ok; externalId = r.external_id; error = r.error; refused = r.refused;
} else {
  externalId = b.id ? String(b.id) : null;
  ok = status >= 200 && status < 300 && !!externalId;
  const name = typeof b.name === 'string' && /^[a-z_]{1,40}$/.test(b.name) ? ' (' + b.name + ')' : '';
  error = ok ? null : status === 429 ? 'Rate limited (429); trying again later.' : isNaN(status) ? 'No answer from the provider (timed out); trying again later.' : 'The email provider returned ' + status + name + '.';
}
