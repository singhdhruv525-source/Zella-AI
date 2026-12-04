// The one place that turns a moment or a calendar day into words on screen (date and time zone review of 2 Dec 2026,
// F11 and F14; owner decisions AA23 and AA27; ARC-7). Every formatter takes the zone it shows; nothing here falls back
// to the device's zone without saying which zone it used. scripts/check-dates.mjs refuses a toLocale…String or an
// Intl.DateTimeFormat without a timeZone anywhere else in src.
//
// Three zones (AA20, AA21, AA23):
//   the business's clock   decides "today", days, totals, pickers and hours. Business screens pass it explicitly.
//   the screen zone        what settings and other screens without a clock of their own show: the business's zone
//                          when a business is open (setScreenZone), else the viewer's. Labelled ("ET").
//   the viewer's zone      the person's display zone from their profile, else the device's. Display only: "your time"
//                          beside a business time when the two differ, and the platform admin's times, labelled.

const LOCALE = "en-US";
const cache = new Map();
const fmt = (zone, opts) => {
  const key = zone + JSON.stringify(opts);
  if (!cache.has(key)) cache.set(key, new Intl.DateTimeFormat(LOCALE, { timeZone: zone, ...opts }));
  return cache.get(key);
};
// one plain space everywhere (some runtimes put a narrow no break space before AM or PM)
const plain = (s) => s.replace(/\s+/g, " ");

export function isZone(zone) {
  if (typeof zone !== "string" || !zone) return false;
  try { fmt(zone, {}); return true; } catch { return false; }
}

export function deviceZone() {
  try { return Intl.DateTimeFormat(LOCALE, { timeZone: undefined }).resolvedOptions().timeZone || "UTC"; } catch { return "UTC"; }
}

let viewer = null;
let screen = null;
// Screens that already show times render again when either zone changes (lib/useZones.js subscribes).
let version = 0;
const listeners = new Set();
const changed = () => { version++; for (const fn of [...listeners]) fn(); };
export function subscribeZones(fn) { listeners.add(fn); return () => listeners.delete(fn); }
export const zoneVersion = () => version;
// The person's own display zone (profiles.display_timezone, AA23); null or unknown follows the device. Every call
// counts as a change of preference (viewerRevision), even to the same zone.
let viewerRev = 0;
export function setViewerZone(zone) { viewerRev++; const next = isZone(zone) ? zone : null; if (next !== viewer) { viewer = next; changed(); } }
export const viewerRevision = () => viewerRev;
// A profile answer applies only when nothing set the zone since its request started (asked = viewerRevision() then):
// a slow answer never replaces a zone the person saved meanwhile. Returns whether it applied.
export function applyProfileZone(asked, zone) {
  if (asked !== viewerRev) return false;
  setViewerZone(zone);
  return true;
}
// What zella_save_my_display_timezone says was saved: { ok: true, zone } ("" follows the device), or { ok: false } when
// the answer doesn't say (nothing to report as saved).
export function savedZoneFrom(data) {
  if (!data || typeof data !== "object" || Array.isArray(data) || !("display_timezone" in data)) return { ok: false };
  const z = data.display_timezone;
  if (z === null) return { ok: true, zone: "" };
  return typeof z === "string" ? { ok: true, zone: z } : { ok: false };
}
// A zone the person saved becomes "your time" only while the account that saved it is still the one signed in: a save
// that answers after a sign out, or after another account signed in, changes nothing. Returns whether it applied.
export function applyOwnZone(startedBy, signedIn, zone) {
  if (!startedBy || startedBy !== signedIn) return false;
  setViewerZone(zone || null);
  return true;
}
export const viewerZone = () => viewer || deviceZone();
export const viewerZoneIsChosen = () => !!viewer;
// The zone settings and similar screens show while a business is open; null when none (the platform admin).
export function setScreenZone(zone) { const next = isZone(zone) ? zone : null; if (next !== screen) { screen = next; changed(); } }
export const screenZone = () => screen || viewerZone();

const toDate = (value) => {
  if (value === null || value === undefined || value === "") return null;
  const d = value instanceof Date ? value : new Date(value);
  return Number.isNaN(d.getTime()) ? null : d;
};

// "ET", "CT", "MT", "PT", "MST" (Phoenix), "HST" (Honolulu), "UTC"
export function zoneAbbr(zone, at = new Date()) {
  const part = (style) => fmt(zone, { timeZoneName: style }).formatToParts(at).find((p) => p.type === "timeZoneName")?.value ?? "";
  const generic = part("shortGeneric");
  return generic && generic.length <= 5 && !/[+\d]/.test(generic) ? generic : part("short");
}

const STYLES = {
  date: { month: "short", day: "numeric", year: "numeric" },
  time: { hour: "numeric", minute: "2-digit" },
  day: { weekday: "short", month: "short", day: "numeric" },
  monthDay: { month: "short", day: "numeric" },
};

// A moment in a zone, American style (AA27):
//   "datetime" (default) "Feb 1, 2027 at 9:00 AM"; "date" "Feb 1, 2027"; "time" "9:00 AM"; "day" "Mon, Feb 1";
//   "monthDay" "Feb 1".
// label: true adds the zone ("9:00 AM ET"). yours: true adds the viewer's own time when it differs (AA23):
// "9:00 AM ET, 6:00 AM your time". Returns "" when there is no value.
export function formatInstant(value, zone, { style = "datetime", label = false, yours = false } = {}) {
  if (!isZone(zone)) throw new Error("formatInstant needs a time zone");
  const d = toDate(value);
  if (!d) return "";
  const text = style === "datetime"
    ? `${fmt(zone, STYLES.date).format(d)} at ${plain(fmt(zone, STYLES.time).format(d))}`
    : plain(fmt(zone, STYLES[style] ?? STYLES.date).format(d));
  const withLabel = label && style !== "date" && style !== "day" && style !== "monthDay" ? `${text} ${zoneAbbr(zone, d)}` : text;
  const mine = yours ? yourTime(d, zone) : "";
  return mine ? `${withLabel}, ${mine}` : withLabel;
}

// The viewer's own time for a moment shown on another clock, or "" when the two clocks read the same (AA23). When the
// viewer's calendar day differs it is named: "10:00 PM on Mar 14 your time".
export function yourTime(value, zone) {
  const d = toDate(value);
  const mine = viewerZone();
  if (!d || !isZone(zone) || !isZone(mine)) return "";
  const same = fmt(zone, { ...STYLES.time, ...STYLES.day }).format(d) === fmt(mine, { ...STYLES.time, ...STYLES.day }).format(d);
  if (same) return "";
  const day = zoneDay(d, zone) === zoneDay(d, mine) ? "" : ` on ${plain(fmt(mine, STYLES.monthDay).format(d))}`;
  return `${plain(fmt(mine, STYLES.time).format(d))}${day} your time`;
}

// A calendar day with no time ("2027-03-15"): never shifted by any zone (F11). style as above: "date", "day",
// "monthDay", or "long" ("Monday, March 15").
export function formatCalendarDate(value, style = "day") {
  if (value === null || value === undefined || value === "") return "";
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value));
  if (!m) return "";
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), 12));
  if (style === "long") return fmt("UTC", { weekday: "long", month: "long", day: "numeric" }).format(d);
  return plain(fmt("UTC", STYLES[style] ?? STYLES.day).format(d));
}

// Midnight starting a calendar day in a zone, as an instant (23 and 25 hour days exact). day: "YYYY-MM-DD". A midnight
// that happens twice (Asia/Amman, 29 Oct 2021) is the first one, so the day holds every instant that reads that date;
// a skipped one is the day's first instant. (zoneInstant keeps its own rule for a picked wall time: the second one.)
export function zoneMidnight(day, zone) {
  const [y, mo, da] = day.split("-").map(Number);
  const guess = Date.UTC(y, mo - 1, da);
  const offset = (t) => {
    const p = Object.fromEntries(fmt(zone, { hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit" })
      .formatToParts(new Date(t)).map((x) => [x.type, x.value]));
    return Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour, +p.minute, +p.second) - t;
  };
  // of the offsets a day either side, every one that gives back 00:00 on this day; the earliest wins
  const DAY = 24 * 3600 * 1000;
  const exact = [guess - offset(guess - DAY), guess - offset(guess + DAY)].filter((c) => zoneStamp(new Date(c), zone) === `${day} 00:00` && offset(c) === guess - c);
  if (exact.length) return new Date(Math.min(...exact));
  const first = guess - offset(guess);
  const second = guess - offset(first);
  // a midnight the clocks skip (Santiago, 7 Sep 2025): the second correction lands on the day before, so the first
  // instant of the day is the first correction
  return new Date(zoneDay(second, zone) === day ? second : first);
}

// Milliseconds from now until the next midnight on a zone's clock (23 and 25 hour days exact).
export function msUntilZoneMidnight(zone, now = new Date()) {
  const t = toDate(now) ?? new Date();
  return zoneMidnight(addDays(zoneDay(t, zone), 1), zone).getTime() - t.getTime();
}

// "YYYY-MM-DD" of a moment on a zone's clock.
export function zoneDay(value, zone) {
  const d = toDate(value) ?? new Date();
  const p = Object.fromEntries(fmt(zone, { year: "numeric", month: "2-digit", day: "2-digit" }).formatToParts(d).map((x) => [x.type, x.value]));
  return `${p.year}-${p.month}-${p.day}`;
}

// "YYYY-MM-DD" plus n days (calendar arithmetic, no zone involved).
export function addDays(day, n) {
  const [y, m, d] = day.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);
}

// The business's days from..to (both "YYYY-MM-DD") as one range of instants: from the first day's local midnight
// to the local midnight after the last day (F9). For the RPCs that take p_from and p_to.
export function dayRangeOf(from, to, zone) {
  return { p_from: zoneMidnight(from, zone).toISOString(), p_to: zoneMidnight(addDays(to, 1), zone).toISOString() };
}

// The local midnight that starts "the last n days" on a zone's clock, today included (n = 1 is today) (F15).
export function daysBackStart(n, zone, now = new Date()) {
  return zoneMidnight(addDays(zoneDay(now, zone), -(Math.max(1, Number(n) || 1) - 1)), zone);
}

// "2027-03-15 09:00" on a zone's clock: a spreadsheet reads it as a date and time (F12).
export function zoneStamp(value, zone) {
  const d = toDate(value);
  if (!d) return "";
  const p = Object.fromEntries(fmt(zone, { hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" })
    .formatToParts(d).map((x) => [x.type, x.value]));
  return `${p.year}-${p.month}-${p.day} ${p.hour}:${p.minute}`;
}

// "America/New_York" -> "Eastern Time New York"; for headers and plain text where brackets would nest
export function zoneName(zone) {
  const city = String(zone).split("/").pop().replace(/_/g, " ");
  const generic = fmt(zone, { timeZoneName: "longGeneric" }).formatToParts(new Date()).find((p) => p.type === "timeZoneName")?.value ?? "";
  return !generic || generic.includes(city) ? generic || city : `${generic} ${city}`;
}

const wall = (t, zone) => {
  const p = Object.fromEntries(fmt(zone, { hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" })
    .formatToParts(new Date(t)).map((x) => [x.type, x.value]));
  return Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour, +p.minute);
};

// "2027-03-15" + "10:00" on a zone's clock → the instant, read the way the database reads it (F6): a wall time the
// clocks skip (02:30 on 14 Mar 2027 in New York) is read forward (03:30 EDT); one that happens twice (01:30 on 7 Nov
// 2027) is the second (01:30 EST). Of the offsets a day before and a day after, the one that gives back this wall
// time; when both do, or neither, the later instant.
export function zoneInstant(day, hhmm, zone) {
  const [y, mo, d] = day.split("-").map(Number);
  const [h, mi] = String(hhmm || "00:00").split(":").map(Number);
  const guess = Date.UTC(y, mo - 1, d, h, mi);
  const DAY = 24 * 3600 * 1000;
  const off = (t) => wall(t, zone) - Math.floor(t / 60000) * 60000;
  const candidates = [...new Set([guess - off(guess - DAY), guess - off(guess + DAY)])];
  const fits = candidates.filter((c) => wall(c, zone) === guess);
  return new Date(fits.length === 1 ? fits[0] : Math.max(...candidates));
}

// A datetime-local field's value ("2027-03-15T10:00") for a moment on a zone's clock, and back.
export function toZoneInput(value, zone) {
  const d = toDate(value);
  return d ? zoneStamp(d, zone).replace(" ", "T") : "";
}
export function fromZoneInput(local, zone) {
  if (!local) return null;
  const [day, hhmm] = local.split("T");
  return zoneInstant(day, hhmm, zone).toISOString();
}
// The same, but a field that still shows the stored instant saves that instant: read back, a wall time in the repeated
// hour would move to its second occurrence on a save that never touched the field.
export function fromZoneInputKeeping(local, zone, original) {
  if (!local) return null;
  const o = toDate(original);
  if (o && toZoneInput(o, zone) === local) return o.toISOString();
  return fromZoneInput(local, zone);
}

// A time that has already happened ("when the export was offered"), typed on a zone's clock: a field that still shows
// the stored (or default) instant keeps it; in the repeated hour, of the two instants with that wall time the database's
// (the second) is used unless it is still in the future, then the first. So the default "now" always passes a "not in
// the future" check, and a time typed during the first 01:30s isn't recorded an hour later.
export function fromZoneInputPast(local, zone, original, now = new Date()) {
  if (!local) return null;
  const o = toDate(original);
  if (o && toZoneInput(o, zone) === local) return o.toISOString();
  const t = new Date(fromZoneInput(local, zone));
  const earlier = new Date(t.getTime() - 3600 * 1000);
  return t > now && toZoneInput(earlier, zone) === local ? earlier.toISOString() : t.toISOString();
}

// The day ("YYYY-MM-DD") on zone's clock from a stored { zone, day }: the stored day only while it belongs to the same
// zone; after a zone change, that zone's day at once (a hook's state outlives the zone it was read in).
export function dayOfZone(stored, zone, now) {
  return stored && stored.zone === zone ? stored.day : zoneDay(now, zone);   // no now: the current moment
}

// A from..to range of days whose untouched ends follow the zone's today (it can change when a profile zone loads, or at
// midnight); picked holds only the days the person chose, which stay as chosen. back: days before today for "from".
export function pickedRange(today, back, picked = {}) {
  return { from: picked.from || addDays(today, -back), to: picked.to || today };
}

// "14:30" (a wall-clock time with no day or zone) -> "2:30 PM"; "9" (an hour) -> "9 AM"
export function wallClock(hhmm) {
  const [h, m] = String(hhmm).split(":").map(Number);
  if (!Number.isFinite(h)) return "";
  return Number.isFinite(m) ? `${h % 12 || 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}` : `${h % 12 || 12} ${h < 12 ? "AM" : "PM"}`;
}

// American style with the place named (AA27), as the database's zella_when_words writes it in emails and notices:
// "Feb 1, 2027 at 9:00 AM, Chicago time"; dateOnly: "Feb 1, 2027".
export function formatWords(value, zone, { dateOnly = false } = {}) {
  const text = formatInstant(value, zone, { style: dateOnly ? "date" : "datetime" });
  return !text || dateOnly ? text : `${text}, ${String(zone).split("/").pop().replace(/_/g, " ")} time`;
}
