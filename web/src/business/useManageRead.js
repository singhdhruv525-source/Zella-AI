// One read for a "Manage after setup" card (business_limits, billing_state, closures_list), with every state kept apart
// (UX-1). Its look is ManageParts.jsx ManageState.
import { useEffect, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { manageError, readFailed, readIds, readManage, readView } from "./manage";

// read.kind: off (not asked, for example without the permission), loading, refreshing (the last answer is shown),
// ready, update, unavailable, refused or error. read.data is the answer; read.stale the words when a refresh failed.
export function useManageRead(action, businessId, { enabled = true, page } = {}) {
  const [tick, setTick] = useState(0);
  // each time the read is switched off, a new period starts: an earlier answer never shows as this one's (PR #169)
  const [period, setPeriod] = useState(0);
  const [wasEnabled, setWasEnabled] = useState(enabled);
  if (enabled !== wasEnabled) {   // React's "adjust state when a prop changes" pattern, during render
    setWasEnabled(enabled);
    if (!enabled) setPeriod((p) => p + 1);
  }
  const ids = readIds(action, businessId, page, period, tick);
  const [got, setGot] = useState({ key: null, base: null, kind: "loading", data: null, text: "" });
  useEffect(() => {
    if (!enabled) return undefined;
    let live = true;
    const { base: askedBase, key: asked } = readIds(action, businessId, page, period, tick);
    callOwnerFunction(action, page === undefined ? { businessId } : { businessId, page }).then(
      (answer) => {
        if (!live) return;
        const r = readManage(answer, action);
        setGot({ key: asked, base: askedBase, kind: r.kind, data: r.data ?? null, text: r.kind === "error" ? "The answer couldn't be read. Try again." : "" });
      },
      (err) => {
        if (!live) return;
        setGot((prev) => readFailed(prev, { key: asked, base: askedBase }, manageError(err)));
      },
    );
    return () => { live = false; };
  }, [action, businessId, page, tick, enabled, period]);
  const reload = () => setTick((n) => n + 1);
  if (!enabled) return { kind: "off", data: null, reload };
  // a reload of the same page keeps showing its last answer; another page or period loads, never showing these rows
  return { ...readView(got, ids), reload };
}

// whether the card shows the answer (a refresh keeps showing the last one)
export const shows = (read) => read.kind === "ready" || read.kind === "refreshing";
