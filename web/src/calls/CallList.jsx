// All calls and Missed: one list by day, filtered, searched and paged by the server over the whole call history
// (sql/zella_calls_search_page.sql; before it is applied, zella_calls_page without search, days and Outgoing). It carries no transcripts or
// recording links, and never shows a phone number.
import { useCallback, useEffect } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { PAGE_SIZE, loadPeople, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { formatTime } from "../businessTime";
import { useServerPages, useSettled } from "../crm/paging";
import { filterOf, listArgs, missingFunction } from "./callsHub";
import { OUTCOMES, byDay, callerName, lengthWords, missedWords, oneLine, resultWords, whatHappened } from "./callWords";
import { ListGroup, ListItem, PageRow } from "./parts";

export function ListProblem({ stale, names, onRetry, onNames }) {
  return (
    <>
      {stale && <Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={onRetry}>Try again</Button>}>{stale}</Notice>}
      {names && <Notice tone="warning" icon="person" role="alert" title="The callers' names didn't load" action={<Button variant="outline" onClick={onNames}>Try again</Button>}>Every call is still listed.</Notice>}
    </>
  );
}

// what else is known about a call, on one small line
function details(call, nameOf) {
  const followUp = (call.follow_ups ?? []).some((f) => !f.done), length = lengthWords(call.duration_seconds);
  // why a call was missed already says how long it lasted
  return [call.direction === "outbound" && "Outgoing", length !== "–" && call.status !== "missed" && length, call.outcome && !["spam", "other"].includes(call.outcome) && OUTCOMES[call.outcome],
    call.assigned_to && `With ${nameOf[call.assigned_to] ?? "a team member"}`, followUp && "Follow up set"];
}

export function CallList({ businessId, tz, view, search: text, range, filter: asked, transcripts, basic, onBasic, refreshKey, receptionist, nameOf, hrefOf, isOpen, onOpen, onFirst, onClear }) {
  const search = useSettled(text), filter = filterOf(view, asked, basic);
  const onError = useCallback((error) => { if (basic || !missingFunction(error)) return false; onBasic(); return true; }, [basic, onBasic]);
  const list = useServerPages(basic ? "zella_calls_page" : "zella_calls_search_page", listArgs({ businessId, view, filter, transcripts, search, range, tz, basic }), PAGE_SIZE, { onError });
  const { reload, rows } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  const ids = [...new Set(rows.map((c) => c.customer_id).filter(Boolean))].sort();
  const people = useLoad(() => loadPeople(ids), [ids.join(",")]);
  const missed = view === "missed", narrowed = Boolean((!basic && (search.trim() || range)) || (!missed && (filter !== "all" || transcripts)));
  const first = list.status === "loading" ? null : rows[0]?.id ?? null;
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { onFirst(first ? { call: first } : null); }, [first]);
  return (
    <div className="tw:flex tw:flex-col tw:gap-3" aria-busy={list.loading}>
      <ListProblem stale={list.status === "stale" && list.error} names={people.error} onRetry={reload} onNames={people.reload} />
      {list.status === "loading" ? <StateView state="loading" rows={5} />
        : list.status === "failed" ? <StateView state="error" title="The calls didn't load" detail={list.error} onRetry={reload} retrying={list.loading} />
          : !rows.length ? (
            <div className="tw:flex tw:flex-col tw:items-center tw:pb-8">
              {narrowed ? <StateView state="empty" title="No calls match" detail="Try other words, other days or another filter." />
                : <StateView state="empty" title={missed ? "No missed calls" : "No calls yet"} detail={missed ? "Calls nobody answered show here, with why when we know it." : `When someone calls your Zella Voice number, ${receptionist} answers and the call shows here with what they asked.`} />}
              {narrowed && <Button variant="outline" onClick={onClear}>Clear search and filters</Button>}
            </div>
          ) : (
            <>
              {byDay(rows, tz).map(([day, calls]) => (
                <ListGroup key={day} title={day}>
                  {calls.map((c) => {
                    const result = resultWords(c, receptionist), target = { call: c.id }, why = missed && c.summary?.trim() ? missedWords(c) : null;
                    return <ListItem key={c.id} href={hrefOf(target)} target={target} current={isOpen(target)} onOpen={onOpen} name={callerName(personName(people.data?.[c.customer_id]))} when={formatTime(c.created_at, tz)}
                      what={whatHappened(c)} more={oneLine(why !== "Missed call" && why, ...details(c, nameOf))} badge={result.label} tone={result.tone} />;
                  })}
                </ListGroup>
              ))}
              <PageRow page={list.shownPage} total={list.total} shown={rows.length} size={PAGE_SIZE} hasNext={list.hasNext} busy={list.loading} onPrev={list.prev} onNext={list.next} noun="call" />
            </>
          )}
    </div>
  );
}
