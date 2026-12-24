// The Staff page's time off (D-383): requests to approve or decline with the appointments they affect, and what is approved. A team member sees their own requests.
import { useState } from "react";
import { cn } from "@/lib/utils";
import { AlertDialog, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { explain, useLoad } from "../BusinessShared";
import { call } from "../siva/useDraft";
import { H, MUTED, Who, soft } from "./parts";
import { affectsWords, datesWords, durationWords, refused } from "./staffModel";

export const useTimeOff = (id, past, key) => useLoad(() => call("zella_time_off_list", { p_business_id: id, p_past: past }), [id, past, key]);

// list: useTimeOff's answer. hideNone: beside the schedule, nothing is shown when nobody asks
export function Requests({ list, page, tz, words, onChanged, onNotice, onAll, hideNone, stopped }) {
  const [busy, setBusy] = useState(""), [problem, setProblem] = useState(""), rows = list.data?.requests ?? [], colors = Object.fromEntries(page.people.map((p) => [p.id, p.color]));
  if (hideNone && !rows.length && !list.error) return null;
  async function act(r, how) {
    setBusy(r.id); setProblem("");
    try { await (how === "withdraw" ? call("zella_time_off_remove", { p_business_id: page.of, p_id: r.id }) : call("zella_decide_time_off", { p_request_id: r.id, p_approve: how === "approve" })); onNotice(how === "approve" ? `Time off approved for ${r.name}.` : how === "withdraw" ? "Request withdrawn." : `Time off declined for ${r.name}.`); onChanged(); }
    catch (e) { setProblem(refused(e, explain)); list.reload(); } finally { setBusy(""); }
  }
  return (
    <Card className="tw:gap-3"><CardHeader><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{page.can_manage ? "Time off requests" : "Your requests"}</h2></CardTitle>{onAll && <CardAction className="tw:-mt-2.5 tw:-me-3"><Button type="button" variant="ghost" className={H} aria-label="View all time off" onClick={onAll}>View all</Button></CardAction>}</CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">{problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
        {list.error && !list.data ? <StateView state="error" title="The requests didn't load" detail={list.error} onRetry={list.reload} /> : !list.data ? <StateView state="loading" rows={2} /> : !rows.length ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No pending requests.</p>
          : <ul className="tw:m-0 tw:grid tw:list-none tw:gap-3 tw:p-0 tw:md:grid-cols-2">{rows.map((r) => <li key={r.id} className="tw:flex tw:flex-col tw:gap-3 tw:rounded-xl tw:p-4 tw:text-sm" style={soft(colors[r.staff_id])}><Who name={r.name} color={colors[r.staff_id]} plain note={[datesWords(r, tz), r.reason].filter(Boolean).join(". ")} />
            <span className="tw:flex tw:items-center tw:gap-2 tw:text-xs"><Icon name={r.affects ? "warning" : "check_circle"} size="sm" />{affectsWords(r.affects, words.booking, words.bookings)}</span>
            <span className="tw:mt-auto tw:flex tw:gap-2">{page.can_manage ? <><Button type="button" className={cn(H, "tw:flex-1")} disabled={stopped || Boolean(busy)} aria-label={`Approve ${r.name}, ${datesWords(r, tz)}`} onClick={() => act(r, "approve")}>{busy === r.id ? "Saving…" : "Approve"}</Button><Button type="button" variant="outline" className={cn(H, "tw:flex-1")} disabled={stopped || Boolean(busy)} aria-label={`Decline ${r.name}, ${datesWords(r, tz)}`} onClick={() => act(r, "decline")}>Decline</Button></>
              : <Button type="button" variant="outline" className={H} disabled={stopped || Boolean(busy)} onClick={() => act(r, "withdraw")}>Withdraw request</Button>}</span></li>)}</ul>}</CardContent></Card>
  );
}

export function TimeOff({ workspace, page, tz, now, words, refreshKey, onChanged, onNotice, stopped }) {
  const [past, setPast] = useState(false), list = useTimeOff(workspace.id, past, refreshKey), [gone, setGone] = useState(null), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const colors = Object.fromEntries(page.people.map((p) => [p.id, p.color])), titles = Object.fromEntries(page.people.map((p) => [p.id, p.title])), rows = list.data?.approved ?? [], can = page.can_manage && !stopped;
  const state = (r) => (past ? null : new Date(r.start) <= now ? ["Current", "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"] : ["Upcoming", "tw:bg-[var(--zella-info-bg)] tw:text-[var(--zella-info)]"]);
  async function remove() {
    setBusy(true); setProblem("");
    try { await call("zella_time_off_remove", { p_business_id: workspace.id, p_id: gone.id }); setGone(null); onNotice(`Time off removed for ${gone.name}.`); onChanged(); } catch (e) { setProblem(refused(e, explain)); } finally { setBusy(false); }
  }
  const button = (r) => can && !past && <Button type="button" variant="outline" className={H} aria-label={`Remove time off, ${r.name}, ${datesWords(r, tz)}`} onClick={() => { setProblem(""); setGone(r); }}>Remove</Button>;
  return (<>
    <Requests list={list} page={page} tz={tz} words={words} onChanged={onChanged} onNotice={onNotice} stopped={stopped} />
    <Card className="tw:gap-0 tw:overflow-hidden tw:py-0"><div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:p-5"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Approved time off</h2><Tabs value={past ? "past" : "next"} onValueChange={(v) => setPast(v === "past")} activationMode="manual"><TabsList aria-label="Approved time off" className="tw:h-auto!"><TabsTrigger value="next" className="tw:h-10 tw:px-5">Upcoming</TabsTrigger><TabsTrigger value="past" className="tw:h-10 tw:px-5">Past</TabsTrigger></TabsList></Tabs></div>
      {!list.data ? <div className="tw:px-5 tw:pb-5">{list.error ? <StateView state="error" title="Time off didn't load" detail={list.error} onRetry={list.reload} /> : <StateView state="loading" rows={3} />}</div>
        : !rows.length ? <div className="tw:border-t tw:border-border tw:p-5"><StateView state="empty" title={past ? "No past time off" : "No upcoming time off"} detail={past ? "Time off from the last 12 months shows here." : "Approved time off shows here, and those days can't be booked."} /></div> : <>
          <div className="tw:max-md:hidden" aria-busy={list.loading}><Table><TableHeader className="tw:border-t tw:border-border tw:bg-[var(--zella-alt)]"><TableRow className="tw:hover:bg-transparent">{[words.one, "Dates", "Duration", page.can_manage && "Reason", !past && "Status"].filter(Boolean).map((h, i) => <TableHead key={h} className={cn("tw:h-11 tw:text-xs", MUTED, !i && "tw:ps-5")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
            <TableBody>{rows.map((r) => { const s = state(r); return <TableRow key={r.id} className="tw:text-sm"><TableCell className="tw:py-3 tw:ps-5"><Who name={r.name} color={colors[r.staff_id]} note={titles[r.staff_id]} /></TableCell><TableCell className="tw:font-medium">{datesWords(r, tz)}</TableCell><TableCell>{durationWords(r, tz)}</TableCell>{page.can_manage && <TableCell className="tw:max-w-64 tw:truncate">{r.reason && r.reason !== "Time off" ? r.reason : <span className={MUTED}>–</span>}</TableCell>}{s && <TableCell><Badge className={s[1]}>{s[0]}</Badge></TableCell>}<TableCell className="tw:pe-5 tw:text-end">{button(r)}</TableCell></TableRow>; })}</TableBody></Table></div>
          <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:border-t tw:border-border tw:p-0 tw:md:hidden">{rows.map((r) => <li key={r.id} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:p-5 tw:text-sm"><Who name={r.name} color={colors[r.staff_id]} note={datesWords(r, tz)} />{button(r)}</li>)}</ul></>}</Card>
    <AlertDialog open={Boolean(gone)} onOpenChange={(o) => !o && !busy && setGone(null)}><AlertDialogContent className="zv"><AlertDialogHeader><AlertDialogTitle>Remove this time off?</AlertDialogTitle><AlertDialogDescription>{gone && `${gone.name} can be booked again on ${datesWords(gone, tz)}.`}</AlertDialogDescription></AlertDialogHeader>{problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}<AlertDialogFooter><AlertDialogCancel className={H} disabled={busy}>Cancel</AlertDialogCancel><Button type="button" className={H} disabled={busy} onClick={remove}>{busy ? "Removing…" : "Remove"}</Button></AlertDialogFooter></AlertDialogContent></AlertDialog>
  </>);
}
