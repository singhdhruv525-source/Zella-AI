// Only a complete, successful lookup permits creating an event.
const plan = $('Plan sync').item.json;
const failed = () => ({ json: { record: { p_queue_id: plan.queue_id, p_ok: false, p_event_id: null, p_error: 'calendar_reconciliation_failed' } } });
const b = $json.body || {};
const events = plan.provider === 'outlook' ? b.value : b.items;
if ($json.statusCode !== 200 || !Array.isArray(events) || b.nextPageToken || b['@odata.nextLink'] || events.length > 1) {
  return failed();
}
const google = { ...plan.google };
if (!events.length) {
  if (google.action === 'delete') return { json: { no_event_to_delete: true } };
  return { json: { google } };
}
const event = events[0];
if (!event || typeof event.id !== 'string' || !event.id || event.id === '.' || event.id === '..') return failed();
const matches = plan.provider === 'outlook'
  ? Array.isArray(event.singleValueExtendedProperties) &&
    event.singleValueExtendedProperties.some(p => p?.id === plan.marker_property && p.value === plan.appointment_id)
  : event.status !== 'cancelled' && event.extendedProperties?.private?.zella_appointment_id === plan.appointment_id;
if (!matches) return failed();
google.url += '/' + encodeURIComponent(event.id);
if (google.action === 'upsert') {
  google.method = 'PATCH';
  google.body = { ...google.body };
  delete google.body.id;
  delete google.body.transactionId;
}
return { json: { google } };
