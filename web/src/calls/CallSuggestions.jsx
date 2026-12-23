// What the receptionist noticed on calls. Nothing changes until someone accepts. On the open call: what it noticed on that call. On All calls:
// one button with how many there are to review, which opens them all.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { explain, plural, useLoad } from "../BusinessShared";
import { useStopped } from "../paymentStopContext";
import { supabase } from "../supabase";
import { suggestionFacts, suggestionOpen } from "./callWords";
import { BOX, MUTED } from "./parts";

const INTENT_LABEL = { book_appointment: "Wants to book", reschedule: "Wants to reschedule", cancel: "Wants to cancel", question: "Had a question", quote_request: "Asked for a quote", complaint: "Complaint", callback_request: "Wants a call back", message: "Left a message", emergency: "Emergency", sales_lead: "New inquiry", other: "Other" };
const INTENT_TONE = { emergency: "danger", complaint: "danger", sales_lead: "info", quote_request: "info" };

function useSuggestions(workspace, refreshKey, onNotice) {
  const [busy, setBusy] = useState(null);
  const { data, reload } = useLoad(async () => {
    const res = await supabase.rpc("zella_call_insights_list", { p_business_id: workspace.id, p_limit: 200 });
    if (res.error) return [];
    return (res.data ?? []).filter((i) => i.review_status === "new");
  }, [workspace.id, refreshKey]);
  async function review(id, action) {
    setBusy(id);
    const res = await supabase.rpc("zella_review_call_insight", { p_insight_id: id, p_action: action });
    setBusy(null);
    if (res.error) { onNotice?.(explain(res.error)); return; }
    onNotice?.(action === "accept" ? (res.data?.customer_updated ? "Saved to the customer." : "Marked as reviewed.") : "Suggestion dismissed.");
    reload();
  }
  return { list: data ?? [], busy, review };
}

function Suggestion({ i, workspace, busy, review }) {
  const stopped = useStopped(), found = suggestionFacts(i.details), open = suggestionOpen(i.unresolved).join("; ");
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3">
      <div className="tw:min-w-0 tw:flex-1 tw:basis-60">
        <StatusBadge tone={INTENT_TONE[i.intent] ?? "neutral"}>{INTENT_LABEL[i.intent] ?? "Other"}</StatusBadge>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:font-medium">{i.summary}</p>
        {found.length > 0 && <p className={MUTED}>{found.join(", ")}</p>}
        {open && <p className={MUTED}>Still open: {open}</p>}
      </div>
      {workspace.role !== "viewer" && !stopped && (
        <div className="tw:flex tw:gap-2">
          <Button disabled={busy === i.id} onClick={() => review(i.id, "accept")}>Accept</Button>
          <Button variant="outline" disabled={busy === i.id} onClick={() => review(i.id, "dismiss")}>Dismiss</Button>
        </div>
      )}
    </div>
  );
}

export function CallInsight({ call, workspace, refreshKey, onNotice }) {
  const { list, busy, review } = useSuggestions(workspace, refreshKey, onNotice), mine = list.filter((i) => i.call_id === call.id);
  if (!mine.length) return null;
  return (
    <section aria-label="Suggestions from this call" className={BOX}>
      <h3 className="tw:m-0 tw:border-b tw:border-border tw:px-4 tw:py-3 tw:text-sm tw:font-semibold">Suggestions from this call</h3>
      <div className="tw:px-4">{mine.map((i) => <Suggestion key={i.id} i={i} workspace={workspace} busy={busy} review={review} />)}</div>
    </section>
  );
}

export function CallSuggestions({ workspace, refreshKey, onNotice }) {
  const { list, busy, review } = useSuggestions(workspace, refreshKey, onNotice);
  const [open, setOpen] = useState(false);
  if (!list.length) return null;
  return (
    <>
      <Button variant="outline" onClick={() => setOpen(true)}><Icon name="lightbulb" size="sm" />{plural(list.length, "suggestion")} to review</Button>
      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="zv tw:max-h-[85dvh] tw:overflow-y-auto tw:sm:max-w-2xl">
          <DialogHeader><DialogTitle>Suggestions from recent calls</DialogTitle><DialogDescription>{plural(list.length, "call")} to review. Nothing changes until you accept.</DialogDescription></DialogHeader>
          <div className="tw:divide-y tw:divide-border">{list.map((i) => <Suggestion key={i.id} i={i} workspace={workspace} busy={busy} review={review} />)}</div>
        </DialogContent>
      </Dialog>
    </>
  );
}
