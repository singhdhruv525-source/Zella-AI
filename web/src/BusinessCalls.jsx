import { Fragment, useEffect, useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill, initials, personName } from "./BusinessUI";
import { formatDay, formatTime, timeAgoLabel, todayInput, zonedDateTime } from "./businessTime";
import { Empty, Notice, PAGE_SIZE, PageHead, Pager, Segment, clock, explain, loadPeople, plural, useLoad, callResult } from "./BusinessShared";
import { EscalationControls, HandOver, Transcript, isOpenEscalation } from "./BusinessProfile";
import { Assignee, useRoster } from "./BusinessLeads";
import { CB_REASON, when } from "./BusinessWork";
import { useServerPages } from "./crm/paging";
import { formatPhone } from "./lib/format";
import { alertEmailWords, callFromLink } from "./emergencyEmailState";
import { CALL_FACT, NARROW_PHONE_QUERY, callFacts } from "./callCard.js";
import { useMatchMedia } from "./navigation/usePhoneLayout.js";
import { usePhoneUi } from "./navigation/phoneContext";
import { PhoneHead, PhoneRow, PhoneState } from "./crm/PhonePage";
import { callsLayout } from "./crm/callsLayout";
import { countTabs } from "./crm/pageSystem";
import { makeTerm } from "./businessWorkspace";
import { PickerChip } from "./ui/PickerChip";
import { assigneeOptions, choiceOptions, inboxCanEdit } from "./ui/pickerLogic";

/* Every call, what came of it, and who is looking after it. */

export const OUTCOMES = {
  resolved: "Resolved", booked: "Booked", callback_needed: "Callback needed", left_message: "Left a message",
  wrong_number: "Wrong number", spam: "Spam", other: "Other",
};
const OUTCOME_TONE = { resolved: "success", booked: "success", callback_needed: "warning", left_message: "", wrong_number: "", spam: "", other: "" };

// Recordings are shown unless the call was marked as not consented. A list row (zella_calls_page) carries only
// whether one may be shown (recording_allowed); the link itself comes with the full call, read when it is opened.
export const recordingAllowed = (call) => call.recording_url !== undefined
  ? Boolean(call.recording_url) && call.metadata?.recording_consent !== false
  : Boolean(call.recording_allowed);

// The emergency email for this call, as the outbox really has it (owner decisions, 4 Dec 2026; UX-2). Asked only for a
// call the AI receptionist handed over as an emergency. Before sql/zella_emergency_alert_email.sql is applied the read
// doesn't exist and nothing is shown.
function EmergencyEmail({ call, tz }) {
  const isEmergency = call.escalation_reason === "emergency";
  const state = useLoad(async () => {
    if (!isEmergency) return null;
    const { data, error } = await supabase.rpc("zella_call_alert_email", { p_call_id: call.id });
    if (error?.code === "PGRST202") return null;
    if (error) throw error;
    return data;
  // asked again whenever the call's details are read again (a new call object), so an open dialog doesn't keep showing
  // "queued" after the emails went; useLoad drops an older answer that arrives late
  }, [call, isEmergency]);
  if (!isEmergency) return null;
  if (state.loading && !state.data) return <section aria-live="polite"><h3 className="ba-sub">Emergency email</h3><p className="ba-muted">Checking the emergency email…</p></section>;
  if (state.error) return <section><h3 className="ba-sub">Emergency email</h3><Notice plain error={`Couldn't check the emergency email. ${state.error}`} onRetry={state.reload} /></section>;
  const last = state.data?.last_sent_at ? `${formatDay(state.data.last_sent_at, tz)}, ${formatTime(state.data.last_sent_at, tz)}` : null;
  const words = alertEmailWords(state.data, last);
  if (!words) return null;
  return (
    <section aria-live="polite">
      <h3 className="ba-sub">Emergency email</h3>
      <div className="ba-kn-head"><Pill tone={words.tone}>{words.label}</Pill></div>
      <p className="ba-item-text">{words.text}</p>
    </section>
  );
}

function CallDetail({ call, person, followUps, roster, workspace, onClose, onChanged, onNotice, onOpenPerson, drawer = false, chips = false, userId }) {
  const canEdit = inboxCanEdit(workspace.role);
  const tz = workspace.timezone;
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [outcome, setOutcome] = useState(call.outcome ?? "");
  const [note, setNote] = useState(call.outcome_note ?? "");
  const [cb, setCb] = useState(null);
  const [lead, setLead] = useState(null);
  const missed = call.status === "missed";
  const number = person?.phone ?? call.from_number;
  // under 640 wide Call back is the one primary button, pinned to the bottom of the sheet within thumb reach (D-82)
  const narrow = useMatchMedia(NARROW_PHONE_QUERY);
  const pinCallBack = Boolean(narrow && number);
  const facts = callFacts(call, { result: callResult(call.status), length: clock(call.duration_seconds),
    outcome: call.outcome ? { label: OUTCOMES[call.outcome], tone: OUTCOME_TONE[call.outcome] } : null });

  async function run(key, work, message, after) {
    setBusy(key);
    setError("");
    const { data, error: failure } = await work();
    setBusy("");
    if (failure) { setError(explain(failure)); return null; }
    if (message) onNotice(message);
    onChanged();
    after?.(data);
    return data ?? true;
  }
  const saveOutcome = (event) => {
    event.preventDefault();
    if (!outcome) return setError("Choose what happened.");
    run("outcome", () => supabase.rpc("zella_call_update", { p_call_id: call.id, p_outcome: outcome, p_note: note.trim() || null }), "Outcome saved.");
  };
  const assign = (value) => run("assign", () => supabase.rpc("zella_call_update", value ? { p_call_id: call.id, p_assign_to: value } : { p_call_id: call.id, p_unassign: true }), "Assignment saved.");
  const schedule = (event) => {
    event.preventDefault();
    run("cb", () => supabase.rpc("zella_call_schedule_callback", { p_call_id: call.id, p_preferred_at: zonedDateTime(cb.date, cb.time, tz).toISOString(), p_summary: null, p_priority: "normal" }), "Callback scheduled.", () => setCb(null));
  };
  const createLead = (event) => {
    event.preventDefault();
    run("lead", () => supabase.rpc("zella_call_create_lead", { p_call_id: call.id, p_first_name: lead.first.trim() || null, p_last_name: lead.last.trim() || null }), null, (res) => {
      setLead(null);
      onNotice(res?.result === "needs_review" ? "This number may already be in your list. A task was added to check." : res?.result === "matched" ? "Linked to the person already on file." : "Lead created.");
    });
  };
  const followedUp = () => run("followed", () => supabase.rpc("zella_call_mark_followed_up", { p_call_id: call.id }), "Missed call marked as followed up.");

  return (
    <Modal wide popup={drawer} drawer={drawer} icon="call" title={personName(person) ?? (call.from_number ? formatPhone(call.from_number) : "Unknown caller")} onClose={onClose} busy={Boolean(busy)}
      description={`${call.direction === "outbound" ? "Outgoing" : "Incoming"} call, ${formatDay(call.created_at, tz)}, ${formatTime(call.created_at, tz)}`}
      sheet={pinCallBack ? "half" : undefined}
      footer={pinCallBack ? <a className="ba-btn primary ba-call-primary" href={`tel:${number}`}><Icon name="call" size="sm" />Call back</a> : undefined}>
      <div className="ba-modal-body">
        {error && <p className="ba-error" role="alert">{error}</p>}
        {isOpenEscalation(call) && <HandOver reason={call.escalation_reason} />}
        <EmergencyEmail call={call} tz={tz} />

        <div className="ba-call-head">
          <dl className="ba-call-facts">
            {facts.map((f) => <div key={f.key}><dt>{f.label}</dt><dd>{f.tone === undefined ? f.value : <Pill tone={f.tone}>{f.value}</Pill>}</dd></div>)}
          </dl>
          <div className="ba-call-actions">
            {number && !pinCallBack && <a className="ba-btn sm" href={`tel:${number}`}><Icon name="call" size="sm" />Call back</a>}
            {person ? <button type="button" className="ba-btn sm" onClick={() => onOpenPerson(person.id)}><Icon name="person" size="sm" />Open profile</button>
              : number && <button type="button" className="ba-btn sm" onClick={() => setLead({ first: "", last: "" })}><Icon name="person_add" size="sm" />Create lead</button>}
            <button type="button" className="ba-btn sm" onClick={() => setCb({ date: todayInput(tz), time: "10:00" })}>Schedule callback</button>
            {missed && !call.metadata?.followed_up_at && <button type="button" className="ba-btn sm" disabled={Boolean(busy)} onClick={followedUp}>Mark followed up</button>}
          </div>
        </div>

        {lead && (
          <form className="ba-form-grid ba-finish" onSubmit={createLead}>
            <Field label="First name"><input value={lead.first} onChange={(e) => setLead({ ...lead, first: e.target.value })} autoFocus /></Field>
            <Field label="Last name"><input value={lead.last} onChange={(e) => setLead({ ...lead, last: e.target.value })} /></Field>
            <p className="ba-muted full">Uses {formatPhone(call.from_number)}. If they're already in your list, the call links to them instead.</p>
            <div className="full ba-form-actions"><button type="submit" className="ba-btn primary sm" disabled={Boolean(busy)}>Create lead</button><button type="button" className="ba-btn sm" onClick={() => setLead(null)}>Cancel</button></div>
          </form>
        )}
        {cb && (
          <form className="ba-form-grid ba-finish" onSubmit={schedule}>
            <Field label="Day"><input type="date" min={todayInput(tz)} value={cb.date} onChange={(e) => setCb({ ...cb, date: e.target.value })} required /></Field>
            <Field label="Time"><input type="time" value={cb.time} onChange={(e) => setCb({ ...cb, time: e.target.value })} required /></Field>
            <div className="full ba-form-actions"><button type="submit" className="ba-btn primary sm" disabled={Boolean(busy)}>Schedule</button><button type="button" className="ba-btn sm" onClick={() => setCb(null)}>Cancel</button></div>
          </form>
        )}

        {call.summary && <section><h3 className="ba-sub">Summary</h3><p className="ba-item-text">{call.summary}</p></section>}

        <h3 className="ba-sub">Outcome and owner</h3>
        <form className="ba-form-grid" onSubmit={saveOutcome}>
          {chips ? (
            // the redesign (owner, 9 Dec 2026): picker chips, not plain selects; the outcome is still saved with Save
            // outcome, the owner at once, as before
            <div className="full zpk-row" role="group" aria-label="Outcome and owner">
              <PickerChip label="What happened?" kind="badge" options={choiceOptions(OUTCOMES, OUTCOME_TONE, "Not set")} value={outcome}
                readOnly={!canEdit} disabled={Boolean(busy)} onChange={setOutcome} />
              <PickerChip label="Assigned to" kind="person" options={assigneeOptions(roster.list, userId)} value={call.assigned_to ?? ""}
                readOnly={!canEdit} disabled={Boolean(busy)} onChange={assign} />
            </div>
          ) : <>
            <Field label="What happened?">
              <select value={outcome} onChange={(e) => setOutcome(e.target.value)}>
                <option value="">Not set</option>
                {Object.entries(OUTCOMES).map(([k, l]) => <option key={k} value={k}>{l}</option>)}
              </select>
            </Field>
            <Field label="Assigned to">
              <select value={call.assigned_to ?? ""} disabled={Boolean(busy)} onChange={(e) => assign(e.target.value)}>
                <option value="">Unassigned</option>
                {roster.list.map((m) => <option key={m.user_id} value={m.user_id}>{m.name}</option>)}
              </select>
            </Field>
          </>}
          <Field label="Note" full><input value={note} onChange={(e) => setNote(e.target.value)} placeholder="Optional" /></Field>
          <div className="full ba-form-actions"><button type="submit" className="ba-btn primary sm" disabled={Boolean(busy)}>Save outcome</button></div>
        </form>

        <h3 className="ba-sub">Follow up</h3>
        {!followUps.length ? <p className="ba-muted">No follow up linked to this call.</p> : (
          <ul className="ba-threads">
            {followUps.map((f) => (
              <li key={f.id}>
                <span className="ba-thread-icon"><Icon name="phone_callback" size="sm" /></span>
                <div><strong>{f.kind === "callback" ? (CB_REASON[f.reason] ?? "Callback") : "Follow up call"}</strong><small>{f.done ? "Done" : `Due ${when(f.due_at, tz)}`}</small></div>
              </li>
            ))}
          </ul>
        )}

        {recordingAllowed(call) && (
          <section>
            <h3 className="ba-sub">Recording</h3>
            <audio className="ba-audio" controls preload="none" src={call.recording_url}><a href={call.recording_url}>Listen to the recording</a></audio>
            <p className="ba-muted">Only share recordings where callers were told the call is recorded.</p>
          </section>
        )}
        {call.recording_url && !recordingAllowed(call) && <p className="ba-muted">A recording exists but is hidden because the caller didn't agree to be recorded.</p>}
        <section><h3 className="ba-sub">Transcript</h3><Transcript transcript={call.transcript} role={workspace.role} /></section>
        <section><h3 className="ba-sub">Handed to a person</h3><EscalationControls call={call} onChanged={onChanged} onNotice={onNotice} chips={chips} /></section>
      </div>
    </Modal>
  );
}

const INTENT_LABEL = { book_appointment: "Wants to book", reschedule: "Wants to reschedule", cancel: "Wants to cancel", question: "Had a question", quote_request: "Asked for a quote", complaint: "Complaint", callback_request: "Wants a call back", message: "Left a message", emergency: "Emergency", sales_lead: "New inquiry", other: "Other" };
const INTENT_TONE = { emergency: "danger", complaint: "danger", sales_lead: "info", quote_request: "info" };

// What the AI noticed on recent calls. Nothing changes until someone accepts.
function CallSuggestions({ workspace, refreshKey, onNotice }) {
  const [busy, setBusy] = useState(null);
  const { data, loading, reload } = useLoad(async () => {
    const res = await supabase.rpc("zella_call_insights_list", { p_business_id: workspace.id, p_limit: 20 });
    if (res.error) return [];
    return (res.data ?? []).filter((i) => i.review_status === "new");
  }, [workspace.id, refreshKey]);
  if (loading || !data?.length) return null;

  async function review(id, action) {
    setBusy(id);
    const res = await supabase.rpc("zella_review_call_insight", { p_insight_id: id, p_action: action });
    setBusy(null);
    if (res.error) { onNotice?.(explain(res.error)); return; }
    onNotice?.(action === "accept" ? (res.data?.customer_updated ? "Saved to the customer." : "Marked as reviewed.") : "Suggestion dismissed.");
    reload();
  }

  return (
    <section className="ba-panel" aria-label="Suggestions from recent calls">
      <div className="ba-panel-head"><h2>Suggestions from recent calls</h2><span className="ba-muted">{plural(data.length, "call")} to review. Nothing changes until you accept.</span></div>
      <div className="ba-panel-body">
        {data.map((i) => {
          const d = i.details ?? {};
          const found = ["name", "email", "service", "preferred_time"].filter((k) => d[k]).map((k) => `${k.replace("_", " ")}: ${d[k]}`);
          return (
            <div key={i.id} className="ba-suggestion">
              <div>
                <Pill tone={INTENT_TONE[i.intent] ?? ""}>{INTENT_LABEL[i.intent] ?? "Other"}</Pill>{" "}
                <strong>{i.summary}</strong>
                {found.length > 0 && <small className="ba-muted" style={{ display: "block" }}>{found.join(", ")}</small>}
                {(i.unresolved ?? []).length > 0 && <small className="ba-muted" style={{ display: "block" }}>Still open: {(i.unresolved ?? []).map((u) => u.summary ?? u.kind).join("; ")}</small>}
              </div>
              <div className="ba-actions">
                <button type="button" className="ba-btn" disabled={busy === i.id} onClick={() => review(i.id, "accept")}>Accept</button>
                <button type="button" className="ba-btn ghost" disabled={busy === i.id} onClick={() => review(i.id, "dismiss")}>Dismiss</button>
              </div>
            </div>
          );
        })}
      </div>
    </section>
  );
}

const FILTERS = [["all", "All"], ["answered", "Answered"], ["missed", "Missed"], ["ai", "Handled by AI receptionist"], ["human", "Needs a person"], ["recorded", "Recordings"]];

/**
 * Show server-filtered call history and fetch full details only when a call is opened.
 * transcriptsOnly includes calls with a transcript or an allowed recording.
 * List, contact-name, and detail failures are displayed with separate retry actions.
 */
export function CallsPage({ workspace, refreshKey, onNotice, onOpenPerson, transcriptsOnly, redesign = false, industry, focus, onGo, canGo, onNewCallback, userId }) {
  const tz = workspace.timezone;
  // the redesign (owner, 9 Dec 2026, D-274: Calls is its own page): the family's filter order and words
  // (crm/callsLayout.js); it opens on the family's first tab, or on the one Today asked for (Missed)
  const term = makeTerm(workspace);
  const [filter, setFilter] = useState(() => (redesign && !transcriptsOnly ? callsLayout({ industry, role: workspace.role, term, focus }).initial : "all"));
  // a link from the emergency email opens its call (/app/calls?call=<id>); the id is then taken out of the address
  const [openId, setOpenId] = useState(() => (typeof window === "undefined" ? null : callFromLink(window.location.search)));
  useEffect(() => {
    const url = new URL(window.location.href);
    if (!url.searchParams.has("call")) return;
    url.searchParams.delete("call");
    window.history.replaceState(window.history.state, "", url.pathname + url.search + url.hash);
  }, []);
  const roster = useRoster(workspace);
  // B3-05: filtered and paged by the server across the whole call history. The list carries no transcripts or
  // recording links; the call that is opened is read in full from calls_view, under the same privacy rules.
  const list = useServerPages("zella_calls_page", { p_business_id: workspace.id, p_filter: filter, p_transcripts_only: Boolean(transcriptsOnly) }, PAGE_SIZE);
  const { reload } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  const visible = list.rows;
  const peopleIds = visible.map((c) => c.customer_id).filter(Boolean);
  const people = useLoad(async () => loadPeople(peopleIds), [[...new Set(peopleIds)].sort().join(",")]);
  const data = { people: people.data ?? {} };
  const error = list.status === "stale" ? `${list.error} Showing the last list loaded.` : list.error;
  const missedOpen = Number(list.data?.missed_open) || 0;
  const detail = useLoad(async () => {
    if (!openId) return null;
    const res = await supabase.from("calls_view").select("*").eq("business_id", workspace.id).eq("id", openId).maybeSingle();
    if (res.error) throw res.error;
    return res.data;
  }, [workspace.id, openId, list.data]);
  const open = openId && detail.data?.id === openId ? detail.data : null;
  const openFollowUps = visible.find((c) => c.id === openId)?.follow_ups ?? [];

  const { phone } = usePhoneUi();
  const layout = redesign && !transcriptsOnly ? callsLayout({ industry, role: workspace.role, term, missedOpen }) : null;
  const desk = Boolean(layout) && !phone;
  const Wrap = desk ? "div" : Fragment;   // the live page keeps its markup exactly
  const primary = layout?.actions[0];
  const nameOf = (c) => personName(data.people[c.customer_id]) ?? (c.from_number ? formatPhone(c.from_number) : "Unknown caller");
  const resultOf = (c) => (c.status === "missed" && c.metadata?.followed_up_at ? "Missed, followed up" : callResult(c.status).label);
  const emptyFor = layout ? layout.empty[filter === "all" ? "all" : "filtered"] : null;

  return (
    <Wrap {...(desk ? { className: "crm-page crm-calls" } : {})}>
      {layout ? (
        <PhoneHead workspace={workspace} className="crm-band" title={layout.title} line={layout.line}
          tabs={{ label: "Call filter", groups: [{ key: "filter", label: "Call filter", tabs: countTabs(layout.filters.map(([k, l]) => [k, l, null])) }],
            current: filter, onSelect: setFilter, idPrefix: "calls-filter", controls: () => null }}
          actions={desk && primary ? [{ key: primary.key, node: (
            <button type="button" className="owner-primary-button" onClick={onNewCallback}><Icon name={primary.icon} size="sm" />{primary.label}</button>
          ) }] : []} />
      ) : <PageHead
        crumb={transcriptsOnly ? "AI receptionist / Transcripts" : "Calls and messages / Calls"}
        title={transcriptsOnly ? "Transcripts" : "Calls"}
        sub={transcriptsOnly ? "What callers said and how your AI receptionist answered." : missedOpen ? `${plural(missedOpen, "missed call")} still waiting for a follow up.` : "Every call, what came of it, and who is following up."}
      >
        <Segment label="Call filter" value={filter} onChange={setFilter} options={FILTERS} />
      </PageHead>}
      {desk && (
        <div className="crm-toolbar" role="toolbar" aria-label="Call tools">
          <div className="crm-tools">
            <button type="button" className="ba-btn sm crm-tool" onClick={reload} disabled={list.loading}><Icon name="refresh" size="sm" />Refresh</button>
          </div>
          <div className="crm-tools crm-tools-end">
            {layout.links.filter((x) => !canGo || canGo(x.page)).map((x) => (
              <button key={x.page} type="button" className="ba-btn sm crm-tool" onClick={() => onGo?.(x.page)}><Icon name={x.icon} size="sm" />{x.label}</button>
            ))}
          </div>
        </div>
      )}

      <Notice error={error} onRetry={reload} />
      {people.error && <Notice error="Couldn't load the names for these calls. Numbers are shown instead." onRetry={people.reload} />}
      {openId && detail.error && <Notice error={`Couldn't open that call. ${detail.error}`} onRetry={detail.reload} />}
      {openId && !detail.loading && !detail.error && detail.data === null && <Notice plain error="That call isn't in this business, or you can't see it." />}
      {!transcriptsOnly && <CallSuggestions workspace={workspace} refreshKey={refreshKey} onNotice={onNotice} />}
      <section className={layout ? `ba-panel ${phone ? "crm-panel" : "td-card crm-calls-card"}` : "ba-panel"}>
        {list.loading && !list.data ? <div className="ba-panel-body"><p className="ba-muted">Loading…</p></div> : list.status === "failed" ? null : !visible.length ? (
          <div className="ba-panel-body">{emptyFor ? <Empty title={emptyFor.title}>{emptyFor.body}</Empty>
            : <Empty title={filter === "all" ? "No calls yet" : "No calls match"}>{filter === "all" ? "Calls appear here once your phone line is live." : "Try another filter."}</Empty>}</div>
        ) : layout && phone ? (
          <>
            <ul className="crm-list" aria-label="Calls">
              {visible.map((c) => {
                const missed = c.status === "missed";
                const state = isOpenEscalation(c) ? <PhoneState word="Needs a person" tone="danger" />
                  : <PhoneState word={resultOf(c)} tone={missed && !c.metadata?.followed_up_at ? "danger" : callResult(c.status).tone || "neutral"} />;
                const line = c.summary || (c.ai_handled ? `AI receptionist, ${clock(c.duration_seconds)}` : `Team, ${clock(c.duration_seconds)}`);
                return (
                  <PhoneRow key={c.id} lead={<Icon name={missed ? "phone_missed" : "call"} size="sm" />} name={nameOf(c)} meta={timeAgoLabel(c.created_at)}
                    line={line} state={state} label={`${nameOf(c)}, ${resultOf(c)}, ${timeAgoLabel(c.created_at)}. Open the call`} onOpen={() => setOpenId(c.id)} />
                );
              })}
            </ul>
            <Pager page={list.page} pages={list.pages} total={list.total} hasNext={list.hasNext} busy={list.loading}
              onPage={(n) => (n > list.page ? list.next() : list.prev())} noun="call" />
          </>
        ) : layout ? (
          <>
            <div className="ba-table-wrap crm-table-wrap" tabIndex={0}>
              <table className="ba-table crm-table">
                <thead><tr><th>Caller</th><th className="crm-col-status">{CALL_FACT.result}</th><th className="crm-col-time">When</th><th>{CALL_FACT.outcome}</th><th className="num">{CALL_FACT.length}</th><th>Assigned to</th><th className="col-actions"><span className="ba-sr">Details</span></th></tr></thead>
                <tbody>
                  {visible.map((c) => {
                    const person = data.people[c.customer_id];
                    const name = nameOf(c);
                    const openLinks = (c.follow_ups ?? []).filter((l) => !l.done).length;
                    // the whole row opens the call's drawer (recording, transcript, summary and its actions)
                    return (
                      <tr key={c.id} className="ao-clickable" onClick={(e) => { if (!e.target.closest("button, a")) setOpenId(c.id); }}>
                        <td><div className="ba-person"><div className="ba-avatar sm">{person ? initials(name) : <Icon name={c.status === "missed" ? "phone_missed" : "call"} size="sm" />}</div><div>
                          <button type="button" className="td-row-open crm-row-name" onClick={() => setOpenId(c.id)}>{name}</button>
                          <small className="owner-table-secondary">{c.ai_handled ? "AI receptionist" : "Team"}, {c.summary || (person ? formatPhone(c.from_number) : "not in your list yet")}</small></div></div></td>
                        <td className="crm-col-status">
                          {isOpenEscalation(c) ? <Pill tone="danger">Needs a person</Pill> : <Pill tone={callResult(c.status).tone}>{resultOf(c)}</Pill>}
                          {openLinks > 0 && <small className="owner-table-secondary">Follow up set</small>}
                        </td>
                        <td className="crm-col-time"><span title={`${formatDay(c.created_at, tz)} ${formatTime(c.created_at, tz)}`}>{timeAgoLabel(c.created_at)}</span></td>
                        <td>{c.outcome ? <Pill tone={OUTCOME_TONE[c.outcome]}>{OUTCOMES[c.outcome]}</Pill> : <span className="op-muted">None</span>}</td>
                        <td className="num">{clock(c.duration_seconds)}</td>
                        <td><Assignee id={c.assigned_to} nameOf={roster.nameOf} /></td>
                        <td className="col-actions">
                          <button type="button" className="ba-btn ghost sm crm-row-more" aria-label={`Details for ${name}`} title="Details" onClick={() => setOpenId(c.id)}><Icon name="more_horiz" size="sm" /></button>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
            <Pager page={list.page} pages={list.pages} total={list.total} hasNext={list.hasNext} busy={list.loading}
              onPage={(n) => (n > list.page ? list.next() : list.prev())} noun="call" />
          </>
        ) : (
          <>
            <div className="ba-table-wrap" tabIndex={0}>
              <table className="ba-table ba-calls-table">
                <thead><tr><th>Caller</th><th>When</th><th>{CALL_FACT.result}</th><th>{CALL_FACT.handledBy}</th><th>{CALL_FACT.length}</th><th>{CALL_FACT.outcome}</th><th>Assigned to</th><th /></tr></thead>
                <tbody>
                  {visible.map((c) => {
                    const person = data.people[c.customer_id];
                    const name = personName(person) ?? (c.from_number ? formatPhone(c.from_number) : "Unknown caller");
                    const missed = c.status === "missed";
                    const links = c.follow_ups ?? [];
                    const openLinks = links.filter((l) => !l.done).length;
                    return (
                      <tr key={c.id} onClick={() => setOpenId(c.id)} tabIndex={0} onKeyDown={(e) => e.key === "Enter" && setOpenId(c.id)}>
                        <td><div className="ba-person"><div className="ba-avatar sm">{initials(name)}</div><div><strong>{name}</strong><small>{person ? formatPhone(c.from_number) : "Not in your list yet"}</small></div></div></td>
                        <td><span title={`${formatDay(c.created_at, tz)} ${formatTime(c.created_at, tz)}`}>{timeAgoLabel(c.created_at)}</span></td>
                        <td><Pill tone={callResult(c.status).tone}>{missed && c.metadata?.followed_up_at ? "Missed, followed up" : callResult(c.status).label}</Pill></td>
                        <td>{c.ai_handled ? "AI receptionist" : "Team"}</td>
                        <td>{clock(c.duration_seconds)}</td>
                        <td>{c.outcome ? <Pill tone={OUTCOME_TONE[c.outcome]}>{OUTCOMES[c.outcome]}</Pill> : <span className="ba-muted">None</span>}</td>
                        <td><Assignee id={c.assigned_to} nameOf={roster.nameOf} /></td>
                        <td className="ba-actions ba-calls-flags">
                          {isOpenEscalation(c) && <Pill tone="danger">Needs a person</Pill>}
                          {openLinks > 0 && <Pill tone="info" >Follow up set</Pill>}
                          {recordingAllowed(c) && <Icon name="graphic_eq" size="sm" />}
                          {c.has_transcript && <Icon name="subject" size="sm" />}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
            <Pager page={list.page} pages={list.pages} total={list.total} hasNext={list.hasNext} busy={list.loading}
              onPage={(n) => (n > list.page ? list.next() : list.prev())} noun="call" />
          </>
        )}
      </section>

      {open && (
        <CallDetail
          key={open.id} call={open} person={data.people[open.customer_id]} followUps={openFollowUps} roster={roster} workspace={workspace}
          onClose={() => setOpenId(null)} onChanged={reload} onNotice={onNotice} drawer={desk} chips={Boolean(layout)} userId={userId}
          onOpenPerson={(id) => { setOpenId(null); onOpenPerson(id); }}
        />
      )}
    </Wrap>
  );
}
