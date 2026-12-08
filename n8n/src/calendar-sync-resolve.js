// Only a complete, successful lookup permits creating an event.
const plan = $('Plan sync').item.json;
const failed = () => ({ json: { record: { p_queue_id: plan.queue_id, p_ok: false, p_event_id: null, p_error: 'calendar_reconciliation_failed' } } });
const b = $json.body || {};
const events = plan.provider === 'outlook' ? b.value : b.items;
if ($json.statusCode !== 200 || !Array.isArray(events) || b.nextPageToken || b['@odata.nextLink'] || events.length > 1) {
  return failed();
}
const google = { ...plan.google };
if (events.length) {
  if (typeof events[0].id !== 'string' || !events[0].id) return failed();
  // the version the lookup read: the PATCH is sent with If-Match, so a change made after the lookup is refused (412)
  // and retried, never overwritten (CodeAnt on #605); no version, no change
  const etag = plan.provider === 'outlook' ? events[0]['@odata.etag'] : events[0].etag;
  if (typeof etag !== 'string' || !etag || etag.length > 200) return failed();
  google.etag = etag;
  google.method = 'PATCH';
  // inside the connected calendar, like every other change (D-120): never Graph's mailbox-wide /me/events/{id}
  if (typeof plan.event_base !== 'string' || !plan.event_base) return failed();
  google.url = plan.event_base + '/' + encodeURIComponent(events[0].id);
  google.body = { ...google.body };
  delete google.body.id;
  delete google.body.transactionId;
}
return { json: { google } };
