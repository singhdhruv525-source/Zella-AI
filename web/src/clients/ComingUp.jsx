// What is still to come for one person: open callbacks and tasks, and the automatic follow ups. A follow up skipped while a payment is
// late says so (R12d), so it never reads as done.
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { CB_CLOSED, CB_REASON } from "../BusinessWork";
import { orThrow, useLoad } from "../BusinessShared";
import { whenWords } from "../calls/callWords";
import { taskTitle } from "../crm/taskTitle";
import { PAUSED_STATUS, callbackAt, followAt, followLabel, followStatus } from "../followUps";
import { loadPaymentStop } from "../paymentStop";
import { supabase } from "../supabase";

export function ComingUp({ id, workspace, refreshKey }) {
  const next = useLoad(async () => {
    const of = (table, columns = "*") => supabase.from(table).select(columns).eq("business_id", workspace.id).eq("customer_id", id);
    const [stop, cbs, tasks, follows] = await Promise.all([loadPaymentStop(supabase, workspace.id),   // zella_payment_stop_state (R12d)
      of("callbacks").order("created_at", { ascending: false }).limit(30), of("crm_tasks", "id, title, due_at").eq("status", "open").order("due_at", { ascending: true, nullsFirst: false }).limit(30), of("followup_tasks").order("created_at", { ascending: false }).limit(20)]);
    return { stop, rows: [
      ...orThrow(cbs).map((c) => ({ key: `c${c.id}`, at: callbackAt(c, stop, c.due_at ?? c.created_at), title: CB_REASON[c.reason] ?? "Callback", icon: "phone_callback", done: CB_CLOSED.includes(c.status), row: c })),
      ...orThrow(tasks).map((t) => ({ key: `t${t.id}`, at: t.due_at, title: taskTitle(t.title), icon: "task_alt", done: false, row: null })),
      ...orThrow(follows).map((f) => ({ key: `f${f.id}`, at: followAt(f), title: followLabel(f, stop), icon: "forward_to_inbox", done: !["pending", "in_progress"].includes(f.status), row: f })),
    ] };
  }, [id, refreshKey]);
  const rows = (next.data?.rows ?? []).map((r) => ({ ...r, status: followStatus(r.row, next.data.stop, r.done) })).filter((r) => !r.done || [PAUSED_STATUS, "Not sent"].includes(r.status[0]))
    .sort((a, b) => (a.at ? Date.parse(a.at) : Infinity) - (b.at ? Date.parse(b.at) : Infinity)).slice(0, 8);
  if (!next.error && !rows.length) return null;
  return (
    <Card className="tw:gap-3 tw:p-5"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Upcoming</h2>
      {next.error ? <p role="alert" className="tw:m-0 tw:text-sm">This didn't load. <Button variant="link" onClick={next.reload}>Try again</Button></p>
        : <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{rows.map((r) => <li key={r.key} className="tw:flex tw:items-start tw:gap-3 tw:text-sm"><Icon name={r.icon} size="sm" /><span className="tw:min-w-0 tw:flex-1 tw:break-words"><span className="tw:block tw:font-medium">{r.title}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{r.at ? whenWords(r.at, workspace.timezone) : "No due date"}</span></span>{r.done && <StatusBadge tone="warning">{r.status[0]}</StatusBadge>}</li>)}</ul>}
    </Card>
  );
}
