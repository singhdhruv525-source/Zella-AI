// One business's page, Calls tab, in the kit's layout (owner-approved mock-ups KitBusinessTabs.jsx and
// KitBusinessSetupTabs.jsx): the last CALL_DAYS days of calls, paged, from zella_admin_calls (the same list as AI and
// phone's Calls view). Each row says when (with the direction), what happened, the status and the length. No caller
// number is shown, not even a masked one (owner, 13 Dec 2026; PRV-7): the rows come from sectionKit.js callRows, which
// never copies them. No search box: searching by digits would let anyone with businesses.view confirm a caller's full
// number (BIZ-22). No status filter either: the read filters by one exact status or outcome only, so Answered and
// Transferred can't be asked for honestly. "See all" opens AI and phone, Calls. Rows don't open anything: this tab
// never had a call detail.
import { useState } from "react";
import { navigate } from "../router";
import { PAGE, rpc, useLoad } from "../admin/adminOps";
import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { formatCount } from "../lib/format.js";
import { BodyState, EmptyBlock, Pager, Section } from "./kit";
import { callRows, listState, pagerView, wentLive } from "./sectionKit.js";

const CALL_DAYS = 365;   // the tab's window; older calls are on AI and phone, Calls
const since = (days) => new Date(Date.now() - days * 864e5).toISOString();

export default function CallsTab({ data, b, businessId, setTab }) {
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc("zella_admin_calls", {
    p_from: since(CALL_DAYS), p_to: null, p_business: businessId, p_direction: null, p_status: null, p_outcome: null,
    p_failed_only: false, p_q: null, p_limit: PAGE, p_offset: offset,
  }), [businessId, offset, data]);   // data: each reload of the page (Refresh included) reads the calls again
  const state = listState(list);
  const rows = state === "ready" ? callRows(list.data?.rows) : [];
  const total = Number(list.data?.total);
  const found = state === "ready" || state === "empty" ? (Number.isFinite(total) ? `, ${formatCount(total)} in all` : "") : "";
  return (
    <Section flush title="Calls"
      description={`Calls from the last year${found}. Callers' numbers are never shown here.`}
      action={<Button type="button" variant="outline" size="sm" onClick={() => navigate("/ai-phone/calls")}>See all in AI and phone</Button>}>
      {state === "loading" && <BodyState state="loading" rows={5} />}
      {state === "error" && <BodyState state="error" title="Calls didn't load" detail="Nothing was changed. Try again, or see them in AI and phone." onRetry={list.reload} retrying={list.loading} />}
      {/* a later page that came back empty (the list shrank) keeps the pager to go back, never "no calls" */}
      {state === "empty" && offset === 0 && (wentLive(b)
        ? <EmptyBlock icon="call" title="No calls in the last year">Calls show here as callers ring. Older ones are in AI and phone.</EmptyBlock>
        : <EmptyBlock icon="call" title="No calls yet"
            action={<Button type="button" variant="outline" onClick={() => setTab("phone")}>Go to Phone & integrations</Button>}>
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
              <TableRow key={r.id}>
                <TableCell className="tw:ps-6 tw:py-3 tw:whitespace-normal">
                  <div>{r.whenIso ? <time dateTime={r.whenIso}>{r.when}</time> : r.when}</div>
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
      {(state === "ready" || state === "empty") && <Pager view={pagerView(list.data?.total, offset, PAGE)} busy={list.loading}
        onPrev={() => setOffset(Math.max(0, offset - PAGE))} onNext={() => setOffset(offset + PAGE)} />}
    </Section>
  );
}
