import { useCallback, useEffect, useState } from "react";
import { supabase } from "./supabase";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/zv/Notice.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatDay, formatTime, timeAgo } from "./businessTime";
import { friendly } from "./BusinessShared";
import { humanize } from "./copy/labels";
import { sendReason } from "./copy/sendReasons";

// The messages Zella Voice sends for one booking: its confirmation and reminders (appointment_reminders) and its follow-ups
// (followup_tasks: no-show, thank-you). Every line shows what really happened, as the sending workflows recorded it.
// Nothing here sends anything: sending is done by the database and the n8n workflows. When texting or email is not
// connected yet, the workflows record "not sent" and this says so, instead of showing the message as delivered.
// A failed message can be retried by an owner, admin or manager (zella_retry_failed). Each message keeps one send
// record, so a retry never sends a second copy of something that already went out.

const RETRY_ROLES = ["owner", "admin", "manager"];
const TASK_LABEL = {
  no_show_follow_up: "No show follow up", post_visit_thank_you: "Thank you after the visit", post_appointment_follow_up: "Follow up after the visit",
  review_request: "Review request", reschedule_offer: "Offer to rebook", appointment_followup: "Follow up",
};
const CHANNEL = { sms: ["sms", "Text"], email: ["mail", "Email"], call: ["call", "Call"], voice: ["call", "Call"] };
const words = humanize;

// What one reminder or task line says, from its recorded status and reason.
function outcome(row, status, oneWord) {
  const reason = String(row.error ?? row.outcome_notes ?? row.outcome ?? "");
  if (row.status === "sent" || row.status === "completed" || row.status === "done") {
    const at = row.sent_at ?? row.completed_at;
    return { tone: "success", icon: "done_all", text: `Sent${at ? ` ${timeAgo(at)}` : ""}` };
  }
  if (row.status === "pending" || row.status === "claimed" || row.status === "processing") {
    const when = `${formatDay(row.due_at, row.tz)}, ${formatTime(row.due_at, row.tz)}`;
    if (status && !status.scheduler) return { tone: "neutral", icon: "schedule", text: `Due ${when}. Automatic sending is off, so it waits.` };
    if (status && row.channel === "sms" && !status.texts) return { tone: "neutral", icon: "schedule", text: `Due ${when}. Texting isn't connected yet, so it won't go out.` };
    if (status && row.channel === "email" && !status.emails) return { tone: "neutral", icon: "schedule", text: `Due ${when}. Email isn't connected yet, so it won't go out.` };
    return { tone: "info", icon: "schedule", text: `Due ${when}` };
  }
  // held (ARC-4): never "Sent" or "Not sent", nobody knows yet
  if (row.status === "unknown") return { tone: "warning", icon: "schedule", text: "May have been sent: no answer came back. It isn't sent again until it is checked." };
  if (row.status === "failed") return { tone: "danger", icon: "error", text: `Failed: ${sendReason(reason)}`, retry: true };
  if (row.status === "cancelled") {
    return { tone: "neutral", icon: "block", text: reason === "replaced" ? `Replaced after the ${oneWord.toLowerCase()} changed` : `Not needed${reason ? `: ${words(reason)}` : ""}` };
  }
  if (reason.startsWith("dry_run")) return { tone: "warning", icon: "science", text: "Not sent: test mode, no provider is connected yet" };
  if (reason === "cannot_contact") return { tone: "warning", icon: "do_not_disturb_on", text: "Not sent: no phone or email they agreed to" };
  return { tone: "warning", icon: "do_not_disturb_on", text: `Not sent${reason ? `: ${words(reason)}` : ""}` };
}

export function BookingMessages({ workspace, appt, tz, term }) {
  const [data, setData] = useState(null);
  const [busyId, setBusyId] = useState(null);
  const [error, setError] = useState("");
  const oneWord = term("appointment");

  const load = useCallback(async () => {
    const [reminders, tasks, status] = await Promise.all([
      supabase.from("appointment_reminders").select("id, kind, channel, hours_before, due_at, status, attempts, sent_at, error")
        .eq("business_id", workspace.id).eq("appointment_id", appt.id).order("due_at"),
      supabase.from("followup_tasks").select("id, kind, channel, due_at, status, attempts, outcome, outcome_notes, completed_at")
        .eq("business_id", workspace.id).eq("appointment_id", appt.id).order("due_at"),
      supabase.rpc("zella_messaging_status", { p_business_id: workspace.id }),
    ]);
    setData({
      rows: [
        ...(reminders.data ?? []).map((r) => ({ ...r, retryKind: "reminder", label: r.kind === "confirmation" ? `${oneWord} confirmation` : `Reminder${r.hours_before ? ` (${r.hours_before < 1 ? `${Math.round(r.hours_before * 60)} min` : `${Number(r.hours_before)} h`} before)` : ""}` })),
        ...(tasks.data ?? []).map((t) => ({ ...t, retryKind: "task", label: TASK_LABEL[t.kind] ?? words(t.kind) })),
      ].map((r) => ({ ...r, tz })),
      remindersError: reminders.error,
      tasksError: tasks.error,
      failedToLoad: Boolean(reminders.error || tasks.error),
      // Older databases don't have the status function yet: the lines still show, without the connection notes.
      status: status.error ? null : status.data,
    });
  }, [workspace.id, appt.id, oneWord, tz]);

  useEffect(() => { load(); }, [load]);

  async function retry(row) {
    setBusyId(row.id);
    setError("");
    const { error: e } = await supabase.rpc("zella_retry_failed", { p_business_id: workspace.id, p_kind: row.retryKind, p_id: row.id });
    setBusyId(null);
    if (e) {
      setError(String(e.message).includes("NOT_RETRYABLE") ? "This one can't be retried anymore. It already went out, or the time has passed." : friendly(e));
      return;
    }
    load();
  }

  if (!data) return <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">Loading…</p>;
  const { rows, status } = data, auto = status?.automations ?? {}, canRetry = RETRY_ROLES.includes(workspace.role);
  const off = status ? (!status.texts && !status.emails ? "Texts and emails aren't connected yet. Nothing is sent." : !status.texts ? "Texts aren't connected yet. No text is sent." : !status.emails ? "Email isn't connected yet. No email is sent." : !status.scheduler ? "Automatic sending is off. Nothing is sent." : null) : null;
  return (
    <div className="tw:flex tw:flex-col tw:gap-3">
      {off && <p className="tw:m-0 tw:flex tw:items-start tw:gap-3 tw:text-sm"><Icon name="info" size="sm" />{off}</p>}
      {error && <Notice tone="warning" icon="error" role="alert" title="Not sent">{error}</Notice>}
      {data.failedToLoad && <Notice tone="warning" icon="sms" role="alert" title="Some messages didn't load" action={<Button variant="outline" onClick={load}>Try again</Button>} />}
      {rows.length > 0 && <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
        {rows.map((row) => { const o = outcome(row, status, oneWord), [icon, channel] = CHANNEL[row.channel] ?? ["notifications", words(row.channel || "Message")]; return (
          <li key={`${row.retryKind}${row.id}`} className="tw:flex tw:items-center tw:gap-3"><Icon name={icon} size="sm" /><div className="tw:min-w-0 tw:flex-1 tw:text-sm"><p className="tw:m-0 tw:font-medium">{row.label}</p><p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{o.text}</p></div><StatusBadge tone={o.tone}>{channel}</StatusBadge>
            {o.retry && canRetry && <Button variant="outline" disabled={busyId === row.id} onClick={() => retry(row)}>{busyId === row.id ? "Sending…" : "Send again"}</Button>}</li>); })}
      </ul>}
      {!rows.length && !data.failedToLoad && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{status && auto.appointment_reminder !== "active" && auto.appointment_confirmation !== "active" ? "No messages. Confirmations and reminders are off in Automations." : "No messages yet"}</p>}
    </div>
  );
}
