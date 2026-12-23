// What the receptionist noticed on recent calls. Nothing changes until someone accepts.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { explain, plural, useLoad } from "../BusinessShared";
import { useStopped } from "../paymentStopContext";
import { supabase } from "../supabase";
import { CARD } from "./parts";

const INTENT_LABEL = { book_appointment: "Wants to book", reschedule: "Wants to reschedule", cancel: "Wants to cancel", question: "Had a question", quote_request: "Asked for a quote", complaint: "Complaint", callback_request: "Wants a call back", message: "Left a message", emergency: "Emergency", sales_lead: "New inquiry", other: "Other" };
const INTENT_TONE = { emergency: "danger", complaint: "danger", sales_lead: "info", quote_request: "info" };

export function CallSuggestions({ workspace, refreshKey, onNotice }) {
  const [busy, setBusy] = useState(null);
  const stopped = useStopped();
  const { data, reload } = useLoad(async () => {
    const res = await supabase.rpc("zella_call_insights_list", { p_business_id: workspace.id, p_limit: 20 });
    if (res.error) return [];
    return (res.data ?? []).filter((i) => i.review_status === "new");
  }, [workspace.id, refreshKey]);
  if (!data?.length) return null;

  async function review(id, action) {
    setBusy(id);
    const res = await supabase.rpc("zella_review_call_insight", { p_insight_id: id, p_action: action });
    setBusy(null);
    if (res.error) { onNotice?.(explain(res.error)); return; }
    onNotice?.(action === "accept" ? (res.data?.customer_updated ? "Saved to the customer." : "Marked as reviewed.") : "Suggestion dismissed.");
    reload();
  }

  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>Suggestions from recent calls</CardTitle><CardDescription>{plural(data.length, "call")} to review. Nothing changes until you accept.</CardDescription></CardHeader>
      <CardContent>
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">
          {data.map((i) => {
            const d = i.details ?? {};
            const found = ["name", "email", "service", "preferred_time"].filter((k) => d[k]).map((k) => `${k.replace("_", " ")}: ${d[k]}`);
            const open = (i.unresolved ?? []).map((u) => u.summary ?? u.kind).join("; ");
            return (
              <li key={i.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3">
                <div className="tw:min-w-0 tw:flex-1 tw:basis-60">
                  <StatusBadge tone={INTENT_TONE[i.intent] ?? "neutral"}>{INTENT_LABEL[i.intent] ?? "Other"}</StatusBadge>
                  <p className="tw:m-0 tw:mt-1 tw:text-sm tw:font-medium">{i.summary}</p>
                  {found.length > 0 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{found.join(", ")}</p>}
                  {open && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Still open: {open}</p>}
                </div>
                {workspace.role !== "viewer" && !stopped && (
                  <div className="tw:flex tw:gap-2">
                    <Button disabled={busy === i.id} onClick={() => review(i.id, "accept")}>Accept</Button>
                    <Button variant="outline" disabled={busy === i.id} onClick={() => review(i.id, "dismiss")}>Dismiss</Button>
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      </CardContent>
    </Card>
  );
}
