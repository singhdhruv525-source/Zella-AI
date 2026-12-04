// Zella Voice - Calendar Sync: turn one queued booking change into a request to the business's calendar provider
// (Google Calendar, or Outlook / Microsoft 365 through Microsoft Graph). Nothing is sent from here.
// The refresh token passes through execution data; this workflow does not save execution data.
const it = $json;
const provider = it && it.provider === 'outlook' ? 'outlook' : 'google';
// Zella Voice's marker on events it created (so busy-time reading leaves them out and edits find them)
const MS_PROP = 'String {6f1d2c9a-3b7e-4a51-9c0d-8e2f4b6a1c35} Name zella_appointment_id';
const none = { json: { queue_id: it?.queue_id ?? null, provider, needs_google: false } };
if (!it?.queue_id || !it.refresh_token || !it.calendar_id || !it.appointment_id) return none;
const appointmentId = String(it.appointment_id);
const calendar = encodeURIComponent(String(it.calendar_id));
const base = provider === 'outlook'
  ? 'https://graph.microsoft.com/v1.0' + (calendar === 'primary' ? '/me/calendar' : '/me/calendars/' + calendar) + '/events'
  : 'https://www.googleapis.com/calendar/v3/calendars/' + calendar + '/events';
// Always look up the marker in this calendar. The saved event ID is a cache, never a mutation target.
const lookup = new URL(base);
if (provider === 'outlook') {
  const escaped = appointmentId.replace(/'/g, "''");
  lookup.searchParams.set('$filter', "singleValueExtendedProperties/Any(ep: ep/id eq '" + MS_PROP + "' and ep/value eq '" + escaped + "')");
  lookup.searchParams.set('$expand', "singleValueExtendedProperties($filter=id eq '" + MS_PROP + "')");
} else {
  lookup.searchParams.set('privateExtendedProperty', 'zella_appointment_id=' + appointmentId);
}
const ask = (google) => ({ json: { queue_id: it.queue_id, provider, needs_google: true,
  token_form: { refresh_token: String(it.refresh_token) }, appointment_id: appointmentId, marker_property: MS_PROP,
  google, lookup_url: lookup.toString() } });
if (it.action === 'delete') return ask({ action: 'delete', method: 'DELETE', url: base, body: null });
if (it.action !== 'upsert' || !it.event || !it.event.start || !it.event.end) return none;
const e = it.event;
let body;
if (provider === 'outlook') {
  const utc = (s) => { const d = new Date(s); return Number.isFinite(d.getTime()) ? d.toISOString().slice(0, 19) : null; };
  const start = utc(e.start); const end = utc(e.end);
  if (!start || !end) return none; // Graph: a local date-time plus its time zone
  body = {
    transactionId: String(it.queue_id),
    subject: String(e.summary || 'Appointment').slice(0, 200),
    body: { contentType: 'text', content: String(e.description || '').slice(0, 1000) },
    start: { dateTime: start, timeZone: 'UTC' },
    end: { dateTime: end, timeZone: 'UTC' },
    singleValueExtendedProperties: [{ id: MS_PROP, value: String(it.appointment_id || '') }],
  };
} else {
  body = {
    id: appointmentId.replace(/-/g, '').toLowerCase(),
    summary: String(e.summary || 'Appointment').slice(0, 200),
    description: String(e.description || '').slice(0, 1000),
    start: { dateTime: e.start, timeZone: e.timezone || 'America/New_York' },
    end: { dateTime: e.end, timeZone: e.timezone || 'America/New_York' },
    extendedProperties: { private: { zella_appointment_id: String(it.appointment_id || '') } },
  };
}
return ask({ action: 'upsert', method: 'POST', url: base, body });
