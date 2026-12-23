// Needs attention: the callers the receptionist handed to a person, newest first, 25 at a time. Transcripts and recordings
// are not read here: they open with the call.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { PAGE_SIZE, friendly, loadPeople, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { timeAgo } from "../businessTime";
import { escalationWords } from "../callCard.js";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { supabase } from "../supabase";
import { callerName, mayCall, whatHappened } from "./callWords";
import { Choices, PageRow, PersonAvatar } from "./parts";

const COLUMNS = "id, customer_id, from_number, status, summary, created_at, escalation_reason, escalated_at, escalation_resolved_at";

export function AttentionList({ workspace, waiting, refreshKey, receptionist, onOpen, onChanged, onNotice, onOpenPerson }) {
  const [show, setShow] = useState("open");
  const [page, setPage] = useState(0);
  const [busy, setBusy] = useState(null);
  const [failed, setFailed] = useState("");
  const stopped = useStopped();
  const canWrite = workspace.role !== "viewer" && !stopped;
  const key = `${show}|${page}`;
  const { data: read, error, loading, reload } = useLoad(async () => {
    const q = supabase.from("calls_view").select(COLUMNS, { count: "exact" }).eq("business_id", workspace.id).eq("needs_human", true);
    const { data, count, error: failure } = await (show === "open" ? q.is("escalation_resolved_at", null) : q.not("escalation_resolved_at", "is", null))
      .order("escalated_at", { ascending: false, nullsFirst: false }).order("id").range(page * PAGE_SIZE, (page + 1) * PAGE_SIZE - 1);
    if (failure) throw failure;
    // a name that can't be read never hides someone who is waiting
    const people = await loadPeople(data.map((c) => c.customer_id)).catch(() => null);
    return { key, calls: data, total: count ?? data.length, people: people ?? {}, noNames: !people };
  }, [workspace.id, refreshKey, key]);
  const data = read?.key === key ? read : null;   // never the other list's rows under this one's name
  const choose = (value) => { setShow(value); setPage(0); setFailed(""); };

  async function handled(call) {
    setBusy(call.id);
    setFailed("");
    const { error: failure } = await supabase.rpc("zella_call_set_escalation", { p_call_id: call.id, p_flag: false, p_reason: null });
    setBusy(null);
    if (failure) return setFailed(friendly(failure));
    onNotice("Marked as handled.");
    if (data.calls.length === 1 && page > 0) setPage(page - 1); else reload();
    onChanged?.();
  }

  return (
    <>
      <div className="tw:flex tw:flex-col tw:gap-3 tw:px-4 tw:pb-4">
        <Choices label="Callers to show" value={show} onChange={choose} options={[["open", "Waiting", waiting], ["done", "Handled"]]} />
        {stopped && show === "open" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{PAYMENT_STOP_READ_ONLY}</p>}
        {error && data && <Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={reload}>Try again</Button>}>{error}</Notice>}
        {data?.noNames && <Notice tone="warning" icon="person" role="alert" title="The callers' names didn't load" action={<Button variant="outline" onClick={reload}>Try again</Button>}>Everyone waiting is still listed.</Notice>}
        {failed && <Notice tone="warning" icon="error" role="alert" title="That wasn't saved">{failed}</Notice>}
      </div>
      <div className="tw:border-t tw:border-border" aria-busy={loading}>
        {!data ? (error ? <StateView state="error" title="The callers waiting didn't load" detail={error} onRetry={reload} retrying={loading} /> : <div className="tw:px-4"><StateView state="loading" rows={4} /></div>)
          : !data.calls.length ? <StateView state="empty" title={show === "open" ? "Nobody is waiting" : "Nothing handled yet"} detail={show === "open" ? `When a caller asks for a person, or ${receptionist} can't help, the call shows here.` : "Callers someone has dealt with are kept here."} />
            : (
              <>
                <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">
                  {data.calls.map((c) => {
                    const person = data.people[c.customer_id], name = callerName(personName(person)), number = mayCall(person, c), why = escalationWords(c.escalation_reason);
                    const since = show === "open" ? c.escalated_at && `Handed over ${timeAgo(c.escalated_at)}` : `Handled ${timeAgo(c.escalation_resolved_at)}`;
                    return (
                      <li key={c.id} className="tw:flex tw:flex-wrap tw:items-start tw:gap-3 tw:p-4">
                        <PersonAvatar name={name} />
                        <div className="tw:min-w-0 tw:flex-1 tw:basis-60">
                          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                            {person ? <button type="button" onClick={() => onOpenPerson(person.id)} className="tw:rounded-sm tw:bg-transparent tw:p-0 tw:text-left tw:font-medium tw:outline-none tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:pointer-coarse:min-h-[var(--zella-tap-min)]">{name}</button> : <span className="tw:font-medium">{name}</span>}
                            {why.emergency && <StatusBadge tone="danger">Emergency</StatusBadge>}
                          </div>
                          <p className="tw:m-0 tw:text-sm">{why.emergency && show === "open" ? why.text : why.emergency ? "Emergency reported." : why.text}</p>
                          <p className="tw:m-0 tw:line-clamp-3 tw:text-sm tw:text-muted-foreground">{whatHappened(c)}</p>
                          {since && <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{since}</p>}
                        </div>
                        <div className="tw:flex tw:flex-wrap tw:gap-2 tw:max-sm:w-full tw:max-sm:[&>*]:flex-1">
                          {show === "open" && number && <Button asChild><a href={`tel:${number}`} aria-label={`Call ${name} now`}><Icon name="call" size="sm" />Call now</a></Button>}
                          <Button variant="outline" data-call={c.id} onClick={() => onOpen(c.id)} aria-label={`Open the call with ${name}`}>Open call</Button>
                          {show === "open" && canWrite && <Button variant="outline" disabled={busy !== null} onClick={() => handled(c)} aria-label={`Mark ${name} handled`}>{busy === c.id ? "Saving…" : "Mark handled"}</Button>}
                        </div>
                      </li>
                    );
                  })}
                </ul>
                <PageRow page={page} total={data.total} shown={data.calls.length} size={PAGE_SIZE} hasNext={(page + 1) * PAGE_SIZE < data.total} busy={loading} onPrev={() => setPage(page - 1)} onNext={() => setPage(page + 1)} noun="caller" />
              </>
            )}
      </div>
    </>
  );
}
