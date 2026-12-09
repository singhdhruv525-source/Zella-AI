// The extra reads a redesigned Today needs (CRM redesign batch 1), each its own load so the rest of Today never waits:
// the dispatch board (zella_dispatch_board, as on the Dispatch page), the callbacks due (callbacks, the Callbacks page's
// queueOf rule) and the waitlist still waiting (waitlist_entries). A read that fails says so; it never shows 0.
import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { friendly } from "../BusinessShared";
import { queueOf } from "../BusinessCallbacks";

// Only the reads its layout shows (needs).
export function useTodayExtras({ workspace, day, refresh, needs }) {
  const [boardState, setBoard] = useState({ day: null });
  const [callbacks, setCallbacks] = useState({ loading: needs.callbacks });
  const [waitlist, setWaitlist] = useState({ loading: needs.waitlist });
  const id = workspace.id;
  useEffect(() => {
    if (!needs.board) return undefined;
    let live = true;
    supabase.rpc("zella_dispatch_board", { p_business_id: id, p_day: day }).then(({ data, error }) => {
      if (!live) return;
      const ok = !error && data && Array.isArray(data.jobs) && Array.isArray(data.technicians);
      setBoard(ok ? { day, data } : { day, error: error ? friendly(error) : "The board didn't load." });
    });
    return () => { live = false; };
  }, [needs.board, id, day, refresh]);
  useEffect(() => {
    if (!needs.callbacks) return undefined;
    let live = true;
    (async () => {
      const { data, error } = await supabase.from("callbacks").select("id, customer_id, reason, priority, status, contact_number, summary, due_at, created_at")
        .eq("business_id", id).not("status", "in", "(completed,cancelled)").order("due_at", { ascending: true, nullsFirst: false }).limit(200);
      if (error) { if (live) setCallbacks({ loading: false, error: friendly(error) }); return; }
      const now = Date.now();
      const due = (data ?? []).filter((c) => ["now", "overdue", "person"].includes(queueOf(c, now)));
      const ids = [...new Set(due.map((c) => c.customer_id).filter(Boolean))];
      const people = ids.length ? await supabase.from("customers").select("id, first_name, last_name, company_name, phone").in("id", ids) : { data: [] };
      const byId = Object.fromEntries((people.data ?? []).map((p) => [p.id, p]));
      if (live) setCallbacks({ loading: false, rows: due.map((c) => ({ ...c, customer: byId[c.customer_id], queue: queueOf(c, now) })) });
    })();
    return () => { live = false; };
  }, [needs.callbacks, id, refresh]);
  useEffect(() => {
    if (!needs.waitlist) return undefined;
    let live = true;
    supabase.from("waitlist_entries").select("id", { count: "exact", head: true }).eq("business_id", id).eq("status", "waiting").then(({ count, error }) => {
      if (live) setWaitlist(error ? { loading: false, error: friendly(error) } : { loading: false, count: count ?? 0 });
    });
    return () => { live = false; };
  }, [needs.waitlist, id, refresh]);
  // a board read for another day is still loading for this one (its rows stay until the new day's arrive)
  const board = { ...boardState, loading: boardState.day !== day };
  return { board, callbacks, waitlist };
}
