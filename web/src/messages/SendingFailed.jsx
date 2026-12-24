import { useRef, useState } from "react";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { explain, useLoad } from "../BusinessShared";
import { makeTerm } from "../businessWorkspace";
import { timeAgoLabel } from "../businessTime";
import { byChannel, failedReason } from "../copy/sendReasons";
import { inFlight } from "../crm/inFlight";
import { useStopped } from "../paymentStopContext";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { supabase } from "../supabase";
import { ownWords, sendOutcome } from "./messageModel";
import { receptionistName } from "../receptionistName";

const KINDS = [["tasks", "task", "Follow up"], ["reminders", "reminder", "Appointment reminder"], ["social", "social", "Social message"], ["messages", "message", "Message"]];
const refused = (error) => (/NOT_RETRYABLE/.test(error?.message ?? "") ? "This one can't be sent again. It was already sent again, or its appointment has passed." : explain(error));

const missing = (error) => ["PGRST202", "42883"].includes(error?.code);

// What couldn't be sent in the last 7 days (manager and up): the rows, and what can be done about one. Messages' Failed list, and
// Settings, Automations, Failure recovery.
export function useFailed(workspace, refreshKey, onNotice, on = true) {
  const { data, error, reload } = useLoad(async () => {
    if (!on) return null;
    const ask = { p_business_id: workspace.id };
    const named = await supabase.rpc("zella_messages_failed", ask);   // with whose message it was
    if (!named.error) return named.data ?? [];
    if (!missing(named.error)) throw named.error;
    const { data: d, error: e } = await supabase.rpc("zella_failed_work", ask);   // until sql/zella_crm_messages.sql is there
    if (e) throw e;
    if (!d) throw new Error("Failed messages unavailable.");
    return KINDS.flatMap(([key, type]) => (d[key] ?? []).map((r) => ({ ...r, type })));
  }, [workspace.id, refreshKey, on]);
  const term = makeTerm(workspace), client = term("customer").toLowerCase();
  const say = (text) => ownWords(text, { receptionist: receptionistName(workspace), client, clients: term("customers").toLowerCase() });
  const stopped = useStopped();
  const rows = (data ?? []).map((r) => ({ ...r, kind: r.type, label: KINDS.find(([, type]) => type === r.type)?.[2] ?? "Message", key: `${r.type}-${r.id}` }));
  const [problem, setProblem] = useState("");
  const [asking, setAsking] = useState(null);   // one that may have been sent: send it again only after a clear yes

  // one request per row at a time: both its buttons stay off until it ends, and only the pressed one says so (UX-4)
  const [working, setWorking] = useState(() => new Set());
  const flight = useRef(null);
  flight.current ??= inFlight(() => setWorking(flight.current.ids()));
  const busy = (r) => working.has(`again-${r.key}`) || working.has(`sent-${r.key}`);
  async function act(r, what, other, call, done) {
    setProblem("");
    const out = await flight.current.run(`${what}-${r.key}`, async () => { try { return await call(); } catch (e) { return { error: e, status: 0 }; } }, [`${other}-${r.key}`]);
    if (out.skipped) return;
    const result = sendOutcome(out.value);
    if (result === "sent") onNotice(done);
    else setProblem(result === "unsure" ? "We didn't get an answer. If it's gone from this list, it worked." : refused(out.value.error));
    reload();   // the list says what is still waiting; the server does each only once
  }
  // a typed text or email, or the AI's own text (sql/zella_typed_sends.sql)
  const decide = (r, sent) => supabase.rpc("zella_typed_decide", { p_business_id: workspace.id, p_id: r.id, p_sent: sent });
  const again = (r) => act(r, "again", "sent", () => (r.kind === "message" ? decide(r, false) : supabase.rpc("zella_retry_failed", { p_business_id: workspace.id, p_kind: r.kind, p_id: r.id })), "Queued to send again. It goes out on the next sending run.");
  // a social reply nobody answered for (sql/zella_send_unknown.sql): someone looks in the business's own inbox and says
  const markSent = (r) => act(r, "sent", "again", () => (r.kind === "message" ? decide(r, true) : supabase.rpc("zella_social_mark_sent", { p_business_id: workspace.id, p_id: r.id })), "Marked as sent. It won't be sent again.");

  return { loaded: Boolean(data), rows, error, reload, problem, stopped, client, asking, setAsking, again, markSent, busy, working, why: (r) => say(failedReason(r)) };
}

// Asked before sending again one that may have been sent already.
export function AskAgain({ failed: { asking, setAsking, again, client } }) {
  return (
    <AlertDialog open={Boolean(asking)} onOpenChange={(o) => { if (!o) setAsking(null); }}>
      <AlertDialogContent className="zv">
        <AlertDialogHeader>
          <AlertDialogTitle>Send this message again?</AlertDialogTitle>
          <AlertDialogDescription>{asking?.kind === "message" ? <>It may have been sent already, and then the {client} receives it twice. If the {client} has replied to it, choose It was sent instead.</> : <>It may have been sent already, and then the {client} gets it twice. Look at the conversation in your own inbox first. If it's there, choose It was sent instead.</>}</AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>Cancel</AlertDialogCancel>
          <AlertDialogAction onClick={() => again(asking)}>Send again</AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}

// extra: a button of the page's own
export function FailedActions({ r, failed: { stopped, busy, working, markSent, again, setAsking }, extra }) {
  return !stopped && <div className="tw:flex tw:flex-wrap tw:gap-2">
    {r.unknown && <Button disabled={busy(r)} onClick={() => markSent(r)}>{working.has(`sent-${r.key}`) ? "Saving…" : "It was sent"}</Button>}
    <Button variant="outline" disabled={busy(r)} onClick={() => (r.unknown ? setAsking(r) : again(r))}>{working.has(`again-${r.key}`) ? "Sending again…" : "Send again"}</Button>
    {extra}
  </div>;
}

export function SendingFailed({ workspace, refreshKey, onNotice }) {
  const failed = useFailed(workspace, refreshKey, onNotice), { loaded, rows, error, reload, problem, stopped, why } = failed;
  if (!loaded) return <StateView state={error ? "error" : "loading"} title="This list didn't load" detail={error ? `${error} Nothing was sent.` : undefined} onRetry={reload} />;
  return (
    <>
      <p className="tw:m-0 tw:border-b tw:border-border tw:p-4 tw:text-sm tw:text-muted-foreground">Messages, follow ups and appointment reminders that couldn't be sent in the last 7 days. Fix the cause first (for example, reconnect the account), then send again.</p>
      {(problem || error || stopped) && <div className="tw:flex tw:flex-col tw:gap-3 tw:p-4 tw:pb-0">
        {problem && <Notice role="alert" tone="warning" icon="error">{problem}</Notice>}
        {error && <Notice tone="warning" icon="history" action={<Button variant="outline" size="sm" onClick={reload}>Try again</Button>}>Couldn't refresh this list just now. It may be out of date.</Notice>}
        {stopped && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{PAYMENT_STOP_READ_ONLY}</p>}
      </div>}
      {!rows.length ? <StateView state="empty" title="No failed messages" detail="Nothing failed to send in the last 7 days." /> : (
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
          {rows.map((r) => (
            <li key={r.key} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:p-4">
              <Icon name={r.unknown ? "help" : "error"} size="sm" className={r.unknown ? "tw:text-[var(--zella-warning)]" : "tw:text-destructive"} />
              <div className="tw:min-w-0 tw:flex-1 tw:basis-56">
                <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-medium">{r.label}{byChannel(r.channel)}<StatusBadge tone={r.unknown ? "warning" : "danger"}>{r.unknown ? "Delivery unknown" : "Not sent"}</StatusBadge></p>
                <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{why(r)}. {timeAgoLabel(r.at || r.due_at)}</p>
              </div>
              <FailedActions r={r} failed={failed} />
            </li>
          ))}
        </ul>
      )}
      <AskAgain failed={failed} />
    </>
  );
}
