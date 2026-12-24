import { useState } from "react";
import { supabase } from "./supabase";
import { Icon, Pill } from "./BusinessUI";
import { formatDay, formatTime, timeAgo } from "./businessTime";
import { clock, friendly, transcriptLines, callResult } from "./BusinessShared";
import { escalationWords } from "./callCard.js";
import { waitsForPerson } from "./calls/callWords";

// A call that was handed to a person, and what a call page shows of it. One person's own page: clients/ClientPage.jsx.
export const isOpenEscalation = waitsForPerson;

// Why a call was handed to a person, in words (UX-10, BRD-4: callCard.js holds the one label map). An emergency says so
// first, in the danger tone, with what to do next. `children` adds actions (the profile's Call now).
export function HandOver({ reason, extra, children }) {
  const w = escalationWords(reason);
  return (
    <div className={`ba-banner alert ba-handover${w.emergency ? " emergency" : ""}`} role="alert">
      <span><strong>{w.title}</strong> {w.text}{extra ? ` ${extra}` : ""}</span>
      {children}
    </div>
  );
}

export const ESCALATION_REASONS = [
  "Caller asked for a person",
  "Medical or urgent question",
  "Complaint or upset caller",
  "Billing or insurance",
  "AI receptionist couldn't answer",
  "Other",
];

// Flag a call for a human, or mark a hand-off as dealt with.
export function EscalationControls({ call, onChanged, onNotice, compact }) {
  const [reason, setReason] = useState(ESCALATION_REASONS[0]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const open = isOpenEscalation(call);

  // The database records who did it and when, and checks the person belongs to this business.
  async function save(flag, message) {
    setBusy(true);
    setError("");
    const { error: updateError } = await supabase.rpc("zella_call_set_escalation", { p_call_id: call.id, p_flag: flag, p_reason: flag ? reason : null });
    setBusy(false);
    if (updateError) return setError(friendly(updateError));
    onNotice?.(message);
    onChanged?.();
  }

  const resolve = () => save(false, "handoff marked as handled.");

  const flag = () => save(true, "Flagged for a human.");

  return (
    <div className={`ba-escalate ${compact ? "compact" : ""}`}>
      {error && <div className="ba-banner error">{error}</div>}
      {open ? (
        <button type="button" className="ba-btn primary sm" disabled={busy} onClick={resolve}>
          <Icon name="task_alt" size="sm" />Mark handled
        </button>
      ) : call.needs_human ? (
        <span className="ba-muted">Handled {timeAgo(call.escalation_resolved_at)}</span>
      ) : (
        <>
          <select value={reason} onChange={(e) => setReason(e.target.value)} aria-label="Reason for handoff" disabled={busy}>
            {ESCALATION_REASONS.map((r) => <option key={r}>{r}</option>)}
          </select>
          <button type="button" className="ba-btn sm danger-outline" disabled={busy} onClick={flag}>
            <Icon name="support_agent" size="sm" />Needs a person
          </button>
        </>
      )}
    </div>
  );
}

// Staff and view-only members don't receive transcripts unless the owner allowed it (calls_view), so an empty one
// for them says who can read it instead of claiming none was saved.
export const CONTENT_ROLES = ["owner", "admin", "manager"];
export function Transcript({ transcript, role }) {
  const lines = transcriptLines(transcript);
  if (!lines.length) {
    return <p className="ba-muted">{role && !CONTENT_ROLES.includes(role)
      ? "Transcripts and recordings are shown to owners, admins and managers (and to staff if the owner allows it)."
      : "No transcript was saved for this call."}</p>;
  }
  return (
    <div className="ba-transcript">
      {lines.map((l, i) => {
        const ai = /assistant|ai|bot/i.test(l.who);
        return (
          <p key={i} className={ai ? "ai" : "caller"}>
            {l.who && <b>{ai ? "AI receptionist" : "Caller"}</b>}
            {l.text}
          </p>
        );
      })}
    </div>
  );
}

export function CallCard({ call, tz, role, defaultOpen, onChanged, onNotice }) {
  const [open, setOpen] = useState(Boolean(defaultOpen));
  const missed = call.status === "missed";
  const flagged = isOpenEscalation(call);
  return (
    <article className={`ba-item ${flagged ? "alert" : ""}`}>
      <button type="button" className="ba-item-head" onClick={() => setOpen(!open)} aria-expanded={open}>
        <div className="ba-item-name">
          <Icon name={missed ? "phone_missed" : call.direction === "outbound" ? "call_made" : "call_received"} size="sm" />
          <span>{formatDay(call.created_at, tz)}, {formatTime(call.created_at, tz)}</span>
        </div>
        <div className="ba-item-meta">
          {flagged && <Pill tone="danger">Needs a person</Pill>}
          <Pill tone={callResult(call).tone}>{callResult(call).label}</Pill>
          <span>{call.ai_handled ? "AI receptionist" : "Team"}, {clock(call.duration_seconds)}</span>
          <Icon name={open ? "expand_less" : "expand_more"} size="sm" />
        </div>
      </button>
      {call.summary && <p className="ba-item-text">{call.summary}</p>}
      {call.needs_human && call.escalation_reason && <p className="ba-item-text"><strong>Why:</strong> {escalationWords(call.escalation_reason).emergency ? "Emergency reported." : escalationWords(call.escalation_reason).text}</p>}
      {open && call.recording_url && (
        <audio className="ba-audio" controls preload="none" src={call.recording_url}>
          <a href={call.recording_url}>Listen to the recording</a>
        </audio>
      )}
      {open && <Transcript transcript={call.transcript} role={role} />}
      <EscalationControls call={call} onChanged={onChanged} onNotice={onNotice} compact />
    </article>
  );
}
