// Zella Voice - Calendar Sync: turn one queued booking change into a request to the business's calendar provider
// (Google Calendar, or Outlook / Microsoft 365 through Microsoft Graph). Nothing is sent from here.
// The refresh token passes through execution data; this workflow does not save execution data.
const it = $json;
const provider = it && it.provider === 'outlook' ? 'outlook' : 'google';
// Zella Voice's marker on events it created (so busy-time reading leaves them out and edits find them)
const MS_PROP = 'String {6f1d2c9a-3b7e-4a51-9c0d-8e2f4b6a1c35} Name zella_appointment_id';
const none = { json: { queue_id: it && it.queue_id ? it.queue_id : null, provider, needs_google: false, token_form: null, google: null, skip_ok: false, verify_url: null } };
if (!it || !it.queue_id || !it.refresh_token || !it.calendar_id) return none;
const tokenForm = { refresh_token: String(it.refresh_token) };
const ask = (google) => ({ json: { queue_id: it.queue_id, provider, needs_google: true, token_form: tokenForm, skip_ok: false, google, appointment_id: String(it.appointment_id || ''), event_base: eventBase, verify_url: it.event_id ? verifyUrl(it.event_id) : null, lookup_url: !it.event_id && it.action === 'upsert' ? (provider === 'outlook' ? base + '?$filter=' + encodeURIComponent("singleValueExtendedProperties/Any(ep: ep/id eq '" + MS_PROP + "' and ep/value eq '" + String(it.appointment_id) + "')") : base + '?privateExtendedProperty=' + encodeURIComponent('zella_appointment_id=' + String(it.appointment_id))) : null } });
let base;
if (provider === 'outlook') {
  base = String(it.calendar_id) === 'primary' ? 'https://graph.microsoft.com/v1.0/me/events'
    : 'https://graph.microsoft.com/v1.0/me/calendars/' + encodeURIComponent(String(it.calendar_id)) + '/events';
} else {
  base = 'https://www.googleapis.com/calendar/v3/calendars/' + encodeURIComponent(String(it.calendar_id)) + '/events';
}
// A stored event is always addressed inside the connected calendar (Graph's /me/events/{id} would reach any calendar
// in the mailbox), so a change or delete can only touch an event in the calendar this business connected (D-120).
const eventBase = provider === 'outlook' && String(it.calendar_id) === 'primary' ? 'https://graph.microsoft.com/v1.0/me/calendar/events' : base;
const eventUrl = (id) => eventBase + '/' + encodeURIComponent(String(id));
// D-120: before an existing event is changed or deleted, it is read back from that same calendar and checked
// (calendar-sync-verify.js): same id, Zella Voice's marker for this appointment. Outlook returns the marker only when asked.
const verifyUrl = (id) => provider === 'outlook'
  ? eventUrl(id) + '?$select=id&$expand=' + encodeURIComponent("singleValueExtendedProperties($filter=id eq '" + MS_PROP + "')")
  : eventUrl(id);
if (it.action === 'delete') {
  if (!it.event_id) return { json: { queue_id: it.queue_id, provider, needs_google: false, token_form: null, google: null, skip_ok: true, verify_url: null } };
  return ask({ action: 'delete', method: 'DELETE', url: eventUrl(it.event_id), body: null });
}
if (it.action !== 'upsert' || !it.event || !it.event.start || !it.event.end) return none;
const e = it.event;
const update = !!it.event_id;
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
    ...(!update ? { id: String(it.appointment_id).replace(/-/g, '').toLowerCase() } : {}),
    summary: String(e.summary || 'Appointment').slice(0, 200),
    description: String(e.description || '').slice(0, 1000),
    start: { dateTime: e.start, timeZone: e.timezone || 'America/New_York' },
    end: { dateTime: e.end, timeZone: e.timezone || 'America/New_York' },
    extendedProperties: { private: { zella_appointment_id: String(it.appointment_id || '') } },
  };
}
return ask({ action: 'upsert', method: update ? 'PATCH' : 'POST', url: update ? eventUrl(it.event_id) : base, body });
