import { useEffect, useRef, useState } from "react";
import { supabase } from "./supabase";
import { nextPaymentStop } from "./paymentStop";

// The failed payment stop in the CRM (R12e; D-63, D-112, D-123, D-125; #169 Q1). zella_payment_stop_state (R12d) answers
// paused only while the stop is enforced (payment_stop_live on), so nothing shows while the switch is off. Read when the
// workspace opens, on refresh, every minute and when the window gets focus. A failed read keeps the last answer (UX-1);
// before any answer nothing is claimed. Returns { paused, since } or null.
const POLL_MS = 60000;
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
    return () => { live = false; clearInterval(timer); window.removeEventListener("focus", read); };
  }, [workspaceId, refreshKey, enabled]);
  return stop;
}
