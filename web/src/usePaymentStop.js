import { useEffect, useRef, useState } from "react";
import { supabase } from "./supabase";
import { PAYMENT_STOP_READ_OFF, nextPaymentStop } from "./paymentStop";

// The failed payment stop in the CRM (R12e; D-63, D-112, D-123, D-125; #169 Q1). zella_payment_stop_state (R12d) answers
// paused only while the stop is enforced (payment_stop_live on), so nothing shows while the switch is off. Read when the
// workspace opens, on refresh, every minute, when the window gets focus and on Try again (retryPaymentStop). A failed
// read keeps the last answer, marked out of date (UX-1); with none it is unknown, never "not paused" (CodeAnt on #683).
// Returns { paused, since, stale?, unknown? } or null before the first read ends.
const POLL_MS = 60000;
const RETRY_EVENT = "zella-payment-stop-retry";
export function retryPaymentStop() { window.dispatchEvent(new Event(RETRY_EVENT)); }
export function usePaymentStop(workspaceId, refreshKey, enabled = true) {
  const [state, setState] = useState({ id: workspaceId, stop: null });
  const seq = useRef(0);
  // another workspace starts from "not known" (never the last business's answer, TEN-8); a refresh keeps the banner
  const stop = state.id === workspaceId ? state.stop : null;
  useEffect(() => {
    if (!enabled) return undefined;
    let live = true;
    const read = async () => {
      const mine = ++seq.current;
      let res;
      try { res = await supabase.rpc("zella_payment_stop_state", { p_business: workspaceId }); }
      catch (error) { res = { data: null, error: { code: "network", message: String(error) } }; }
      if (live && mine === seq.current) setState((prev) => ({ id: workspaceId, stop: nextPaymentStop(prev.id === workspaceId ? prev.stop : null, res) }));
    };
    read();
    const timer = setInterval(read, POLL_MS);
    window.addEventListener("focus", read);
    window.addEventListener(RETRY_EVENT, read);
    return () => { live = false; clearInterval(timer); window.removeEventListener("focus", read); window.removeEventListener(RETRY_EVENT, read); };
  }, [workspaceId, refreshKey, enabled]);
  if (!enabled) return PAYMENT_STOP_READ_OFF;
  return stop;
}
