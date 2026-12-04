// The current day ("YYYY-MM-DD") on a zone's clock, as state that changes at that zone's midnight (lib/time.js), so a
// screen that turns "today" or "the last n days" into instants recalculates when the day turns while it is open. The
// day is kept with the zone it was read in: after a zone change the new zone's day is returned at once, never the old
// zone's day with the new zone (dayOfZone).
import { useEffect, useState } from "react";
import { dayOfZone, msUntilZoneMidnight, zoneDay } from "./time";

export function useZoneDay(zone) {
  const [stored, setStored] = useState(() => ({ zone, day: zoneDay(null, zone) }));
  useEffect(() => {
    let timer;
    const arm = () => {
      setStored({ zone, day: zoneDay(null, zone) });
      // a second past midnight, so the new day has begun on every clock reading; at most a day (timers drift)
      timer = setTimeout(arm, Math.min(msUntilZoneMidnight(zone) + 1000, 24 * 3600 * 1000));
    };
    arm();
    return () => clearTimeout(timer);
  }, [zone]);
  return dayOfZone(stored, zone, null);
}
