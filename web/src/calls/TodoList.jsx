// To do: who waits for a person or a call, most urgent and longest wait first (calls/todo.js). Its Filters also show what is behind it:
// the callers someone has handled, and the callbacks that are finished. No row shows a phone number.
import { useEffect, useMemo, useState } from "react";
import { Button } from "@/components/ui/button";
import { StateView } from "@/components/zv/StateView.jsx";
import { PAGE_SIZE, loadPeople, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { CB_CLOSED, CB_REASON, CB_STATUS } from "../BusinessWork";
import { timeAgo } from "../businessTime";
import { escalationWords } from "../callCard.js";
import { paymentStopStatus } from "../paymentStop";
import { supabase } from "../supabase";
import { callerName, whatHappened, whenWords } from "./callWords";
import { ListProblem } from "./CallList";
import { ListGroup, ListItem, PageRow } from "./parts";
import { rowWords } from "./todo";

export const TODO_SHOW = [["open", "Waiting"], ["handled", "Handled callers"], ["finished", "Finished callbacks"]];
const SECTIONS = { person: "Needs a person", back: "Call back" };

const loadAll = async (ids) => {
  const unique = [...new Set(ids.filter(Boolean))].sort(), parts = [];
  for (let n = 0; n < unique.length; n += 100) parts.push(loadPeople(unique.slice(n, n + 100)));
  return Object.assign({}, ...(await Promise.all(parts)));
};

function useFirst(onFirst, target) {
  const key = target ? target.call ?? target.callback : null;
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { onFirst(target); }, [key]);
}

export function TodoList({ show, ...props }) {
  return show === "open" ? <Waiting {...props} /> : <Behind key={show} show={show} {...props} />;
}

function Waiting({ todo, search, tz, receptionist, hrefOf, isOpen, onOpen, onFirst }) {
  const [page, setPage] = useState(0);
  const ids = (todo.rows ?? []).map((r) => r.customer_id).filter(Boolean);
  // a name that can't be read never hides someone who is waiting
  const people = useLoad(() => loadAll(ids), [[...new Set(ids)].sort().join(",")]);
  const all = useMemo(() => (todo.rows ?? []).map((row) => ({ row, name: callerName(personName(people.data?.[row.customer_id])), words: rowWords(row, { receptionist, tz, reasons: CB_REASON, stopWords: row.kind === "callback" ? paymentStopStatus(row.item, todo.stop) : null }) })), [todo.rows, todo.stop, people.data, receptionist, tz]);
  const q = search.trim().toLowerCase();
  const found = q ? all.filter(({ name, words }) => `${name} ${words.what} ${words.more}`.toLowerCase().includes(q)) : all;
  const last = Math.max(0, Math.ceil(found.length / PAGE_SIZE) - 1), at = Math.min(page, last), shown = found.slice(at * PAGE_SIZE, (at + 1) * PAGE_SIZE);
  useFirst(onFirst, shown[0]?.row.target ?? null);
  return (
    <>
      <ListProblem stale={todo.rows && todo.error} names={people.error} onRetry={todo.reload} onNames={people.reload} />
      {!todo.rows ? (todo.error ? <StateView state="error" title="Who is waiting didn't load" detail={todo.error} onRetry={todo.reload} retrying={todo.loading} /> : <StateView state="loading" rows={5} />)
        : !found.length ? (q ? <StateView state="empty" title="Nobody matches" detail="Try other words. All calls searches every call." /> : <StateView state="empty" title="Nobody is waiting" detail={`When a caller asks for a person, a call is missed or a call back is due, it shows here. ${receptionist} handles the rest.`} />)
          : (
            <>
              {Object.entries(SECTIONS).map(([id, title]) => {
                const rows = shown.filter(({ row }) => row.section === id);
                return rows.length > 0 && (
                  <ListGroup key={id} title={title}>
                    {rows.map(({ row, name, words }) => <ListItem key={row.key} href={hrefOf(row.target)} target={row.target} current={isOpen(row.target)} onOpen={onOpen} name={name} when={whenWords(row.item.created_at, tz)} {...words} />)}
                  </ListGroup>
                );
              })}
              <PageRow page={at} total={found.length} shown={shown.length} size={PAGE_SIZE} hasNext={at < last} busy={false} onPrev={() => setPage(at - 1)} onNext={() => setPage(at + 1)} noun="person" nounMany="people" />
            </>
          )}
    </>
  );
}

const HANDLED = "id, customer_id, from_number, status, summary, metadata, duration_seconds, created_at, escalation_reason, escalation_resolved_at";
function Behind({ show, businessId, tz, refreshKey, hrefOf, isOpen, onOpen, onFirst, onShowOpen }) {
  const [page, setPage] = useState(0);
  const { data: read, error, loading, reload } = useLoad(async () => {
    const q = show === "handled"
      ? supabase.from("calls_view").select(HANDLED, { count: "exact" }).eq("business_id", businessId).eq("needs_human", true).not("escalation_resolved_at", "is", null).order("escalation_resolved_at", { ascending: false })
      : supabase.from("callbacks").select("*", { count: "exact" }).eq("business_id", businessId).in("status", CB_CLOSED).order("completed_at", { ascending: false, nullsFirst: false });
    const { data, count, error: failure } = await q.order("id").range(page * PAGE_SIZE, (page + 1) * PAGE_SIZE - 1);
    if (failure) throw failure;
    const people = await loadPeople(data.map((c) => c.customer_id)).catch(() => null);
    return { page, rows: data, total: count ?? data.length, people: people ?? {}, noNames: !people };
  }, [businessId, refreshKey, page, show]);
  const data = read?.page === page ? read : null;
  const target = (c) => (show === "handled" ? { call: c.id } : c.call_id ? { call: c.call_id } : { callback: c.id });
  useFirst(onFirst, data?.rows[0] ? target(data.rows[0]) : null);
  return (
    <>
      <Button variant="outline" onClick={onShowOpen}>Back to who is waiting</Button>
      <ListProblem stale={data && error} names={data?.noNames} onRetry={reload} onNames={reload} />
      {!data ? (error ? <StateView state="error" title="The list didn't load" detail={error} onRetry={reload} retrying={loading} /> : <StateView state="loading" rows={5} />)
        : !data.rows.length ? <StateView state="empty" title={show === "handled" ? "Nothing handled yet" : "Nothing finished yet"} detail={show === "handled" ? "Callers someone has dealt with are kept here." : "Finished callbacks are kept here, with what happened."} />
          : (
            <>
              <ListGroup title={show === "handled" ? "Handled callers" : "Finished callbacks"}>
                {data.rows.map((c) => {
                  const t = target(c), name = callerName(personName(data.people[c.customer_id])), [label, tone] = show === "handled" ? ["Handled", "success"] : CB_STATUS[c.status] ?? ["Done", ""];
                  const why = escalationWords(c.escalation_reason);
                  return <ListItem key={c.id} href={hrefOf(t)} target={t} current={isOpen(t)} onOpen={onOpen} name={name} when={timeAgo(show === "handled" ? c.escalation_resolved_at : c.completed_at ?? c.updated_at)}
                    what={show === "handled" ? whatHappened(c) : c.summary?.trim() || (CB_REASON[c.reason] ?? "Call back")} more={show === "handled" ? (why.emergency ? "Emergency reported" : why.text.replace(/\.$/, "")) : whenWords(c.created_at, tz)} badge={label} tone={tone || "neutral"} />;
                })}
              </ListGroup>
              <PageRow page={page} total={data.total} shown={data.rows.length} size={PAGE_SIZE} hasNext={(page + 1) * PAGE_SIZE < data.total} busy={loading} onPrev={() => setPage(page - 1)} onNext={() => setPage(page + 1)} noun={show === "handled" ? "caller" : "callback"} />
            </>
          )}
    </>
  );
}
