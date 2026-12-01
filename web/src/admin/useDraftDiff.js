// The open industry's draft and versions, read through industry_draft_diff (docs/admin/INDUSTRIES_BACKEND.md).
import { useCallback, useEffect, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { industryError } from "./industries.js";

// The open industry's draft and versions (industry_draft_diff). state: loading, ready or error; a refresh keeps the
// last answer on screen.
export function useDraftDiff(industryId, enabled) {
  const [read, setRead] = useState({ id: null, diff: null, error: "", tick: 0 });
  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (!enabled || !industryId) return undefined;
    let live = true;
    callOwnerFunction("industry_draft_diff", { industryId })
      .then((diff) => live && setRead({ id: industryId, diff, error: "", tick }))
      .catch((e) => live && setRead((r) => ({ id: industryId, diff: r.id === industryId ? r.diff : null, error: industryError(e), tick })));
    return () => { live = false; };
  }, [industryId, enabled, tick]);
  const reload = useCallback(() => setTick((t) => t + 1), []);
  const mine = read.id === industryId;
  const diff = mine ? read.diff : null;
  const state = !mine || (read.tick !== tick && !diff) ? "loading" : read.error && !diff ? "error" : "ready";
  return { diff, state, error: mine ? read.error : "", reload };
}

