// Zella Voice - Calendar Sync: turn one queued booking change into a request to the business's calendar provider
// (Google Calendar, or Outlook / Microsoft 365 through Microsoft Graph). Nothing is sent from here.
// The refresh token passes through execution data; this workflow does not save execution data.
const it = $json;
const provider = it && it.provider === 'outlook' ? 'outlook' : 'google';
// Zella Voice's marker on events it created (so busy-time reading leaves them out and edits find them)
const MS_PROP = 'String {6f1d2c9a-3b7e-4a51-9c0d-8e2f4b6a1c35} Name zella_appointment_id';
const none = { json: { queue_id: it && it.queue_id ? it.queue_id : null, provider, needs_google: false, token_form: null, google: null, skip_ok: false } };
if (!it || !it.queue_id || !it.refresh_token || !it.calendar_id) return none;
const tokenForm = { refresh_token: String(it.refresh_token) };
if (typeof it.appointment_id !== 'string' || !it.appointment_id) return none;
const candidate = it.event_id;
if (candidate != null && (typeof candidate !== 'string' || !candidate || candidate === '.' || candidate === '..')) return none;
const primaryOutlook = provider === 'outlook' && it.calendar_id === 'primary';
const base = provider === 'outlook'
  ? 'https://graph.microsoft.com/v1.0/me/' + (primaryOutlook ? 'calendar' : 'calendars/' + encodeURIComponent(String(it.calendar_id))) + '/events'
  : 'https://www.googleapis.com/calendar/v3/calendars/' + encodeURIComponent(String(it.calendar_id)) + '/events';
const eventUrl = candidate ? base + '/' + encodeURIComponent(candidate) : null;
const marker = it.appointment_id;
const outlookProperty = "singleValueExtendedProperties($filter=id eq '" + MS_PROP + "')";
const lookup = eventUrl
  ? eventUrl + (provider === 'outlook' ? '?$expand=' + encodeURIComponent(outlookProperty) : '')
  : base + (provider === 'outlook'
    ? '?$filter=' + encodeURIComponent("singleValueExtendedProperties/Any(ep: ep/id eq '" + MS_PROP + "' and ep/value eq '" + marker.replace(/'/g, "''") + "')")
    : '?privateExtendedProperty=' + encodeURIComponent('zella_appointment_id=' + marker));
const ask = (google) => ({ json: { queue_id: it.queue_id, provider, needs_google: true, token_form: tokenForm, skip_ok: false,
  google, lookup_url: lookup, event_base: base, event_id: candidate || null, appointment_id: marker, outlook_marker_id: MS_PROP } });
if (it.action === 'delete') {
  if (!eventUrl) return { json: { queue_id: it.queue_id, provider, needs_google: false, token_form: null, google: null, skip_ok: true } };
  return ask({ action: 'delete', method: 'DELETE', url: eventUrl, body: null });
}
if (it.action !== 'upsert' || !it.event || !it.event.start || !it.event.end) return none;
const e = it.event;
const update = !!eventUrl;
let body;
if (provider === 'outlook') {
  const utc = (s) => { const d = new Date(s); return Number.isFinite(d.getTime()) ? d.toISOString().slice(0, 19) : null; };
  const start = utc(e.start); const end = utc(e.end);
  if (!start || !end) return none; // Graph: a local date-time plus its time zone
  body = {
    ...(!update ? { transactionId: String(it.queue_id) } : {}),
    subject: String(e.summary || 'Appointment').slice(0, 200),
    body: { contentType: 'text', content: String(e.description || '').slice(0, 1000) },
    start: { dateTime: start, timeZone: 'UTC' },
    end: { dateTime: end, timeZone: 'UTC' },
    singleValueExtendedProperties: [{ id: MS_PROP, value: String(it.appointment_id || '') }],
  };
} else {
  body = {
    ...(!update ? { id: String(it.appointment_id).replace(/-/g, '').toLowerCase() } : {}),
    summary: String(e.summary || 'Appointment').slice(0, 200),
    description: String(e.description || '').slice(0, 1000),
    start: { dateTime: e.start, timeZone: e.timezone || 'America/New_York' },
    end: { dateTime: e.end, timeZone: e.timezone || 'America/New_York' },
    extendedProperties: { private: { zella_appointment_id: String(it.appointment_id || '') } },
  };
}
return ask({ action: 'upsert', method: update ? 'PATCH' : 'POST', url: eventUrl || (primaryOutlook ? 'https://graph.microsoft.com/v1.0/me/events' : base), body });
