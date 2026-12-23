import { useEffect, useState } from "react";
import { callOwnerFunction } from "./api";
import { closuresFor } from "./hoursSummary.js";

// the business's closed days, loaded once for the step (its summary row shows them while the side panel is closed)
export function useClosures(businessId) {
  const [load, setLoad] = useState({ loading: true });
  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (!businessId) return undefined;
    let off = false;
    callOwnerFunction("setup_closures", { businessId }).then(
      (d) => { if (!off) setLoad({ rows: d?.closures ?? [], for: businessId }); },
      (e) => { if (!off) setLoad({ error: e.message, for: businessId }); });
    return () => { off = true; };
  }, [businessId, tick]);
  const reload = () => { setLoad((l) => ({ ...l, loading: true })); setTick((t) => t + 1); };
  return { load: closuresFor(load, businessId), reload };
}

