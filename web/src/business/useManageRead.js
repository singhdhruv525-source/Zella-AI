// One read for a "Manage after setup" card (business_limits, billing_state, closures_list), with every state kept apart
// (UX-1). Its look is ManageParts.jsx ManageState.
import { useEffect, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { manageError, readFailed, readManage } from "./manage";

// read.kind: off (not asked, for example without the permission), loading, refreshing (the last answer is shown),
// ready, update, unavailable, refused or error. read.data is the answer; read.stale the words when a refresh failed.
export function useManageRead(action, businessId, { enabled = true, page } = {}) {
  const [tick, setTick] = useState(0);
  // base: which read and page the data answers; key: base plus the reload count
  const base = `${action}|${businessId}|${page ?? ""}`;
  const key = `${base}|${tick}`;
  const [got, setGot] = useState({ key: null, base: null, kind: "loading", data: null, text: "" });
  useEffect(() => {
    if (!enabled) return undefined;
    let live = true;
    const askedBase = `${action}|${businessId}|${page ?? ""}`;
    const asked = `${askedBase}|${tick}`;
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
  }, [action, businessId, page, tick, enabled]);
  const reload = () => setTick((n) => n + 1);
  if (!enabled) return { kind: "off", data: null, reload };
  // a reload of the same page keeps showing its last answer; another page loads, never showing these rows as its own
  if (got.key !== key) return got.data && got.base === base ? { ...got, kind: "refreshing", reload } : { kind: "loading", data: null, reload };
  return { ...got, reload };
}

// whether the card shows the answer (a refresh keeps showing the last one)
export const shows = (read) => read.kind === "ready" || read.kind === "refreshing";
