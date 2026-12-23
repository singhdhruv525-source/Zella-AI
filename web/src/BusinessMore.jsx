import { useEffect, useMemo, useRef, useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill, initials, personName } from "./BusinessUI";
import { makeTerm } from "./businessWorkspace";
import { dayRange, formatDay, formatTime, msUntilNextDay, timeAgo } from "./businessTime";
import { APPT_LABEL, APPT_TONE, Empty, Notice, PageHead, Segment, SOURCE_LABELS, clock, friendly, loadPeople, noShowNotice, explain, orThrow, plural, setCheckIn, sourceLabel, useLoad, isAnswered } from "./BusinessShared";
import { CallCard, isOpenEscalation } from "./BusinessProfile";
import { RescheduleModal } from "./BusinessForms";
import { MoreReports } from "./BusinessReports";
import { humanize } from "./copy/labels";
import { formatPhone } from "./lib/format";

// Needs attention, Check-ins, Unified Inbox, Lead sources, Reports and
// Integrations. Everything is calculated from the business's own records.

function NameButton({ person, id, fallback, onOpenPerson }) {
  const name = personName(person) ?? fallback;
  const target = id ?? person?.id;
  if (!target) return <strong>{name}</strong>;
  return <button type="button" className="ba-namebtn strong" onClick={() => onOpenPerson(target)}>{name}</button>;
}

/* ---------------------------------------------------------------- */
/* Needs attention: hand-offs to a human                             */
/* ---------------------------------------------------------------- */

export function AttentionPage({ workspace, refreshKey, onNotice, onOpenPerson, onChanged }) {
  const tz = workspace.timezone;
  const [filter, setFilter] = useState("open");
  const { data, error, loading, reload } = useLoad(async () => {
    const calls = orThrow(await supabase.from("calls_view").select("*").eq("business_id", workspace.id).eq("needs_human", true)
      .order("escalated_at", { ascending: false, nullsFirst: false }).limit(200));
    return { calls, people: await loadPeople(calls.map((c) => c.customer_id)) };
  }, [workspace.id, refreshKey]);

  const calls = data?.calls ?? [];
  const open = calls.filter(isOpenEscalation);
  const rows = filter === "open" ? open : calls.filter((c) => !isOpenEscalation(c));
  const changed = () => { reload(); onChanged?.(); };

  return (
    <>
      <PageHead
        crumb="Calls and messages / Needs attention"
        title="Needs attention"
        sub={open.length ? `${plural(open.length, "caller")} waiting for a person. Your AI receptionist handed these over.` : "Nothing is waiting. Anything your AI receptionist can't handle shows up here."}
      >
        <Segment label="handoff filter" value={filter} onChange={setFilter} options={[["open", `Waiting (${open.length})`], ["done", "Handled"]]} />
      </PageHead>
      <Notice error={error} onRetry={reload} />
      {loading && !data ? <p className="ba-muted">Loading…</p> : !rows.length ? (
        <Empty title={filter === "open" ? "All clear" : "No handled handoffs yet"}>
          {filter === "open" ? "When a caller asks for a person, or your AI receptionist can't help, it appears here with the full transcript." : "Handled handoffs are kept here for your records."}
        </Empty>
      ) : (
        <div className="ba-stack">
          {rows.map((c) => {
            const person = data.people[c.customer_id];
            return (
              <section key={c.id} className="ba-panel ba-attn">
                <div className="ba-attn-head">
                  <div className="ba-person">
                    <div className="ba-avatar sm">{initials(personName(person) ?? c.from_number ?? "?")}</div>
                    <div>
                      <NameButton person={person} fallback={c.from_number ? formatPhone(c.from_number) : "Unknown caller"} onOpenPerson={onOpenPerson} />
                      <small>{person ? formatPhone(c.from_number) : ""} {c.escalated_at ? `, handed over ${timeAgo(c.escalated_at)}` : ""}</small>
                    </div>
                  </div>
                  {(person?.phone || c.from_number) && <a className="ba-btn primary sm" href={`tel:${person?.phone ?? c.from_number}`}><Icon name="call" size="sm" />Call now</a>}
                </div>
                <div className="ba-panel-body"><CallCard call={c} tz={tz} role={workspace.role} defaultOpen onChanged={changed} onNotice={onNotice} /></div>
              </section>
            );
          })}
        </div>
      )}
    </>
  );
}

/* ---------------------------------------------------------------- */
/* Check-ins                                                         */
/* ---------------------------------------------------------------- */

export function WalkInModal({ workspace, staff, hospitality, onClose, onSaved }) {
  const term = makeTerm(workspace);
  const [form, setForm] = useState({ name: "", phone: "", partySize: "", staffId: "", note: "" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (key) => (e) => setForm({ ...form, [key]: e.target.value });
  // The customer found or created on an earlier try: if the check-in itself failed, "Check in" again reuses
  // them instead of creating a second customer.
  const made = useRef(null);

  async function save(event) {
    event.preventDefault();
    setBusy(true);
    setError("");
    try {
      let customerId = null;
      const name = form.name.trim();
      const phone = form.phone.trim();
      const key = `${name}|${phone}`;
      if (made.current?.key === key) customerId = made.current.id;
      else if (phone) {
        // with a phone number, the duplicate check finds a returning customer instead of creating a new one
        const [first, ...rest] = (name || "Walk in").split(/\s+/);
        const added = await supabase.rpc("zella_staff_add_customer", {
          p_business_id: workspace.id, p_first_name: first, p_last_name: rest.join(" ") || null,
          p_phone: phone, p_email: null, p_notes: null,
        });
        if (added.error) throw added.error;
        customerId = ["exists", "created"].includes(added.data?.result) ? added.data.customer_id ?? null : null;
      } else if (name) {
        // a name alone can't be matched safely, so a new customer is recorded
        const [first, ...rest] = name.split(/\s+/);
        const inserted = await supabase.from("customers").insert({
          business_id: workspace.id, first_name: first || null, last_name: rest.join(" ") || null,
          source: "walk_in", status: "active",
        }).select("id").single();
        if (inserted.error) throw inserted.error;
        customerId = inserted.data.id;
      }
      if (customerId) made.current = { key, id: customerId };
      const now = new Date();
      const inserted = await supabase.from("appointments").insert({
        business_id: workspace.id, customer_id: customerId, title: "Walk in", status: "confirmed",
        start_time: now.toISOString(), end_time: new Date(now.getTime() + 30 * 60000).toISOString(),
        timezone: workspace.timezone, description: form.note.trim() || null,
        checked_in_at: now.toISOString(),
        ...(form.staffId ? { staff_id: form.staffId } : {}),
        ...(form.partySize ? { party_size: Number(form.partySize) } : {}),
      });
      if (inserted.error) throw inserted.error;
      onSaved(`${name || "Walk in"} checked in.`);
    } catch (err) {
      setError(friendly(err));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Modal title="Add walk in" description="For someone who arrives without a booking. They go straight to Waiting." onClose={onClose} busy={busy}>
      <form className="ba-form-grid ba-modal-body" onSubmit={save}>
        {error && <div className="ba-banner error full">{error}</div>}
        <Field label="Name"><input value={form.name} onChange={set("name")} autoFocus /></Field>
        <Field label="Phone"><input value={form.phone} onChange={set("phone")} inputMode="tel" /></Field>
        {hospitality && <Field label="Party size"><input type="number" min="1" value={form.partySize} onChange={set("partySize")} /></Field>}
        {staff.length > 0 && (
          <Field label={`For (${term("staff").toLowerCase()})`}>
            <select value={form.staffId} onChange={set("staffId")}><option value="">Anyone</option>{staff.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}</select>
          </Field>
        )}
        <Field label="Note" full><input value={form.note} onChange={set("note")} placeholder="Optional" /></Field>
        <div className="full ba-form-actions">
          <button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="submit" className="ba-btn primary" disabled={busy}>{busy ? "Saving…" : "Check in"}</button>
        </div>
      </form>
    </Modal>
  );
}

/* ---------------------------------------------------------------- */
/* Unified inbox                                                     */
/* ---------------------------------------------------------------- */

/* ---------------------------------------------------------------- */
/* Lead sources                                                      */
/* ---------------------------------------------------------------- */

const RANGES = [["7", "7 days"], ["30", "30 days"], ["90", "90 days"]];

export function LeadSourcesPage({ workspace, refreshKey }) {
  const tz = workspace.timezone;
  const term = makeTerm(workspace);
  const [range, setRange] = useState("30");
  const { data, error, loading, reload } = useLoad(async () => {
    const since = dayRange(tz, -(Number(range) - 1)).start.toISOString();
    const people = orThrow(await supabase.from("customers").select("id, source, created_at, last_contacted_at").eq("business_id", workspace.id).gte("created_at", since).limit(5000));
    const ids = people.map((p) => p.id);
    let booked = new Set();
    if (ids.length) {
      const appts = orThrow(await supabase.from("appointments").select("customer_id").eq("business_id", workspace.id).neq("status", "cancelled").gte("created_at", since).limit(10000));
      booked = new Set(appts.map((a) => a.customer_id).filter(Boolean));
    }
    return { people, booked };
  }, [workspace.id, range, refreshKey]);

  const rows = useMemo(() => {
    const map = {};
    for (const p of data?.people ?? []) {
      const key = p.source || "other";
      map[key] ??= { source: key, leads: 0, contacted: 0, booked: 0 };
      map[key].leads += 1;
      if (p.last_contacted_at) map[key].contacted += 1;
      if (data.booked.has(p.id)) map[key].booked += 1;
    }
    return Object.values(map).sort((a, b) => b.leads - a.leads);
  }, [data]);
  const total = rows.reduce((s, r) => s + r.leads, 0);
  const pct = (n, d) => (d ? `${Math.round((n / d) * 100)}%` : "None");

  return (
    <>
      <PageHead crumb="Business growth / Lead sources" title="Lead sources" sub={`Where new ${term("customers").toLowerCase()} come from, and how many became bookings.`}>
        <Segment label="Date range" value={range} onChange={setRange} options={RANGES} />
      </PageHead>
      <Notice error={error} onRetry={reload} />
      <section className="ba-panel">
        {loading && !data ? <div className="ba-panel-body"><p className="ba-muted">Loading…</p></div> : !rows.length ? (
          <div className="ba-panel-body"><Empty title="No new leads in this period">Leads from calls, your website and the team are counted here.</Empty></div>
        ) : (
          <div className="ba-table-wrap" tabIndex={0}>
            <table className="ba-table static">
              <thead><tr><th>Source</th><th>New leads</th><th>Share</th><th>Contacted</th><th>Booked</th><th>Booked rate</th></tr></thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={r.source}>
                    <td><strong>{SOURCE_LABELS[r.source] ?? sourceLabel(r.source)}</strong></td>
                    <td>{r.leads}</td>
                    <td><div className="ba-meter" aria-hidden="true"><span style={{ width: pct(r.leads, total) }} /></div><small>{pct(r.leads, total)}</small></td>
                    <td>{r.contacted} <small>({pct(r.contacted, r.leads)})</small></td>
                    <td>{r.booked}</td>
                    <td>{pct(r.booked, r.leads)}</td>
                  </tr>
                ))}
              </tbody>
              <tfoot><tr><td>Total</td><td>{total}</td><td /><td>{rows.reduce((s, r) => s + r.contacted, 0)}</td><td>{rows.reduce((s, r) => s + r.booked, 0)}</td><td>{pct(rows.reduce((s, r) => s + r.booked, 0), total)}</td></tr></tfoot>
            </table>
          </div>
        )}
      </section>
    </>
  );
}

/* ---------------------------------------------------------------- */
/* Reports                                                           */
/* ---------------------------------------------------------------- */

// "Nov 3" in the business's own time zone, for the chart's date marks
const shortDay = (value, timeZone) => new Date(value).toLocaleDateString("en-US", { timeZone, month: "short", day: "numeric" });

function Stat({ label, value, note }) {
  return (
    <div className="ba-kpi">
      <div className="ba-kpi-top"><span>{label}</span></div>
      <div className="ba-kpi-value">{value}</div>
      {note && <div className="ba-kpi-note">{note}</div>}
    </div>
  );
}

export function ReportsPage({ workspace, refreshKey }) {
  const tz = workspace.timezone;
  const term = makeTerm(workspace);
  const [range, setRange] = useState("30");
  const { data, error, loading, reload } = useLoad(async () => {
    const days = Number(range);
    const since = dayRange(tz, -(days - 1)).start;
    const sinceIso = since.toISOString();
    const [calls, appts, people] = await Promise.all([
      supabase.from("calls_view").select("*").eq("business_id", workspace.id).gte("created_at", sinceIso).limit(5000),
      supabase.from("appointments").select("*").eq("business_id", workspace.id).gte("start_time", sinceIso).lt("start_time", new Date().toISOString()).limit(5000),
      supabase.from("customers").select("id, created_at").eq("business_id", workspace.id).gte("created_at", sinceIso).limit(5000),
    ]);
    return { calls: orThrow(calls), appts: orThrow(appts), people: orThrow(people), since, days };
  }, [workspace.id, range, refreshKey]);

  const review = useLoad(async () => {
    const { data: d, error: e } = await supabase.rpc("zella_performance_review", { p_business_id: workspace.id, p_days: Number(range) });
    if (e) throw e;
    return d;
  }, [workspace.id, range, refreshKey]);

  const r = useMemo(() => {
    if (!data) return null;
    const answered = data.calls.filter((c) => isAnswered(c));
    const ai = data.calls.filter((c) => c.ai_handled);
    const missed = data.calls.filter((c) => c.status === "missed");
    const timed = answered.filter((c) => c.duration_seconds);
    const handoffs = data.calls.filter((c) => c.needs_human);
    const finished = data.appts.filter((a) => ["completed", "no_show"].includes(a.status));
    const noShows = data.appts.filter((a) => a.status === "no_show");
    const counted = data.appts.filter((a) => a.status !== "cancelled");
    // Calls per day for the chart.
    const buckets = Array.from({ length: Math.min(data.days, 30) }, (_, i) => dayRange(tz, -(Math.min(data.days, 30) - 1 - i)));
    const perDay = buckets.map((b) => ({ day: b.start, n: data.calls.filter((c) => new Date(c.created_at) >= b.start && new Date(c.created_at) < b.end).length }));
    return {
      calls: data.calls.length, answered: answered.length, ai: ai.length, missed: missed.length,
      followed: missed.filter((c) => c.metadata?.followed_up_at).length,
      avg: timed.length ? Math.round(timed.reduce((s, c) => s + c.duration_seconds, 0) / timed.length) : null,
      handoffs: handoffs.length, handoffsOpen: handoffs.filter(isOpenEscalation).length,
      booked: counted.length, completed: data.appts.filter((a) => a.status === "completed").length,
      noShows: noShows.length, noShowRate: finished.length ? Math.round((noShows.length / finished.length) * 100) : null,
      checkedIn: counted.filter((a) => a.checked_in_at).length, leads: data.people.length, perDay,
    };
  }, [data, tz]);

  // The chart's last bar is today only until the business's midnight. Then the figures reload; until they have, the
  // bar is named by its own date, never "Today". Each midnight's timer arms the next one itself, so a reload that
  // fails never stops later midnights from refreshing; it is cleared when the business or the page changes.
  // The review covers a rolling window too, so it reloads with the figures.
  const lastDay = r?.perDay.at(-1)?.day;
  const reloadReview = review.reload;
  // Whether the review's last finished read failed. A retry after a failure keeps the failure note (an older answer
  // could be the all clear); only a refresh that starts from a good answer keeps that answer on screen, dimmed.
  const [reviewFailed, setReviewFailed] = useState(false);
  const reviewSettledFailed = review.loading ? reviewFailed : Boolean(review.error);
  if (reviewSettledFailed !== reviewFailed) setReviewFailed(reviewSettledFailed);
  const showReviewFailure = Boolean(review.error) || (review.loading && reviewFailed);
  const [dayKey, setDayKey] = useState(0);   // tells the panels below to rerun their rolling windows
  useEffect(() => {
    let timer;
    const arm = () => { timer = setTimeout(() => { reload(); reloadReview(); setDayKey((k) => k + 1); arm(); }, msUntilNextDay(tz)); };
    arm();
    return () => clearTimeout(timer);
  }, [tz, reload, reloadReview]);
  const lastIsToday = Boolean(lastDay) && lastDay.getTime() === dayRange(tz, 0).start.getTime();
  const lastName = lastIsToday ? "Today" : shortDay(lastDay, tz);

  const pct = (n, d) => (d ? `${Math.round((n / d) * 100)}%` : "None");
  const peak = Math.max(1, ...(r?.perDay ?? []).map((d) => d.n));
  return (
    <>
      <PageHead crumb="Business growth / Reports and analytics" title="Reports and analytics" sub={`How ${workspace.name} is doing. Every figure comes from your own records.`}>
        <Segment label="Date range" value={range} onChange={setRange} options={RANGES} />
      </PageHead>
      <Notice error={error} onRetry={reload} />
      {loading && !r ? <p className="ba-muted">Loading…</p> : r && (
        <>
          {/* a review that couldn't be read (first time or a refresh) never shows the all clear or an old list, also
              while it is tried again; a refresh from a good answer keeps that answer, dimmed */}
          {showReviewFailure ? (
            <section className="ba-panel ba-gap" role="status">
              <div className="ba-panel-head">
                <div className="ba-panel-title"><div><h2>Zella Voice's review</h2><p>Couldn't load the review. The figures below are still your own records.</p></div></div>
                <button type="button" className="ba-btn sm" disabled={review.loading} onClick={reloadReview}>{review.loading ? "Trying again…" : "Try again"}</button>
              </div>
            </section>
          ) : review.data && (
            <section className={`ba-panel ba-gap rp-review ${review.loading ? "is-refreshing" : ""}`} aria-busy={review.loading}>
              <div className="ba-panel-head"><div className="ba-panel-title"><div><h2>Zella Voice's review</h2><p>{review.data.issues?.length ? "Things worth a look" : "Nothing needs attention"}</p></div></div></div>
              {review.data.issues?.length > 0 && <ul className="ba-checklist">{review.data.issues.map((t) => <li key={t}>{t}</li>)}</ul>}
            </section>
          )}
          <h2 className="ba-h2">Calls</h2>
          <div className="ba-kpis rp-kpis">
            <Stat label="Total calls" value={r.calls} note={`${r.answered} answered`} />
            <Stat label="Handled by AI receptionist" value={pct(r.ai, r.calls)} note={`${r.ai} calls`} />
            <Stat label="Missed" value={r.missed} note={r.missed ? `${r.followed} followed up` : "None missed"} />
            <Stat label="Average call" value={r.avg ? clock(r.avg) : r.calls ? "Not available" : "No calls yet"} />
            <Stat label="Handed to a person" value={r.handoffs} note={r.handoffsOpen ? `${r.handoffsOpen} still waiting` : "None waiting"} />
          </div>
          <section className="ba-panel ba-gap">
            <div className="ba-panel-head"><div className="ba-panel-title"><div><h2>Calls per day</h2><p>Last {Math.min(Number(range), 30)} days</p></div></div></div>
            <div className="ba-bars" role="img" aria-label={`Calls per day, ${formatDay(r.perDay[0]?.day, tz)} to ${lastIsToday ? "today" : formatDay(lastDay, tz)}. ${lastIsToday ? "Today" : formatDay(lastDay, tz)}: ${r.perDay.at(-1)?.n ?? 0}`}>
              {r.perDay.map((d, i) => (
                <span key={d.day.toISOString()} className={i === r.perDay.length - 1 ? "on" : ""} title={`${formatDay(d.day, tz)}: ${d.n}`}><i style={{ height: `${Math.max(3, (d.n / peak) * 100)}%` }} /></span>
              ))}
            </div>
            {/* date marks under the first, middle and last bar */}
            <div className="ba-bars-axis" aria-hidden="true">
              {r.perDay.map((d, i) => {
                const mark = i === 0 || i === r.perDay.length - 1 || i === Math.floor((r.perDay.length - 1) / 2);
                return <span key={d.day.toISOString()}>{mark ? (i === r.perDay.length - 1 ? lastName : shortDay(d.day, tz)) : ""}</span>;
              })}
            </div>
          </section>
          <h2 className="ba-h2">{term("appointments")} and people</h2>
          <div className="ba-kpis rp-kpis">
            <Stat label={`${term("appointments")} so far`} value={r.booked} note={`${r.completed} completed`} />
            <Stat label="No show rate" value={r.noShowRate == null ? "Not available" : `${r.noShowRate}%`} note={plural(r.noShows, "no show")} />
            <Stat label="Checked in" value={pct(r.checkedIn, r.booked)} note={plural(r.checkedIn, "arrival")} />
            <Stat label={`New ${term("customers").toLowerCase()}`} value={r.leads} />
          </div>
        </>
      )}
      <MoreReports workspace={workspace} days={Number(range)} refreshKey={refreshKey} dayKey={dayKey} />
    </>
  );
}

/* ---------------------------------------------------------------- */
/* Integrations                                                      */
/* ---------------------------------------------------------------- */

const CATALOG = [
  { match: ["telnyx"], icon: "call", name: "Phone line", text: "Your business number, new or forwarded to Zella Voice." },
  { match: ["vapi"], icon: "record_voice_over", name: "Voice assistant", text: "The AI receptionist that answers your calls." },
  { match: ["google_calendar", "gcal", "google"], not: ["ads", "lead", "profile", "mail"], icon: "calendar_month", name: "Google Calendar", text: "Keeps bookings and your calendar in sync." },
  { match: ["outlook_calendar", "microsoft_calendar", "outlook", "microsoft"], not: ["mail"], icon: "event", name: "Outlook / Microsoft Calendar", text: "Keeps bookings and your calendar in sync." },
  { match: ["gmail", "google_mail"], icon: "mail", name: "Gmail", text: "Sends and reads email from your own address." },
  { match: ["outlook_mail", "microsoft_mail"], icon: "mail", name: "Outlook email", text: "Sends and reads email from your own address." },
  { match: ["whatsapp"], icon: "chat", name: "WhatsApp", text: "Chat with customers on WhatsApp from the inbox." },
  { match: ["google_ads", "google_leads", "google_profile"], icon: "ads_click", name: "Google leads", text: "Brings in leads from Google Ads and your Business Profile." },
  { match: ["meta", "facebook", "instagram"], icon: "campaign", name: "Facebook and Instagram", text: "Brings in leads from your ads and messages." },
  { match: ["website", "form", "web"], icon: "language", name: "Website forms", text: "Sends website inquiries straight into your leads." },
];

const STATUS_TEXT = { active: "Connected", inactive: "Turned off", error: "Needs attention", disconnected: "Removed" };
const STATUS_TONE = { active: "success", inactive: "", error: "warning", disconnected: "" };

// A card whose status couldn't be read: said in words, with Try again. Until it is read nothing is claimed about the
// service and no action is offered (CodeAnt on #976).
function StatusFailed({ what, onRetry }) {
  return <p className="ba-error" role="alert">We couldn't check {what} just now. <button type="button" className="ba-link" onClick={onRetry}>Try again</button></p>;
}
const UNKNOWN = (state) => (state.error && !state.loading ? "Couldn't check" : "…");

function IntegrationCard({ item, row, canManage, loading, failed, onNotice, onChanged, workspace }) {
  const [confirming, setConfirming] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const core = item.match.some((m) => ["telnyx", "vapi"].includes(m));

  async function act(action) {
    setBusy(true);
    setError("");
    const { error: failure } = await supabase.rpc("zella_set_integration", { p_business_id: workspace.id, p_integration_id: row.id, p_action: action });
    setBusy(false);
    if (failure) return setError(/NEEDS_RECONNECT/.test(failure.message) ? "This was removed, so it needs the Zella Voice team to connect it again." : explain(failure));
    setConfirming(false);
    onNotice?.(action === "remove" ? `${item.name} was removed.` : `${item.name} is ${action === "on" ? "on" : "off"}.`);
    onChanged();
  }

  return (
    <section className="ba-panel ba-integration ba-integration-controls">
      <div className="ba-integration-row">
        <span className="ba-thread-icon"><Icon name={item.icon} size="sm" /></span>
        <div><strong>{item.name}</strong><small>{item.text}</small></div>
        <Pill tone={row && !failed ? STATUS_TONE[row.status] : ""} dot={!failed && row?.status === "active"}>
          {loading ? "…" : failed ? "Couldn't check" : row ? STATUS_TEXT[row.status] ?? humanize(row.status) : "Not connected"}
        </Pill>
      </div>
      {row?.account_email && <small className="ba-integration-account">{row.account_email}</small>}
      {canManage && row && !failed && (
        <div className="ba-integration-actions">
          {row.status === "disconnected" ? (
            <small>Removed. Ask the Zella Voice team to connect it again.</small>
          ) : confirming ? (
            <div className="ba-confirm" role="alertdialog" aria-label={`Remove ${item.name}`}>
              <p>
                Remove {item.name}? Its saved sign in details are deleted.
                {core && " Your AI receptionist can't take calls without it."} The Zella Voice team has to connect it again.
              </p>
              <div className="ba-auto-actions">
                <button type="button" className="ba-btn" disabled={busy} onClick={() => setConfirming(false)}>Keep it</button>
                <button type="button" className="ba-btn danger" disabled={busy} onClick={() => act("remove")}>{busy ? "Removing…" : "Yes, remove"}</button>
              </div>
            </div>
          ) : (
            <>
              {row.status === "inactive"
                ? <button type="button" className="ba-btn" disabled={busy} onClick={() => act("on")}>Turn on</button>
                : <button type="button" className="ba-btn" disabled={busy} onClick={() => act("off")}>Turn off</button>}
              <button type="button" className="ba-btn danger-text" disabled={busy} onClick={() => setConfirming(true)}>Remove</button>
            </>
          )}
        </div>
      )}
      {error && <p className="ba-error" role="alert">{error}</p>}
    </section>
  );
}

// Google Ads lead forms (sql/zella_google_leads.sql): owners and admins create the key Google sends with each lead.
// It is shown once; Zella Voice keeps only a hash. Managers see whether leads are arriving.
// Shopify store for order status (e-commerce): owners and admins paste the store address and a read-only custom app
// token; the store-connect function checks it with Shopify before it is stored (server-only). The token is never shown.
const STORE_ERRORS = { bad_shop_domain: "Enter the store's address ending in .myshopify.com.", bad_token: "That doesn't look like an Admin API access token.",
  token_refused: "Shopify didn't accept that token. Copy it again from the custom app.", store_not_found: "No store answers at that address.",
  missing_scopes: "The custom app needs read access to orders and customers (read_orders, read_customers).", not_allowed: "Only owners and admins can connect the store.",
  store_unreachable: "Shopify couldn't be reached. Try again in a minute.",
  rate_limited: "Too many attempts. Wait a minute and try again.",
  not_configured: "Store connections aren't switched on for Zella Voice yet. Contact Zella Voice support." };
function StoreCard({ workspace, onNotice }) {
  const canManage = ["owner", "admin"].includes(workspace.role);
  const [version, setVersion] = useState(0);
  const [shop, setShop] = useState("");
  const [token, setToken] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const state = useLoad(async () => {
    const caps = await supabase.rpc("zella_capabilities", { p_business_id: workspace.id });
    if (caps.error) throw caps.error;
    const orders = caps.data?.orders;
    if (!orders || orders.state === "unsupported") return { hidden: true };
    const row = await supabase.from("integrations").select("id, provider, status, external_account_id, last_error, last_checked_at").eq("business_id", workspace.id).eq("integration_type", "store").neq("status", "disconnected").maybeSingle();
    if (row.error) throw row.error;
    return { store: row.data ?? null };
  }, [workspace.id, version]);
  if (state.data?.hidden || (!state.data && !state.error)) return null;
  const known = Boolean(state.data) && !state.loading && !state.error;
  const st = known ? state.data.store : null;
  async function connect(e) {
    e.preventDefault(); setBusy(true); setProblem("");
    const { data, error } = await supabase.functions.invoke("store-connect", { body: { action: "connect", business_id: workspace.id, shop_domain: shop, access_token: token } });
    setBusy(false);
    if (error || !data?.ok) {
      let answer = data; try { answer = (await error?.context?.json?.()) ?? data; } catch { /* not JSON */ }
      return setProblem(STORE_ERRORS[answer?.error] ?? "The store couldn't be connected. Try again.");
    }
    setToken(""); setShop(""); setVersion((v) => v + 1);
    onNotice(`Store connected: ${data.shop_name ?? data.shop}.${data.more_access_than_needed?.length ? " The token can also change things in your store; Zella Voice only reads orders, so a read only token is safer." : ""}`);
  }
  async function disconnect() {
    if (!window.confirm("Disconnect the store? Your AI receptionist stops checking order status and takes messages instead. The access token is deleted.")) return;
    const r = await supabase.rpc("zella_store_disconnect", { p_business_id: workspace.id });
    if (r.error) return setProblem(explain(r.error));
    setVersion((v) => v + 1); onNotice("Store disconnected.");
  }
  return (
    <section className="ba-panel ba-integration ba-integration-controls">
      <div className="ba-integration-row">
        <span className="ba-thread-icon"><Icon name="storefront" size="sm" /></span>
        <div><strong>Shopify store</strong><small>Your AI receptionist tells callers their order status and tracking, only when they call from the number on the order or give its email.</small></div>
        <Pill tone={st ? (st.status === "active" ? "success" : "warning") : ""}>{!known ? UNKNOWN(state) : st ? (st.status === "active" ? "Connected" : "Needs attention") : "Not connected"}</Pill>
      </div>
      {problem && <p className="ba-error" role="alert">{problem}</p>}
      {state.error && <StatusFailed what="your store" onRetry={state.reload} />}
      {st && <small className="ba-integration-account">{st.external_account_id}{st.last_error === "store_unauthorized" ? ". Shopify stopped accepting the token: connect it again with a new one." : ""}</small>}
      {canManage && known && !st && (
        <form className="ba-inline-form" onSubmit={connect}>
          <input value={shop} onChange={(e) => setShop(e.target.value)} placeholder="your-store.myshopify.com" aria-label="Store address" required />
          <input value={token} onChange={(e) => setToken(e.target.value)} type="password" autoComplete="off" placeholder="Admin API access token" aria-label="Admin API access token" required />
          <button type="submit" className="ba-btn sm" disabled={busy}>{busy ? "Checking with Shopify…" : "Connect"}</button>
        </form>
      )}
      {canManage && known && !st && <small className="ba-muted">In Shopify: Settings, Apps and sales channels, Develop apps, create an app with read_orders and read_customers, install it, and copy its Admin API access token.</small>}
      {canManage && known && st && <button type="button" className="ba-btn ghost sm" onClick={disconnect}>Disconnect</button>}
    </section>
  );
}

function GoogleLeadsCard({ workspace, onNotice }) {
  const canManage = ["owner", "admin"].includes(workspace.role);
  const [version, setVersion] = useState(0);
  const [fresh, setFresh] = useState(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const status = useLoad(async () => {
    if (!canManage) return null;
    const r = await supabase.rpc("zella_google_lead_status", { p_business_id: workspace.id });
    if (r.error) return /could not find the function/i.test(r.error.message) ? { missing: true } : Promise.reject(r.error);
    if (typeof r.data?.has_key !== "boolean") throw new Error("no status in the answer");
    return r.data;
  }, [workspace.id, canManage, version]);
  const url = `${import.meta.env.VITE_SUPABASE_URL}/functions/v1/google-lead`;
  // a new key ends the live one, so nothing is offered until the status has been read
  const known = Boolean(status.data) && !status.loading && !status.error;
  async function create() {
    if (!known) return;
    if (status.data.has_key && !window.confirm("Make a new key? Lead forms using the old key stop sending until you paste the new one.")) return;
    // the key this card shows, named by its created_at exactly as the server wrote it: any other key there now is left alone
    // (sql/zella_google_lead_key_replace.sql). Before that file is applied there is only create, which replaces as before
    const seen = status.data.has_key ? status.data.created_at : null;
    setBusy(true); setProblem("");
    let r = seen ? await supabase.rpc("zella_google_lead_key_replace", { p_business_id: workspace.id, p_created_at: seen }) : {};
    if (!seen || r.error?.code === "PGRST202") r = await supabase.rpc("zella_google_lead_key_create", { p_business_id: workspace.id });
    setBusy(false);
    if (r.error) {
      setVersion((v) => v + 1);   // a lost answer may have made one: read again
      if (!/KEY_EXISTS|KEY_CHANGED/.test(r.error.message)) return setProblem(explain(r.error));
      setFresh(null);   // a key shown here earlier isn't the live one any more
      return setProblem("Your business got a new Google leads key after this page opened, so nothing was changed. Check who made it before you make another.");
    }
    setFresh(r.data.key); setVersion((v) => v + 1);
  }
  async function revoke() {
    if (!window.confirm("Stop accepting Google leads? Forms keep collecting them in Google Ads; Zella Voice refuses them until you make a new key.")) return;
    const r = await supabase.rpc("zella_google_lead_key_revoke", { p_business_id: workspace.id });
    if (r.error) return setProblem(explain(r.error));
    setFresh(null); setVersion((v) => v + 1); onNotice("Google leads stopped.");
  }
  const copy = (text, what) => navigator.clipboard?.writeText(text).then(() => onNotice(`${what} copied.`), () => {});
  if (!canManage || status.data?.missing) return null;
  const st = known ? status.data : {};
  const live = st.has_key && st.enabled;
  return (
    <section className="ba-panel ba-integration ba-integration-controls">
      <div className="ba-integration-row">
        <span className="ba-thread-icon"><Icon name="ads_click" size="sm" /></span>
        <div><strong>Google Ads lead forms</strong><small>New leads from your Google Ads forms arrive here, with a callback task for the team.</small></div>
        <Pill tone={live ? (st.last_lead_at || st.test_received_at ? "success" : "warning") : ""}>{!known ? UNKNOWN(status) : live ? (st.last_lead_at ? "Receiving" : st.test_received_at ? "Test received" : "Waiting for Google") : "Not set up"}</Pill>
      </div>
      {problem && <p className="ba-error" role="alert">{problem}</p>}
      {status.error && <StatusFailed what="your Google leads" onRetry={status.reload} />}
      {live && <small className="ba-integration-account">Key ending …{st.hint}. {st.leads_30d ?? 0} lead{st.leads_30d === 1 ? "" : "s"} in the last 30 days{st.last_lead_at ? `, last ${timeAgo(st.last_lead_at)}` : ""}.</small>}
      {fresh && (
        <div className="ba-keybox" role="status">
          <p><strong>Copy these into each lead form in Google Ads</strong> (Lead form, Lead delivery, Webhook integration). The key is shown only now.</p>
          <label>Webhook URL<span><code>{url}</code><button type="button" className="ba-btn sm" onClick={() => copy(url, "Webhook URL")}>Copy</button></span></label>
          <label>Key<span><code>{fresh}</code><button type="button" className="ba-btn sm" onClick={() => copy(fresh, "Key")}>Copy</button></span></label>
          <p className="ba-muted">Then press "Send test data" in Google Ads; this card shows "Test received".</p>
        </div>
      )}
      {known && (
        <div className="ba-integration-actions">
          <button type="button" className="ba-btn" disabled={busy} onClick={create}>{st.has_key ? "Make a new key" : "Set up Google leads"}</button>
          {live && <button type="button" className="ba-btn danger-text" onClick={revoke}>Stop</button>}
        </div>
      )}
    </section>
  );
}

export function IntegrationsPage({ workspace, refreshKey, onNotice }) {
  const canManage = ["owner", "admin"].includes(workspace.role);
  const { data, error, loading, reload } = useLoad(async () =>
    orThrow(await supabase.from("integrations").select("id, provider, status, account_email").eq("business_id", workspace.id)), [workspace.id, refreshKey]);
  const rowFor = (item) => (data ?? []).find((r) => {
    const p = (r.provider ?? "").toLowerCase();
    return item.match.some((m) => p.includes(m)) && !(item.not ?? []).some((n) => p.includes(n));
  });
  return (
    <>
      <PageHead crumb="Management / Integrations" title="Integrations"
        sub={canManage ? "Turn any connected service off, back on, or remove it." : "The services connected to your workspace."} />
      <Notice error={error} onRetry={reload} />
      <div className="ba-grid-2">
        <StoreCard workspace={workspace} onNotice={onNotice} />
        <GoogleLeadsCard workspace={workspace} onNotice={onNotice} />
        {CATALOG.map((item) => (
          <IntegrationCard key={item.name} item={item} row={rowFor(item)} canManage={canManage} loading={loading && !data} failed={Boolean(error)}
            onNotice={onNotice} onChanged={reload} workspace={workspace} />
        ))}
      </div>
      <p className="ba-muted ba-gap ba-integrations-note">Want one connected or connected again? Ask the Zella Voice team and it will be set up for you.</p>
    </>
  );
}
