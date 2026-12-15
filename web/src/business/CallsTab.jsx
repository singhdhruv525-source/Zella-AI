// One business's page, Calls tab, in the kit's layout (owner-approved mock-ups KitBusinessTabs.jsx and
// KitBusinessSetupTabs.jsx): the last CALL_DAYS days of calls, paged, from zella_admin_calls (the same list as AI and
// phone's Calls view). Each row says when (with the direction), what happened, the status and the length. No caller
// number is shown, not even a masked one (owner, 13 Dec 2026; PRV-7): the rows come from sectionKit.js callRows, which
// never copies them. No search box: searching by digits would let anyone with businesses.view confirm a caller's full
// number (BIZ-22). The filter tabs (All, Answered, Transferred, Missed; owner, 13 Dec 2026) send p_filter (#805); a
// server without it answers the plain list and the tabs hide. A row opens the call in a side panel (the kit's Sheet)
// from zella_admin_call_detail, the read AI and phone's call panel uses; the AI's summary shows only after an admin who
// may opens it, which the server records. Refresh reads the list again (data in the read's dependencies).
import { useRef, useState } from "react";
import { navigate } from "../router";
import { rpc, useLoad } from "../admin/adminOps";
import { Button } from "@/components/ui/button";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";
import { formatCount } from "../lib/format.js";
import { BodyState, EmptyBlock, Facts, Pager, Section } from "./kit";
import { CALL_FILTERS, callArgs, callDetailView, callRows, callsReader, listState, pagerView, wentLive } from "./sectionKit.js";

const CALL_DAYS = 365;   // the tab's window; older calls are on AI and phone, Calls
const CALLS_PAGE = 10;   // ten a page, near the owner-approved mock-up's five (compare/differences.md, 13 Dec 2026)
const since = (days) => new Date(Date.now() - days * 864e5).toISOString();

// One call in the kit's Sheet: focus stays inside, Escape and Close shut it and focus goes back to the row's button
function CallPanel({ id, tz, onClose }) {
  const [content, setContent] = useState(false);
  const picked = id;
  const r = useLoad(() => rpc("zella_admin_call_detail", { p_call_id: picked, p_with_content: content }), [picked, content]);
  const v = callDetailView(r.data, tz);
  return (
    <SheetContent side="right" className="zv tw:w-full tw:gap-0 tw:overflow-y-auto tw:sm:max-w-md">
      <SheetHeader className="tw:border-b tw:p-6 tw:pe-14">
        <SheetTitle className="tw:text-lg">{v ? v.what : "Call"}</SheetTitle>
        <SheetDescription>{v ? `${v.when}, ${v.direction.toLowerCase()}` : "One call to this business. Callers' numbers are never shown here."}</SheetDescription>
      </SheetHeader>
      <div className="tw:flex tw:flex-col tw:gap-4 tw:p-6">
        {r.loading && !r.data ? <BodyState state="loading" rows={4} />
          : r.error || !v ? <BodyState state="error" title="This call didn't load" detail="Nothing was changed. Try again, or open it in AI and phone." onRetry={r.reload} retrying={r.loading} />
          : <>
            <div><StatusBadge tone={v.status.tone}>{v.status.word}</StatusBadge></div>
            <Facts rows={[["When", v.whenIso ? <time key="when" dateTime={v.whenIso}>{v.when}</time> : v.when], ["Direction", v.direction], ["What happened", v.what],
              ["Length", v.length], ["Answered by", v.answeredBy], ["Transfer", v.transfer]]} />
            <div className="tw:flex tw:flex-col tw:gap-2 tw:border-t tw:pt-4 tw:text-sm">
              <h3 className="tw:m-0 tw:text-sm tw:font-semibold">Summary</h3>
              {v.summary ? <p className="tw:m-0 tw:break-words">{v.summary}</p>
                : v.opened ? <p className="tw:m-0 tw:text-muted-foreground">No summary was recorded for this call.</p>
                : v.canOpenSummary ? <>
                  <p className="tw:m-0 tw:text-muted-foreground">Opening the call's notes (its summary, if one was recorded) is recorded in the audit log under your name.</p>
                  <div><Button type="button" variant="outline" size="sm" onClick={() => setContent(true)} disabled={r.loading}>Open the call's notes</Button></div>
                </> : <p className="tw:m-0 tw:text-muted-foreground">No summary to show. Opening one needs a role that manages phone numbers, and a call that recorded one.</p>}
            </div>
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Callers' numbers are never shown here. Call recording stays off until legal review.</p>
          </>}
        <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:pt-4">
          <Button type="button" variant="outline" onClick={onClose}>Back to calls</Button>
          <Button type="button" variant="ghost" onClick={() => navigate("/ai-phone/calls")}>Open AI and phone</Button>
        </div>
      </div>
    </SheetContent>
  );
}

export default function CallsTab({ data, b, businessId, setTab }) {
  const [offset, setOffset] = useState(0);
  const [filter, setFilter] = useState(null);
  // false once the server answered that it has no p_filter (before #805): the tabs hide and the plain list shows
  // one unsupported answer turns the filter off for that page load only; each reload (Refresh) asks the server again
  const [filterOffFor, setFilterOffFor] = useState(null);
  const filterOn = filterOffFor === null || filterOffFor !== data;
  const [picked, setPicked] = useState(null);
  // the read, and on a server without p_filter its one plain fallback (callsReader): the rerun the cleared filter
  // starts shares that query, never sends a second (CodeAnt on #816)
  // the page load shown now: an unsupported answer to a read from before a Refresh changes nothing (CodeAnt on #816)
  const shownData = useRef(data);
  shownData.current = data;
  const reader = useRef(null);
  if (!reader.current) reader.current = callsReader((a) => rpc("zella_admin_calls", a));
  const list = useLoad(() => reader.current({
    key: [businessId, offset, data], filterOn, filter,
    args: (f, withFilter) => callArgs(businessId, { offset, from: since(CALL_DAYS), limit: CALLS_PAGE, filter: f, withFilter }),
    turnOff: () => { if (shownData.current !== data) return; setFilterOffFor(data); setFilter(null); },
  }), [businessId, offset, filter, data]);   // data: each reload of the page (Refresh included) reads the calls again
  const state = listState(list);
  // the business's own clock (DB-10): "Today, 10:42 AM", with the exact time on hover
  const tz = data?.business?.timezone ?? b?.timezone ?? "America/New_York";
  const rows = state === "ready" ? callRows(list.data?.rows, tz) : [];
  const total = Number(list.data?.total);
  const found = state === "ready" || state === "empty" ? (Number.isFinite(total) ? `, ${formatCount(total)} in all` : "") : "";
  const label = CALL_FILTERS.find(([k]) => k === filter)?.[1] ?? "All";
  // the row's button that opened the panel: focus goes back to it when the panel closes (UX-17)
  const opener = useRef(null);
  const open = (id, el = null) => { opener.current = el ?? (typeof document !== "undefined" ? document.activeElement : null); setPicked(id); };
  const close = () => { setPicked(null); const el = opener.current; requestAnimationFrame(() => el?.isConnected && el.focus()); };
  return (
    <Section flush title="Calls"
      description={state === "empty" && !filter && offset === 0 && !wentLive(b) ? "No calls yet. Callers' numbers are never shown here."
        : `Calls from the last year${filter ? `, ${label.toLowerCase()}` : ""}${found}. Callers' numbers are never shown here.`}
      action={<Button type="button" variant="outline" size="sm" onClick={() => navigate("/ai-phone/calls")}>See all in AI and phone</Button>}>
      {filterOn && <div role="group" aria-label="Show calls" className="tw:m-0 tw:flex tw:flex-wrap tw:gap-1 tw:border-b tw:px-6 tw:py-3">
        <div className="tw:inline-flex tw:max-w-full tw:flex-wrap tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-1">
          {CALL_FILTERS.map(([k, l]) => (
            <button key={l} type="button" aria-pressed={filter === k} onClick={() => { setFilter(k); setOffset(0); }}
              className={cn("tw:h-8 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm tw:outline-none tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring",
                filter === k ? "tw:bg-card tw:font-semibold tw:text-foreground tw:shadow-sm" : "tw:text-muted-foreground tw:hover:text-foreground")}>{l}</button>
          ))}
        </div>
      </div>}
      {state === "loading" && <BodyState state="loading" rows={5} />}
      {state === "error" && <BodyState state="error" title="Calls didn't load" detail="Nothing was changed. Try again, or see them in AI and phone." onRetry={list.reload} retrying={list.loading} />}
      {/* a later page that came back empty (the list shrank) keeps the pager to go back, never "no calls" */}
      {state === "empty" && offset === 0 && (filter
        ? <EmptyBlock icon="call" title={`No ${label.toLowerCase()} calls in the last year`}>Choose All to see every call.</EmptyBlock>
        : wentLive(b)
          ? <EmptyBlock icon="call" title="No calls in the last year">Calls show here as callers ring. Older ones are in AI and phone.</EmptyBlock>
          : <EmptyBlock icon="call" title="No calls yet"
              action={<Button type="button" variant="outline" onClick={() => setTab("phone")}>Go to Phone and integrations</Button>}>
              Calls appear here once the phone number and the AI receptionist are connected and the business goes live.
            </EmptyBlock>)}
      {state === "ready" && (
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="tw:ps-6">When</TableHead>
              <TableHead>What happened</TableHead>
              <TableHead className="tw:hidden tw:sm:table-cell">Status</TableHead>
              <TableHead className="tw:pe-6 tw:text-end">Length</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {rows.map((r) => (
              <TableRow key={r.id} className="tw:cursor-pointer" onClick={(e) => { if (!e.target.closest("button")) open(r.id, e.currentTarget.querySelector("button")); }}>
                <TableCell className="tw:ps-6 tw:py-3 tw:whitespace-normal">
                  {/* the row's own button, so the keyboard opens the call too (UX-17) */}
                  <button type="button" className="tw:rounded-sm tw:text-start tw:font-medium tw:text-foreground tw:underline-offset-4 tw:outline-none tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring" onClick={(e) => open(r.id, e.currentTarget)}
                    aria-label={`Open the call of ${r.when}`}>{r.whenIso ? <time dateTime={r.whenIso} title={r.exact}>{r.when}</time> : r.when}</button>
                  <div className="tw:text-sm tw:text-muted-foreground">{r.direction}</div>
                  {/* on a phone the status column folds under the time, still as a word (UX-14, UX-21) */}
                  <div className="tw:mt-1 tw:sm:hidden"><StatusBadge tone={r.status.tone}>{r.status.word}</StatusBadge></div>
                </TableCell>
                <TableCell className="tw:whitespace-normal">{r.what}</TableCell>
                <TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone={r.status.tone}>{r.status.word}</StatusBadge></TableCell>
                <TableCell className="tw:pe-6 tw:text-end tw:tabular-nums">{r.length}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      )}
      {(state === "ready" || state === "empty") && <Pager view={pagerView(list.data?.total, offset, CALLS_PAGE)} busy={list.loading}
        onPrev={() => setOffset(Math.max(0, offset - CALLS_PAGE))} onNext={() => setOffset(offset + CALLS_PAGE)} />}
      <Sheet open={Boolean(picked)} onOpenChange={(o) => { if (!o) close(); }}>
        {picked && <CallPanel key={picked} id={picked} tz={tz} onClose={close} />}
      </Sheet>
    </Section>
  );
}
