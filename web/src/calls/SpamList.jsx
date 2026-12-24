// Spam: the calls that look like spam (spam_incidents, the same review queue as Spam protection), to check first and then confirmed. The
// database shows them to an owner, Admin or manager only. No row shows a phone number.
import { useEffect, useState } from "react";
import { StateView } from "@/components/zv/StateView.jsx";
import { PAGE_SIZE, loadPeople, plural, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { supabase } from "../supabase";
import { callerName, spamWhy, whenWords } from "./callWords";
import { ListProblem } from "./CallList";
import { ListGroup, ListItem, PageRow } from "./parts";

export const TO_CHECK = ["new", "under_review", "escalated"];
const COLUMNS = "id, status, action, customer_id, reasons, occurrences, last_source_id, last_seen_at";
const MOST = 100;   // to check at once; the rest follow as these are decided
export const spamCalls = (query, businessId, statuses) => query.eq("business_id", businessId).eq("channel", "call").eq("last_source_table", "calls").not("last_source_id", "is", null).in("status", statuses);

export function SpamList({ businessId, tz, refreshKey, hrefOf, isOpen, onOpen, onFirst }) {
  const [page, setPage] = useState(0);
  const { data: read, error, loading, reload } = useLoad(async () => {
    const [check, sure] = await Promise.all([
      spamCalls(supabase.from("spam_incidents").select(COLUMNS), businessId, TO_CHECK).order("last_seen_at", { ascending: false }).order("id").limit(MOST),
      spamCalls(supabase.from("spam_incidents").select(COLUMNS, { count: "exact" }), businessId, ["confirmed_spam"]).order("last_seen_at", { ascending: false }).order("id").range(page * PAGE_SIZE, (page + 1) * PAGE_SIZE - 1),
    ]);
    if (check.error || sure.error) throw check.error ?? sure.error;
    const people = await loadPeople([...check.data, ...sure.data].map((i) => i.customer_id)).catch(() => null);
    return { page, check: check.data, sure: sure.data, total: sure.count ?? sure.data.length, people: people ?? {}, noNames: !people };
  }, [businessId, refreshKey, page]);
  const data = read?.page === page ? read : null;
  const first = (data?.check[0] ?? data?.sure[0])?.last_source_id ?? null;
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { onFirst(first ? { call: first } : null); }, [first]);
  const row = (i) => {
    const target = { call: i.last_source_id }, check = TO_CHECK.includes(i.status), stopped = ["blocked", "restricted"].includes(i.action);
    return <ListItem key={i.id} href={hrefOf(target)} target={target} current={isOpen(target)} onOpen={onOpen} name={callerName(personName(data.people[i.customer_id]))} when={whenWords(i.last_seen_at, tz)}
      what={spamWhy(i)} more={i.occurrences > 1 ? `${plural(i.occurrences, "call")}${stopped ? ", stopped automatically" : ""}` : stopped ? "Stopped automatically" : ""} badge={check ? "Please check" : "Spam"} tone={check ? "warning" : "neutral"} />;
  };
  if (!data) return error ? <StateView state="error" title="The spam list didn't load" detail={error} onRetry={reload} retrying={loading} /> : <StateView state="loading" rows={4} />;
  return (
    <>
      <ListProblem stale={error} names={data.noNames} onRetry={reload} onNames={reload} />
      {!data.check.length && !data.sure.length && <StateView state="empty" title="No spam calls" detail="Calls that look like spam show here, so you can check them." />}
      {data.check.length > 0 && <ListGroup title="Please check">{data.check.map(row)}</ListGroup>}
      {data.check.length === MOST && <p className="tw:m-0 tw:px-1 tw:text-xs tw:text-muted-foreground">Showing the latest {MOST}. More show here as you decide on these.</p>}
      {data.sure.length > 0 && (
        <>
          <ListGroup title="Spam">{data.sure.map(row)}</ListGroup>
          <PageRow page={page} total={data.total} shown={data.sure.length} size={PAGE_SIZE} hasNext={(page + 1) * PAGE_SIZE < data.total} busy={loading} onPrev={() => setPage(page - 1)} onNext={() => setPage(page + 1)} noun="spam caller" />
        </>
      )}
    </>
  );
}
