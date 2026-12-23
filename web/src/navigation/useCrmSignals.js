import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase } from "../supabase";
import { personName } from "../BusinessUI";
import { OVERDUE_LIMIT, SOURCES_START, WAITING_CAP, listRead, nextSources, signalsFrom, spamRead } from "../crm/needsNowSignals.js";

const SPAM_ROLES = ["owner", "admin", "manager"];
const DAY = 864e5;

// Live signals for "Needs attention" on Home and the notification bell: the callers waiting for a person, overdue tasks and spam to review. Read on every
// screen size (owner, 25 Nov 2026, crm/needsNowNotes.js); the phone's live strip uses them too. Refreshed with the waiting count, on a
// refresh and every minute. A source whose read fails keeps its last good value and says so
// (crm/needsNowSignals.js), never shown as "nothing waiting".
export function useCrmSignals(workspace, { enabled, attention, refreshKey }) {
  const [state, setState] = useState({ sources: SOURCES_START, at: null });
  const [tick, setTick] = useState(0);
  // a page that changes one of these (a task done or dismissed) reads them again at once, not at the next minute
  const refresh = useCallback(() => setTick((n) => n + 1), []);
  useEffect(() => {
    if (!enabled) return undefined;
    const timer = setInterval(() => setTick((n) => n + 1), 60000);
    return () => clearInterval(timer);
  }, [enabled]);
  useEffect(() => {
    if (!enabled) return undefined;
    let live = true;
    const id = workspace.id;
    const now = new Date();
    const spamAllowed = SPAM_ROLES.includes(workspace.role);
    // the waiting calls, oldest first, in one request with an exact count (crm/needsNowSignals.js listRead)
    const waiting = supabase.from("calls_view").select("id, customer_id, from_number, summary, escalated_at, created_at", { count: "exact" })
      .eq("business_id", id).eq("needs_human", true).is("escalation_resolved_at", null)
      .order("escalated_at", { ascending: true, nullsFirst: false }).order("id", { ascending: true }).range(0, WAITING_CAP - 1);
    // the oldest overdue tasks, with the exact number of overdue tasks (the rest share one bell note)
    const overdue = supabase.from("crm_tasks").select("id, title, due_at, customer_id", { count: "exact" }).eq("business_id", id).eq("status", "open")
      .lt("due_at", now.toISOString()).order("due_at", { ascending: true }).limit(OVERDUE_LIMIT);
    const spam = spamAllowed
      ? supabase.rpc("zella_spam_overview", { p_business_id: id, p_from: new Date(now.getTime() - 30 * DAY).toISOString(), p_to: now.toISOString() })
      : Promise.resolve({ data: null });
    Promise.all([waiting, overdue, spam].map((p) => Promise.resolve(p).catch((error) => ({ data: null, error })))).then(async ([w, o, s]) => {
      const events = { waiting: listRead(w), overdue: listRead(o), spam: spamRead(s, spamAllowed) };
      const rows = [...(events.waiting.value?.rows ?? []), ...(events.overdue.value?.rows ?? [])];
      const ids = [...new Set(rows.map((r) => r.customer_id).filter(Boolean))];
      const people = ids.length
        ? await Promise.resolve(supabase.from("customers").select("id, first_name, last_name, company_name").in("id", ids)).catch(() => ({ data: [] }))
        : { data: [] };
      const nameOf = Object.fromEntries((people.data ?? []).map((p) => [p.id, personName(p)]));
      if (!live) return;
      if (events.waiting.value) events.waiting.value.rows = events.waiting.value.rows.map((c) => ({ id: c.id, name: nameOf[c.customer_id] ?? c.from_number ?? null, since: c.escalated_at ?? c.created_at, summary: c.summary }));
      if (events.overdue.value) events.overdue.value.rows = events.overdue.value.rows.map((t) => ({ ...t, who: nameOf[t.customer_id] ?? null }));
      setState((prev) => ({ sources: nextSources(prev.sources, events), at: now.toISOString() }));
    });
    return () => { live = false; };
  }, [enabled, workspace.id, workspace.role, attention, refreshKey, tick]);
  return useMemo(() => ({ ...signalsFrom(state.sources, state.at), refresh }), [state, refresh]);
}
