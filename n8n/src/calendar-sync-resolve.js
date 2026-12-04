// A stored id is only a candidate. Verify it in the connected calendar before sending a write.
const plan = $('Plan sync').item.json;
const failed = () => ({ json: { record: { p_queue_id: plan.queue_id, p_ok: false, p_event_id: null, p_error: 'calendar_reconciliation_failed' } } });
const b = $json.body || {};
const outlook = plan.provider === 'outlook';
if (plan.event_id) {
  // A missing event in this calendar needs no provider write to finish a deletion.
  if (plan.google.action === 'delete' && [404, 410].includes($json.statusCode)) {
    return { json: { statusCode: $json.statusCode } };
  }
  const marked = outlook
    ? Array.isArray(b.singleValueExtendedProperties) && b.singleValueExtendedProperties.some((p) =>
      p?.id === plan.outlook_marker_id && p.value === plan.appointment_id)
    : b.extendedProperties?.private?.zella_appointment_id === plan.appointment_id;
  if ($json.statusCode !== 200 || b.id !== plan.event_id || !marked) return failed();
  return { json: { google: plan.google } };
}
// Only a complete marker search in the connected calendar permits creating or recovering an event.
const events = outlook ? b.value : b.items;
if ($json.statusCode !== 200 || !Array.isArray(events) || b.nextPageToken || b['@odata.nextLink'] || events.length > 1) {
  return failed();
}
const google = { ...plan.google };
if (events.length) {
  const id = events[0]?.id;
  if (typeof id !== 'string' || !id || id === '.' || id === '..') return failed();
  google.method = 'PATCH';
  google.url = plan.event_base + '/' + encodeURIComponent(id);
  google.body = { ...google.body };
  delete google.body.id;
  delete google.body.transactionId;
}
return { json: { google } };
