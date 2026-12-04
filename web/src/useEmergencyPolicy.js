import { useCallback, useEffect, useRef, useState } from "react";
import { supabase } from "./supabase";
import { emergencyPolicyFrom, recheckDue } from "./emergencyPolicy.js";

// Asks the server how emergencies are handled: "always", "setting" or "unknown" (null while asking). It asks again
// when the window comes back into view (at most every 30 seconds), so a screen left open across the migration or its
// rollback catches up. recheck() asks now and returns the answer, for a save that depends on it.
export function useEmergencyPolicy() {
  const [policy, setPolicy] = useState(null);
  const live = useRef(true);
  const askedAt = useRef(null);
  const recheck = useCallback(async () => {
    askedAt.current = Date.now();
    const answer = await supabase.rpc("zella_emergencies_always_on").then(emergencyPolicyFrom, () => "unknown");
    if (live.current) setPolicy(answer);
    return answer;
  }, []);
  useEffect(() => {
    live.current = true;
    recheck();
    const onFocus = () => { if (document.visibilityState !== "hidden" && recheckDue(askedAt.current, Date.now())) recheck(); };
    window.addEventListener("focus", onFocus);
    document.addEventListener("visibilitychange", onFocus);
    return () => { live.current = false; window.removeEventListener("focus", onFocus); document.removeEventListener("visibilitychange", onFocus); };
  }, [recheck]);
  return [policy, recheck];
}
