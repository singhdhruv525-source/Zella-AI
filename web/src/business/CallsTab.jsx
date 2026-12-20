// One business's page, Calls tab (UI-10 part a): the last CALL_DAYS days of calls, paged and masked, from zella_admin_calls (the same list
// as AI and phone's Calls view, which masks the caller in the database). No search box here: searching by digits would let
// anyone with businesses.view confirm a caller's full number (critic, BIZ-22). "See all" opens AI and phone, Calls.
// In the owner's UI Kit (owner-approved mock-up, 20 Dec 2026): a kit card and table; Open shows the call in AI and phone.
import { useState } from "react";
import { navigate } from "../router";
import { PAGE, duration, rpc, useLoad, words } from "../admin/adminOps";
import { formatDateTime } from "../ownerFormat";
import { Btn, Card, Empty, KitTable, Note, Pill } from "./shared";
import { callerWord } from "../lib/callerNumber.js";
import { StateView } from "@/components/zv/StateView.jsx";

const CALL_DAYS = 365;   // the tab's window; older calls are on AI and phone, Calls
const since = (days) => new Date(Date.now() - days * 864e5).toISOString();
const tone = (s) => (s === "completed" || s === "answered" ? "success" : s === "missed" || s === "failed" ? "danger" : "neutral");

export default function CallsTab({ data, businessId }) {
  const [offset, setOffset] = useState(0);
  const list = useLoad(() => rpc("zella_admin_calls", {
    p_from: since(CALL_DAYS), p_to: null, p_business: businessId, p_direction: null, p_status: null, p_outcome: null,
    p_failed_only: false, p_q: null, p_limit: PAGE, p_offset: offset,
  }), [businessId, offset, data]);   // data: each reload of the page (Refresh included) reads the calls again
  // to_number is often not recorded; the business's own number is what callers dialled
  const own = data.numbers?.rows?.[0]?.e164 ?? null;
  const rows = list.data?.rows;
  const total = list.data?.total ?? 0;
  const last = Math.min(offset + PAGE, total);
  return (
    <Card title="Calls" description={`Calls from the last year (${data.callCount} in all). Callers' numbers are never shown.`}
      action={<Btn onClick={() => navigate("/ai-phone/calls")}>See all in AI and phone</Btn>}>
      {list.error ? <StateView state="error" detail={list.error} onRetry={list.reload} retrying={list.loading} />
        : list.loading && !rows ? <StateView state="loading" />
        : !rows?.length ? <Empty icon="call">No calls in the last year. Calls appear once the phone number and AI receptionist are connected; older ones are in AI and phone.</Empty>
        : (
          <>
            <KitTable rows={rows} columns={[
              ["When", (r) => formatDateTime(r.started_at ?? r.created_at)],
              ["Direction", (r) => words(r.direction)],
              ["Caller", (r) => callerWord(r)],
              ["Number", (r) => r.number ?? own ?? "Not recorded"],
              ["Status", (r) => <Pill tone={tone(r.status)}>{words(r.status)}</Pill>],
              ["Length", (r) => duration(r.duration_seconds)],
              ["Outcome", (r) => (r.outcome ? words(r.outcome) : "Not set")],
              ["", (r) => <Btn variant="ghost" onClick={() => navigate(`/ai-phone/calls/${r.id}`)} aria-label={`Open the call of ${formatDateTime(r.started_at ?? r.created_at)}`}>Open</Btn>, "tw:text-right"],
            ]} />
            {total > PAGE || offset > 0 ? (
              <div className="tw:mt-3 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
                <span className="tw:text-sm tw:text-muted-foreground">{offset >= total ? `Nothing on this page, ${total} in all` : `Showing ${offset + 1} to ${last} of ${total}`}</span>
                <span className="tw:flex tw:gap-2">
                  <Btn disabled={offset === 0} onClick={() => setOffset(Math.max(0, offset - PAGE))}>Previous</Btn>
                  <Btn disabled={last >= total} onClick={() => setOffset(offset + PAGE)}>Next</Btn>
                </span>
              </div>
            ) : null}
            <Note>Open shows the call's explainer in AI and phone. No search here: searching by digits would confirm a caller's number.</Note>
          </>
        )}
    </Card>
  );
}
