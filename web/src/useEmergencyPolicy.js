import { useCallback, useEffect, useRef, useState } from "react";
import { supabase } from "./supabase";
import { emergencyPolicyFrom, focusRecheckPlan, policyAsker } from "./emergencyPolicy.js";

// Asks the server how emergencies are handled: "always", "setting" or "unknown" (null while asking). It asks again
// when the window comes back into view (at most every 30 seconds; coming back sooner asks once when the 30 seconds
// end), so a screen left open across the migration or its rollback catches up. recheck() asks now and returns the answer, for a save that depends on it.
export function useEmergencyPolicy() {
  const [policy, setPolicy] = useState(null);
  const live = useRef(true);
  const askedAt = useRef(null);
  // only the newest question's answer reaches the screen (an older, slower one never puts the old switch back)
  const asker = useRef(null);
  const recheck = useCallback(async () => {
    if (!asker.current) {
      asker.current = policyAsker(
        () => supabase.rpc("zella_emergencies_always_on").then(emergencyPolicyFrom, () => "unknown"),
        (answer) => { if (live.current) setPolicy(answer); });
    }
    askedAt.current = Date.now();
    return asker.current();
  }, []);
  useEffect(() => {
    live.current = true;
    recheck();
    // coming back within 30 seconds of the last answer: one check is kept for when the 30 seconds end, never dropped
    let timer = null;
    const onFocus = () => {
      if (!live.current || document.visibilityState === "hidden") return;
      const plan = focusRecheckPlan(askedAt.current, Date.now(), timer !== null);
      if (plan.check) { clearTimeout(timer); timer = null; recheck(); }
      else if (plan.waitMs !== undefined) timer = setTimeout(() => { timer = null; onFocus(); }, plan.waitMs);
    };
    window.addEventListener("focus", onFocus);
    document.addEventListener("visibilitychange", onFocus);
    return () => {
      live.current = false; clearTimeout(timer); timer = null;
      window.removeEventListener("focus", onFocus); document.removeEventListener("visibilitychange", onFocus);
    };
  }, [recheck]);
  return [policy, recheck];
}
