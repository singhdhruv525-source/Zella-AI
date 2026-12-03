// Zella Voice - Calendar Sync: turn the calendar's events into busy blocks. Cancelled, "free" and Zella Voice-made events are left out.
const plan = $('Plan pull').item.json;
const outlook = plan.provider === 'outlook';
const name = outlook ? 'microsoft' : 'google';
const fail = (error, fatal) => ({ json: { events: null, error: { p_connection_id: plan.connection_id, p_error: String(error).slice(0, 80), p_fatal: !!fatal } } });
if (!plan.connection_id || !plan.url) return { json: { events: null, error: null } };
let tok = null;
for (const node of outlook ? ['Get Microsoft pull token'] : ['Get pull token']) { try { tok = $(node).item.json; } catch (e) { tok = null; } }
const tb = tok && tok.body && typeof tok.body === 'object' ? tok.body : {};
if (!tb.access_token) { const err = typeof tb.error === 'string' ? tb.error.replace(/[^a-z_]/gi, '').slice(0, 30) : 'failed'; return fail(name + '_token_' + err, err === 'invalid_grant'); }
const status = Number($json.statusCode);
const b = $json.body && typeof $json.body === 'object' ? $json.body : {};
const list = outlook ? b.value : b.items;
if (!(status >= 200 && status < 300) || !Array.isArray(list)) return fail(name + '_' + (status || 'no_answer'), status === 404);
let state = { pages: [], seen: [] };
try { state = $('Pull page').item.json; } catch {}
const marker = outlook ? b['@odata.nextLink'] : b.nextPageToken;
let next = null;
if (marker) {
  try {
    const url = new URL(outlook ? marker : plan.url);
    if (!outlook) url.searchParams.set('pageToken', marker);
    const base = new URL(plan.url);
    if (url.origin !== base.origin || url.pathname !== base.pathname || url.username || url.password || url.hash) throw new Error();
    next = url.toString();
    if (state.seen.includes(next) || next === state.url) throw new Error();
  } catch { return fail(name + '_bad_pagination', false); }
}
// The day an all-day event's midnight belongs to, from its UTC time: Tokyo's 15 Mar 2027 is 14 Mar 15:00 UTC. An IANA
// zone gives the day exactly. A Windows zone name ("Tokyo Standard Time") can't be read here, so the UTC time of day
// decides: a midnight from UTC-12 to UTC+14 falls between 10:00 UTC the day before and 12:00 UTC the same day, so
// before 10:00 is the same day, after 12:00 the next; between them only the zones west of UTC-10 keep the same day.
function allDayDate(utc, zone) {
  const t = Date.parse(String(utc).slice(0, 19) + 'Z');
  if (!Number.isFinite(t)) return null;
  if (typeof zone === 'string' && zone) {
    try {
      const d = new Intl.DateTimeFormat('en-CA', { timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(t));
      if (/^\d{4}-\d{2}-\d{2}$/.test(d)) return d;
    } catch {}
  }
  const tod = ((t % 86400000) + 86400000) % 86400000, H = 3600000;
  const west = /hawai|aleutian|dateline|utc-1[0-2]/i.test(String(zone || ''));
  const next = tod > 12 * H || (tod >= 10 * H && !west);
  return new Date(t - tod + (next ? 86400000 : 0)).toISOString().slice(0, 10);
}
const events = [];
for (const e of list) {
  if (!e || typeof e.id !== 'string') continue;
  if (outlook) {
    if (e.isCancelled || e.showAs === 'free') continue;
    if (Array.isArray(e.singleValueExtendedProperties) && e.singleValueExtendedProperties.some((p) => p && p.value)) continue;
    if (!e.start || !e.end || typeof e.start.dateTime !== 'string' || typeof e.end.dateTime !== 'string') continue;
    // with Prefer: outlook.timezone="UTC" the times come back in UTC, without a zone suffix. An all-day event is its
    // days: the database turns them into the business's own midnights (F4), never UTC ones. Graph moves an all-day
    // event's midnights from the zone it was made in to UTC, so its days are read back in that zone first.
    if (e.isAllDay) {
      const start = allDayDate(e.start.dateTime, e.originalStartTimeZone), end = allDayDate(e.end.dateTime, e.originalEndTimeZone || e.originalStartTimeZone);
      if (start && end) events.push({ id: e.id, start, end, all_day: true });
    }
    else events.push({ id: e.id, start: e.start.dateTime.slice(0, 19) + 'Z', end: e.end.dateTime.slice(0, 19) + 'Z', all_day: false });
    continue;
  }
  if (e.status === 'cancelled' || e.transparency === 'transparent') continue;
  if (e.extendedProperties && e.extendedProperties.private && e.extendedProperties.private.zella_appointment_id) continue;
  if (e.start && e.start.dateTime && e.end && e.end.dateTime) events.push({ id: e.id, start: e.start.dateTime, end: e.end.dateTime, all_day: false });
  else if (e.start && e.start.date && e.end && e.end.date) events.push({ id: e.id, start: e.start.date, end: e.end.date, all_day: true });
}
const complete = [...state.pages, ...events];
if (next) return { json: { next_url: next, access_token: tb.access_token, pages: complete, seen: [...state.seen, next], events: null, error: null } };
// The replacement RPC accepts 500 entries. Merge intervals conservatively when over capacity:
// joining gaps may block extra time, but never drops a busy interval.
let blocks = complete;
if (blocks.length > 500) {
  // an all-day event's days, widened to cover them in any zone (UTC+14 to UTC-12): joining may block extra time,
  // never less than the business's own day
  const DAY_EARLY = 14 * 3600000, DAY_LATE = 12 * 3600000;
  blocks = blocks.map((e) => (e.all_day
    ? { ...e, s: Date.parse(e.start.slice(0, 10) + 'T00:00:00Z') - DAY_EARLY, t: Date.parse(e.end.slice(0, 10) + 'T00:00:00Z') + DAY_LATE }
    : { ...e, s: Date.parse(e.start), t: Date.parse(e.end) }));
  if (blocks.some((e) => !Number.isFinite(e.s) || !Number.isFinite(e.t) || e.t <= e.s)) return fail(name + '_bad_event_time', false);
  blocks.sort((a, b) => a.s - b.s);
  const merged = [];
  for (const e of blocks) {
    const last = merged[merged.length - 1];
    if (last && e.s <= last.t) last.t = Math.max(last.t, e.t);
    else merged.push({ s: e.s, t: e.t });
  }
  const joins = new Set(merged.slice(1).map((e, i) => ({ i, gap: e.s - merged[i].t }))
    .sort((a, b) => a.gap - b.gap).slice(0, Math.max(0, merged.length - 500)).map((e) => e.i));
  const compact = [];
  for (let i = 0; i < merged.length; i++) {
    if (i && joins.has(i - 1)) compact[compact.length - 1].t = merged[i].t;
    else compact.push({ ...merged[i] });
  }
  blocks = compact.map((e, i) => ({ id: 'zella-busy-union-' + i, start: new Date(e.s).toISOString(), end: new Date(e.t).toISOString(), all_day: false }));
}
return { json: { events: { p_connection_id: plan.connection_id, p_events: blocks }, error: null } };
