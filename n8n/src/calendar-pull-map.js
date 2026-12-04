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
// The day an all-day event's midnight belongs to, from its UTC time: Tokyo's 15 Mar 2027 is 14 Mar 15:00 UTC. The
// event's current zone (start.timeZone), when Graph sends one other than the UTC it was asked for, gives the day
// exactly. Otherwise the zone isn't known: the zone it was made in (originalStartTimeZone) is stale once the event moves
// to another zone, and a Windows or custom zone name can't be trusted either, so the UTC time of day decides. A
// midnight from UTC-12 to UTC+14 falls between 10:00 UTC the day before and 12:00 UTC the same day: before 10:00 it is
// the same day, after 12:00 the next. From 10:00 to 12:00 either day is possible (14 Mar 10:00 UTC is midnight on the
// 14th in Honolulu and on the 15th in Kiritimati), so the start takes the earlier day and the end the later one: the
// event's real day is always blocked, and one more day may be.
const UTCISH = /^(utc|etc\/utc|gmt|etc\/gmt|z|coordinated universal time)$/i;
function allDayDate(utc, current, isEnd) {
  const t = Date.parse(String(utc).slice(0, 19) + 'Z');
  if (!Number.isFinite(t)) return null;
  if (typeof current === 'string' && current && !UTCISH.test(current.trim())) {
    try {
      const p = Object.fromEntries(new Intl.DateTimeFormat('en-CA', { timeZone: current, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' })
        .formatToParts(new Date(t)).map((x) => [x.type, x.value]));
      if (p.hour === '00' && p.minute === '00' && p.year && p.month && p.day) return `${p.year}-${p.month}-${p.day}`;
    } catch {}
  }
  const tod = ((t % 86400000) + 86400000) % 86400000, H = 3600000;
  const next = tod > 12 * H ? true : tod < 10 * H ? false : !!isEnd;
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
    // event's midnights from its zone to UTC, so its days are read back as allDayDate explains.
    if (e.isAllDay) {
      const start = allDayDate(e.start.dateTime, e.start.timeZone, false);
      const end = allDayDate(e.end.dateTime, e.end.timeZone || e.start.timeZone, true);
      // a bound that can't be read fails the refresh: leaving the event out would make its time bookable
      if (!start || !end) return fail(name + '_bad_event_time', false);
      events.push({ id: e.id, start, end, all_day: true });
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
// The replacement RPC accepts 500 entries. Over that, intervals are merged: first exactly, then, only if still over,
// conservatively (joining gaps may block extra time, but never drops a busy interval).
let blocks = complete;
// Merge sorted [s, t] intervals that touch or overlap.
const mergeAll = (list) => {
  const merged = [];
  for (const e of [...list].sort((a, b) => a.s - b.s)) {
    const last = merged[merged.length - 1];
    if (last && e.s <= last.t) last.t = Math.max(last.t, e.t);
    else merged.push({ s: e.s, t: e.t });
  }
  return merged;
};
const asUnion = (list) => list.map((e, i) => ({ id: 'zella-busy-union-' + i, start: new Date(e.s).toISOString(), end: new Date(e.t).toISOString(), all_day: false }));
if (blocks.length > 500) {
  const timed = blocks.filter((e) => !e.all_day).map((e) => ({ s: Date.parse(e.start), t: Date.parse(e.end) }));
  if (timed.some((e) => !Number.isFinite(e.s) || !Number.isFinite(e.t) || e.t <= e.s)) return fail(name + '_bad_event_time', false);
  // all-day spans that overlap or touch are one span of days first (dates compare as text), before any widening
  const days = [];
  for (const e of blocks.filter((x) => x.all_day).sort((a, b) => (a.start < b.start ? -1 : a.start > b.start ? 1 : 0))) {
    const last = days[days.length - 1];
    if (last && e.start <= last.end) { if (e.end > last.end) last.end = e.end; last.id = 'zella-busy-days-' + (days.length - 1); }
    else days.push({ id: e.id, start: e.start, end: e.end, all_day: true });   // a span of one event keeps its id
  }
  const timedMerged = mergeAll(timed);
  // the timed events merged exactly, and the all-day events as their days (the business's own midnights), when that fits
  if (timedMerged.length + days.length <= 500) blocks = [...days, ...asUnion(timedMerged)];
  else {
    // else conservatively: an all-day event's days, widened to cover them in any zone (UTC+14 to UTC-12), and the
    // smallest gaps joined; joining may block extra time, never less than the business's own day
    const DAY_EARLY = 14 * 3600000, DAY_LATE = 12 * 3600000;
    const wide = days.map((e) => ({ s: Date.parse(e.start.slice(0, 10) + 'T00:00:00Z') - DAY_EARLY, t: Date.parse(e.end.slice(0, 10) + 'T00:00:00Z') + DAY_LATE }));
    if (wide.some((e) => !Number.isFinite(e.s) || !Number.isFinite(e.t) || e.t <= e.s)) return fail(name + '_bad_event_time', false);
    const merged = mergeAll([...wide, ...timed]);
    const joins = new Set(merged.slice(1).map((e, i) => ({ i, gap: e.s - merged[i].t }))
      .sort((a, b) => a.gap - b.gap).slice(0, Math.max(0, merged.length - 500)).map((e) => e.i));
    const compact = [];
    for (let i = 0; i < merged.length; i++) {
      if (i && joins.has(i - 1)) compact[compact.length - 1].t = merged[i].t;
      else compact.push({ ...merged[i] });
    }
    blocks = asUnion(compact);
  }
}
return { json: { events: { p_connection_id: plan.connection_id, p_events: blocks }, error: null } };
