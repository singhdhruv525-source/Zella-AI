// One read for a "Manage after setup" card (business_limits, billing_state, closures_list), with every state kept apart
// (UX-1). Its look is ManageParts.jsx ManageState.
import { useEffect, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { manageError, readManage } from "./manage";

// read.kind: off (not asked, for example without the permission), loading, refreshing (the last answer is shown),
// ready, update, unavailable, refused or error. read.data is the answer; read.stale the words when a refresh failed.
export function useManageRead(action, businessId, { enabled = true, page } = {}) {
  const [tick, setTick] = useState(0);
  const key = `${action}|${businessId}|${page ?? ""}|${tick}`;
  const [got, setGot] = useState({ key: null, kind: "loading", data: null, text: "" });
  useEffect(() => {
    if (!enabled) return undefined;
    let live = true;
    const asked = `${action}|${businessId}|${page ?? ""}|${tick}`;
    callOwnerFunction(action, page === undefined ? { businessId } : { businessId, page }).then(
      (answer) => {
        if (!live) return;
        const r = readManage(answer);
        setGot({ key: asked, kind: r.kind, data: r.data ?? null, text: r.kind === "error" ? "The answer couldn't be read. Try again." : "" });
      },
      (err) => {
        if (!live) return;
        const e = manageError(err);
        setGot((prev) => (prev.data && e.kind === "failed"
          ? { key: asked, kind: "ready", data: prev.data, stale: e.text }
          : { key: asked, kind: e.kind === "failed" ? "error" : e.kind === "stale" ? "refused" : e.kind, data: null, text: e.text }));
      },
    );
    return () => { live = false; };
  }, [action, businessId, page, tick, enabled]);
  const reload = () => setTick((n) => n + 1);
  if (!enabled) return { kind: "off", data: null, reload };
  if (got.key !== key) return got.data ? { ...got, kind: "refreshing", reload } : { kind: "loading", data: null, reload };
  return { ...got, reload };
}

// whether the card shows the answer (a refresh keeps showing the last one)
export const shows = (read) => read.kind === "ready" || read.kind === "refreshing";
