// Renders the calling component again when the viewer's or the screen zone changes (lib/time.js), so times already on
// screen switch to the zone the profile loaded instead of waiting for an unrelated render.
import { useSyncExternalStore } from "react";
import { subscribeZones, zoneVersion } from "./time";

export function useZones() {
  return useSyncExternalStore(subscribeZones, zoneVersion, zoneVersion);
}
