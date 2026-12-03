// The current day ("YYYY-MM-DD") on a zone's clock, as state that changes at that zone's midnight (lib/time.js), so a
// screen that turns "today" or "the last n days" into instants recalculates when the day turns while it is open.
import { useEffect, useState } from "react";
import { msUntilZoneMidnight, zoneDay } from "./time";

export function useZoneDay(zone) {
  const [day, setDay] = useState(() => zoneDay(new Date(), zone));
  useEffect(() => {
    let timer;
    const arm = () => {
      setDay(zoneDay(new Date(), zone));
      // a second past midnight, so the new day has begun on every clock reading; at most a day (timers drift)
      timer = setTimeout(arm, Math.min(msUntilZoneMidnight(zone) + 1000, 24 * 3600 * 1000));
    };
    arm();
    return () => clearTimeout(timer);
  }, [zone]);
  return day;
}
