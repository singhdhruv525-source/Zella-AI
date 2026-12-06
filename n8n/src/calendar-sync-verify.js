// Zella Voice - Calendar Sync: before a stored event is changed or deleted, check the provider's copy (D-120). The event
// was read from the business's own connected calendar with its own token; it must be the same event and carry
// Zella Voice's marker for this appointment. Anything else (another event, no marker, another booking, an error, no
// answer) is refused: nothing is changed and the item fails with a visible code. Only the outcome word and the event's
// version (etag) are passed on.
const plan = $('Plan sync').item.json;
const MS_PROP = 'String {6f1d2c9a-3b7e-4a51-9c0d-8e2f4b6a1c35} Name zella_appointment_id';
const status = Number($json && $json.statusCode);
const b = $json && $json.body && typeof $json.body === 'object' && !Array.isArray($json.body) ? $json.body : null;
const wantId = String((plan.google && plan.google.url ? decodeURIComponent(plan.google.url.split('/').pop()) : '') || '');
const isDelete = !!(plan.google && plan.google.action === 'delete');
const out = (verify, etag) => ({ json: etag ? { verify, etag } : { verify } });
if (isDelete && (status === 404 || status === 410)) return out('gone');
if (status !== 200 || !b || typeof b.id !== 'string' || !b.id || b.id !== wantId) return out('refused');
const appt = String(plan.appointment_id || '');
let marker = null;
if (plan.provider === 'outlook') {
  const props = Array.isArray(b.singleValueExtendedProperties) ? b.singleValueExtendedProperties : [];
  const p = props.find((x) => x && typeof x.id === 'string' && x.id.toLowerCase() === MS_PROP.toLowerCase());
  marker = p && typeof p.value === 'string' ? p.value : null;
} else {
  const priv = b.extendedProperties && b.extendedProperties.private;
  marker = priv && typeof priv.zella_appointment_id === 'string' ? priv.zella_appointment_id : null;
}
if (!appt || marker !== appt) return out('refused');
if (plan.provider !== 'outlook' && b.status === 'cancelled') return out(isDelete ? 'gone' : 'refused');
// the version that was verified: the change or delete is sent with If-Match, so an event changed after this check is
// refused by the provider (412) and retried, never overwritten (CodeAnt on #605). No version: it can't be done safely.
const etag = plan.provider === 'outlook' ? b['@odata.etag'] : b.etag;
if (typeof etag !== 'string' || !etag || etag.length > 200) return out('refused');
return out('ok', etag);
