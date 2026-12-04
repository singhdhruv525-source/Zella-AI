// The admin's greeting band (admin redesign "industry spaces"): the greeting by the admin's own clock, one sentence
// about the day from real counts, and at most one celebration from a real event. Pure: web/tests/spacesParts.test.mjs.

const hourIn = (date, timeZone) => {
  const tryZone = (tz) => Number(new Intl.DateTimeFormat("en-US", { hour: "numeric", hourCycle: "h23", timeZone: tz }).format(date));
  try { return tryZone(timeZone); } catch { return tryZone("UTC"); }
};

// "Good morning" from 5 to 11:59, "Good afternoon" from 12 to 16:59, "Good evening" otherwise, in that time zone
export function greetingFor(date, timeZone) {
  const h = hourIn(date, timeZone);
  if (h >= 5 && h < 12) return "Good morning";
  if (h >= 12 && h < 17) return "Good afternoon";
  return "Good evening";
}

const isCount = (n) => Number.isInteger(n) && n >= 0;
const plural = (n, one, many) => (n === 1 ? one : many);

// One sentence from the counts the page has. A count that wasn't read (null) is left out, never shown as 0.
export function daySentence({ live, callsToday, waiting }) {
  const parts = [];
  if (isCount(live)) parts.push(`${live} ${plural(live, "business is", "businesses are")} live.`);
  if (isCount(callsToday)) parts.push(callsToday ? `${callsToday} ${plural(callsToday, "call", "calls")} answered today.` : "No calls yet today.");
  if (isCount(waiting)) parts.push(waiting ? `${waiting} ${plural(waiting, "thing is", "things are")} waiting for you.` : "Nothing is waiting for you.");
  return parts.join(" ");
}

// The newest good event in the last 24 hours, from Happening now's real events; null when there is none.
export function celebrationOf(events, now = new Date()) {
  const dayAgo = now.getTime() - 24 * 60 * 60 * 1000;
  const good = (Array.isArray(events) ? events : [])
    .filter((e) => e && e.code === "business.went_live" && e.business_name && Date.parse(e.at) >= dayAgo)
    .sort((a, b) => Date.parse(b.at) - Date.parse(a.at))[0];
  return good ? `${good.business_name} went live in the last 24 hours` : null;
}
