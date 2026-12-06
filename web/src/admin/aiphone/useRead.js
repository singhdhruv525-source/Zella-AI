// One read for the AI and phone views, with every state the screen must show differently (UX-1): loading (nothing
// yet), ok, stale (the last good answer stays, with a warning, when a refresh fails), failed (nothing loaded), refused
// (the server said this role can't see it: shown as such, never as empty) and not installed (the database function
// isn't applied yet, said in words). A late answer after leaving is dropped. When the filters change, the earlier
// answer is never shown as if it were for the new ones.
import { useCallback, useEffect, useState } from "react";
import { friendlyError } from "../adminOps.jsx";
import { readFailure, readSuccess } from "../aiPhone.js";
import { viewerZone } from "../../lib/time.js";

const REFUSED = new Set(["NOT_ALLOWED", "NOT_PERMITTED", "APPROVER_REQUIRED", "OWNER_REQUIRED"]);
export const isRefused = (e) => REFUSED.has(e?.code) || e?.status === 403;
export const isNotInstalled = (e) => e?.status === 503 || /isn't installed on the database yet|needs the latest Zella Voice update/i.test(String(e?.message ?? ""));

export function useRead(loader, deps = []) {
  const [tick, setTick] = useState(0);
  const depsKey = JSON.stringify(deps);
  const key = `${depsKey}#${tick}`;
  const [st, setSt] = useState({ key: null, depsKey: null, data: null, error: "", refused: false, notInstalled: false, okAt: null });
  useEffect(() => {
    let live = true;
    loader().then(
      (data) => { if (live) setSt((s) => readSuccess(s, { key, depsKey, data, now: new Date() })); },
      (e) => { if (live) setSt((s) => readFailure(s, { key, depsKey, error: friendlyError(e), refused: isRefused(e), notInstalled: isNotInstalled(e) })); },
    );
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);
  const sameDeps = st.depsKey === depsKey;
  const data = sameDeps ? st.data : null;
  const loading = st.key !== key;
  const error = sameDeps ? st.error : "";
  const status = data !== null ? (error && !loading ? "stale" : "ok")
    : loading ? "loading" : st.refused ? "refused" : st.notInstalled ? "not_installed" : "failed";
  const reload = useCallback(() => setTick((t) => t + 1), []);
  return { data, error, loading, status, okAt: sameDeps ? st.okAt : null, reload };
}

export const clock = (d) => (d ? new Date(d).toLocaleTimeString("en-US", { timeZone: viewerZone(), hour: "numeric", minute: "2-digit" }) : "");

// A view's reads join the page's Refresh button.
export function useRegister(register, reload) {
  useEffect(() => (register ? register(reload) : undefined), [register, reload]);
}
