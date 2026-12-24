import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { friendly } from "../BusinessShared";
import { CB_CLOSED } from "../BusinessWork";
import { allRows } from "../home/useCard";
import { loadPaymentStop } from "../paymentStop";
import { supabase } from "../supabase";
import { buildTodo } from "./todo";

const CALL = "id, customer_id, from_number, status, summary, created_at, escalation_reason, escalated_at";
const DAYS = 30;

// The missed calls of the last 30 days nobody has done anything about: not marked, and no callback or follow up. Almost every missed call
// has its callback, and is in the list through that. Only missed calls are read, by the index on business, status and time, never the whole
// call history; an older one stays in Missed.
async function openMissed(businessId) {
  const since = new Date(Date.now() - DAYS * 86400000).toISOString();
  const calls = await allRows((from, to) => supabase.from("calls_view").select(`${CALL}, metadata, duration_seconds, outcome`).eq("business_id", businessId).eq("status", "missed").gte("created_at", since)
    .is("metadata->>followed_up_at", null).order("created_at", { ascending: false }).order("id").range(from, to));
  const open = calls.filter((c) => c.outcome !== "spam"), done = new Set();
  for (let n = 0; n < open.length; n += 100) {
    const ids = open.slice(n, n + 100).map((c) => c.id);
    const linked = await Promise.all(["callbacks", "followup_tasks"].map((table) => allRows((from, to) => supabase.from(table).select("id, call_id").eq("business_id", businessId).in("call_id", ids).order("id").range(from, to))));
    for (const row of linked.flat()) done.add(row.call_id);
  }
  return open.filter((c) => !done.has(c.id));
}

// Everyone To do lists, read by the shell so the menu's number and the page's list are always the same answer. Read on entry, on a refresh
// and every minute. A failed read keeps the last answer and says so (error), and before a first answer no number is claimed.
export function useCallsTodo(workspace, { enabled, refreshKey, canCalls }) {
  const id = workspace.id;
  const [state, setState] = useState({ id: null, data: null, error: "", loading: true });
  const latest = useRef(0);
  const reload = useCallback(async () => {
    if (!enabled) return;
    const mine = ++latest.current;
    setState((s) => (s.id === id ? { ...s, loading: true } : { id, data: null, error: "", loading: true }));
    try {
      const [calls, callbacks, missed, stop] = await Promise.all([
        canCalls ? allRows((from, to) => supabase.from("calls_view").select(CALL).eq("business_id", id).eq("needs_human", true).is("escalation_resolved_at", null).order("escalated_at").order("id").range(from, to)) : [],
        allRows((from, to) => supabase.from("callbacks").select("*").eq("business_id", id).not("status", "in", `(${CB_CLOSED.join(",")})`).order("due_at").order("id").range(from, to)),
        canCalls ? openMissed(id) : [],
        loadPaymentStop(supabase, id),   // a callback paused by the payment stop says so (R12d)
      ]);
      if (mine === latest.current) setState({ id, data: { calls, callbacks, missed, stop }, error: "", loading: false });
    } catch (e) {
      if (mine === latest.current) setState((s) => ({ id, data: s.id === id ? s.data : null, error: friendly(e), loading: false }));
    }
  }, [id, enabled, canCalls]);
  useEffect(() => {
    reload();
    const timer = setInterval(reload, 60000);
    return () => { clearInterval(timer); latest.current++; };
  }, [reload, refreshKey]);
  const data = state.id === id ? state.data : null;
  const rows = useMemo(() => (data ? buildTodo({ ...data, canCalls }) : null), [data, canCalls]);
  return { rows, stop: data?.stop ?? null, error: state.error, loading: state.loading, reload };
}
