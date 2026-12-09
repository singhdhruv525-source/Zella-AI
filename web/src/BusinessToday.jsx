import { TodayTopSlot, usePhoneUi } from "./navigation/phoneContext";
import { usePendingViews } from "./navigation/PhoneNav";
import { createPendingStore, deferChange, pendingToastText, undoAll } from "./navigation/phoneHelpers";
import { keepaliveReady, sendKeepalive } from "./navigation/keepalive";
import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from "react";
import UsageLive from "./UsageLive";
import { supabase } from "./supabase";
import { Icon, Pill, personName } from "./BusinessUI";
import { makeTerm, receptionistState } from "./businessWorkspace";
import { CountUp } from "./CrmMotion";
import { formatLongDate, formatTime, formatTimeYours, timeAgo, todayInput, zonedDateTime } from "./businessTime";
import { yourTime } from "./lib/time";
import { changed, friendly, noShowNotice, setCheckIn, callResult, isAnswered } from "./BusinessShared";
import { RescheduleModal } from "./BusinessForms";
import { CONNECT, todayConfig } from "./todayConfig";
import { humanize } from "./copy/labels";
import { capabilityOn } from "./navigation/navConfig";
import { FloorPlan } from "./FloorPlan";
import IndustryArt from "./admin/spaces/IndustryArt";
import { industryTheme } from "./industryTheme";
import { PillTabs } from "./ui/TopTabs";
import { Metric } from "./admin/adminOps";
import { PhoneHead, PhoneRow, PhoneSheet, PhoneState, PhoneStats } from "./crm/PhonePage";
import { filterTabs, weekTabs } from "./crm/phonePages";
import { formatPhone } from "./lib/format";
import { legacyTodayLayout, todayLayout } from "./crm/todayLayout";
import { countTabs, headerActions, splitSections } from "./crm/pageSystem";
import { ConfirmPopup } from "./ui/ConfirmPopup";
import { CallbacksCard, Card, Empty, JobsCard } from "./crm/TodayParts";
import { useTodayExtras } from "./crm/useTodayExtras";

// Today dashboard, built only from this business's real records, read with the member's own session so row level
// security returns this business's data only. Words follow the industry (Reservations, Patients, Technicians ...)
// and todayConfig.js decides the few industry-specific columns and cards. Where Zella Voice has no data source yet it says
// so plainly instead of showing numbers.

const SOURCE = {
  manual: ["Team", "person"], phone: ["Phone", "call"], call: ["Phone", "call"], phone_call: ["Phone", "call"], voice: ["AI receptionist", "smart_toy"], ai_call: ["AI receptionist", "smart_toy"],
  walk_in: ["Walk in", "directions_walk"], website: ["Online", "language"], website_chat: ["Online chat", "chat"],
  google: ["Google", "travel_explore"], meta: ["Meta", "thumb_up"], referral: ["Referral", "group"], other: ["Other", "more_horiz"],
};
const PRIORITY_TONE = { urgent: "danger", high: "warning", normal: "" };

const addDays = (dateStr, n) => {
  const [y, m, d] = dateStr.split("-").map(Number);
  const t = new Date(Date.UTC(y, m - 1, d + n));
  return `${t.getUTCFullYear()}-${String(t.getUTCMonth() + 1).padStart(2, "0")}-${String(t.getUTCDate()).padStart(2, "0")}`;
};
const dayBounds = (dateStr, tz) => ({ start: zonedDateTime(dateStr, "00:00", tz), end: zonedDateTime(addDays(dateStr, 1), "00:00", tz) });
const minutes = (a) => (a.end_time ? Math.round((new Date(a.end_time) - new Date(a.start_time)) / 60000) : null);

// Where a booking is in its day. Final states first.
function stage(a, now) {
  if (a.status === "cancelled") return "cancelled";
  if (a.status === "no_show") return "no_show";
  if (a.status === "completed") return "completed";
  if (a.checked_in_at || a.arrived_at || a.in_service_at) return "arrived";
  return new Date(a.start_time).getTime() < now ? "late" : "upcoming";
}

// Change against the same day last week. upIsGood decides the colour; the words always say which way it went.
function trend(cur, prev, upIsGood = true) {
  if (cur === null || prev === null || prev === undefined) return null;
  if (prev === 0 && cur === 0) return { text: "Same as last week", tone: "" };
  if (prev === 0) return { text: "New vs last week", tone: upIsGood ? "up" : "down", arrow: "arrow_upward" };
  const pct = Math.round(((cur - prev) / prev) * 100);
  if (pct === 0) return { text: "Same as last week", tone: "" };
  const up = pct > 0;
  return { text: `${up ? "Up" : "Down"} ${Math.abs(pct)}% vs last week`, label: `${up ? "Up" : "Down"} ${Math.abs(pct)}% vs last week`, tone: up === upIsGood ? "up" : "down", arrow: up ? "arrow_upward" : "arrow_downward" };
}

// onOpen: the card is a button that opens the page behind the figure (Missed calls opens Calls on Missed)
function Kpi({ icon, label, value, change, loading, unavailable, note, tone, onOpen }) {
  const Box = onOpen ? "button" : "div";
  return (
    <Box {...(onOpen ? { type: "button", onClick: onOpen, className: "ba-kpi td-kpi td-kpi-link", "aria-label": `${label}: ${value}. Open` } : { className: "ba-kpi td-kpi" })}>
      <span className="td-kpi-icon"><Icon name={icon} /></span>
      <div className="td-kpi-body">
        <span className="td-kpi-label">{label}</span>
        <div className="td-kpi-row">
          <span className="ba-kpi-value">{loading ? "…" : unavailable ? "Not available" : <CountUp value={value} />}</span>
          {change && (
            <span className={`td-trend ${change.tone}`} aria-label={change.label ?? change.text}>
              {change.arrow && <Icon name={change.arrow} size="sm" />}{change.text}
            </span>
          )}
          {!change && note && !loading && !unavailable && <span className={`td-trend${tone === "warning" ? " crm-note-warn" : ""}`}>{note}</span>}
        </div>
      </div>
    </Box>
  );
}

// Spam: suspected spam incidents for the selected day, how many still need a look, and the same day last week.
// Real counts from zella_spam_overview (owners, admins and managers only); the whole card opens Spam protection.
const SPAM_ROLES = ["owner", "admin", "manager"];
function SpamKpi({ workspace, day, tz, refresh, onOpen, phone = false }) {
  const [state, setState] = useState({ loading: true });
  const allowed = SPAM_ROLES.includes(workspace.role);
  useEffect(() => {
    if (!allowed) return undefined;
    let live = true;
    const cur = dayBounds(day, tz);
    const prev = dayBounds(addDays(day, -7), tz);
    const ask = (b) => supabase.rpc("zella_spam_overview", { p_business_id: workspace.id, p_from: b.start.toISOString(), p_to: b.end.toISOString() });
    Promise.all([ask(cur), ask(prev)]).then(([a, b]) => {
      if (!live) return;
      if (a.error) {
        const missing = a.error.code === "PGRST202" || /could not find the function/i.test(a.error.message ?? "");
        setState({ loading: false, missing, failed: !missing });
      } else {
        setState({ loading: false, data: a.data, prev: b.error ? null : b.data });
      }
    });
    return () => { live = false; };
  }, [allowed, workspace.id, day, tz, refresh]);
  if (!allowed) return null;
  const d = state.data;
  const change = d && state.prev && trend(d.total, state.prev.total, false);
  // On a phone: the admin's stat card (a missing figure is "Not available" in the note size; to review is a warning dot)
  if (phone) {
    return (
      <Metric label="Spam" onClick={onOpen}
        value={state.loading ? "…" : d ? new Intl.NumberFormat("en-US").format(d.total) : "Not available"}
        note={state.loading ? "" : d ? (d.unreviewed > 0 ? `${d.unreviewed} to review` : change?.text ?? "") : state.missing ? "Not set up yet" : "Didn't load"}
        tone={d?.unreviewed > 0 ? "warning" : undefined} />
    );
  }
  return (
    <button type="button" className="ba-kpi td-kpi td-kpi-link td-kpi-spam" onClick={onOpen}
      aria-label={d ? `Spam: ${d.total} suspected, ${d.unreviewed} to review. Open Spam protection` : "Open Spam protection"}>
      <span className="td-kpi-icon"><Icon name="gpp_maybe" /></span>
      <div className="td-kpi-body">
        <span className="td-kpi-label">Spam</span>
        <div className="td-kpi-row">
          <span className="ba-kpi-value">{state.loading ? "…" : d ? <CountUp value={d.total} /> : "Not available"}</span>
          {d && d.unreviewed > 0 && <span className="td-spam-new">{d.unreviewed} to review</span>}
          {d && !d.unreviewed && change && (
            <span className={`td-trend ${change.tone}`} aria-label={change.label ?? change.text}>
              {change.arrow && <Icon name={change.arrow} size="sm" />}{change.text}
            </span>
          )}
          {!state.loading && !d && <span className="td-trend">{state.missing ? "Not set up yet" : "Didn't load"}</span>}
        </div>
      </div>
    </button>
  );
}

// Table layout (restaurants with "Tables and seating" on): the live seating board, drawn as the floor plan.
// Its own load, so the rest of Today never waits for it; the same data as the Tables page (zella_table_board).
function TableLayoutCard({ workspace, tz, refresh, onGo }) {
  const [state, setState] = useState({ data: null, error: "" });
  const [section, setSection] = useState(null);
  useEffect(() => {
    let live = true;
    supabase.rpc("zella_table_board", { p_business_id: workspace.id }).then(({ data, error }) => {
      if (live) setState({ data: error ? null : data, error: error ? friendly(error) : "" });
    });
    return () => { live = false; };
  }, [workspace.id, refresh]);
  const tables = state.data?.tables ?? [];
  const secs = [...new Set(tables.map((t) => t.section))];
  const show = secs.includes(section) ? section : secs[0];
  return (
    <Card className="td-layout" title="Table layout" action={<button type="button" className="ba-btn sm" onClick={() => onGo("tables")}>View full layout</button>}
      tabs={secs.length > 1 ? (
        <div className="td-tabs" role="tablist" aria-label="Sections">
          {secs.map((x) => <button key={x} type="button" role="tab" aria-selected={show === x} className={show === x ? "active" : ""} onClick={() => setSection(x)}>{x}</button>)}
        </div>
      ) : null}>
      {state.error ? <Empty title="Couldn't load the tables">{state.error}</Empty>
        : !state.data ? <Empty title="Loading…" />
        : !tables.length ? <Empty title="No tables yet">Add them in Settings → Tables and seating.</Empty>
        : <FloorPlan compact tables={tables.filter((t) => t.section === show)} onSelect={() => onGo("tables")} label={`${show} floor plan`} tz={tz} formatTime={formatTime} />}
    </Card>
  );
}

// Calls over the 7 days ending on the chosen day: one bar per day, the chosen day highlighted, from the call records.
// (a calendar date's weekday doesn't depend on the time zone, so it is read at noon UTC)
const weekday = (date) => new Intl.DateTimeFormat("en-US", { weekday: "short", timeZone: "UTC" }).format(new Date(`${date}T12:00:00Z`));
function WeekChart({ week, loading, selected, onOpen }) {
  const total = (week ?? []).reduce((n, d) => n + d.total, 0);
  const max = Math.max(1, ...(week ?? []).map((d) => d.total));
  return (
    <Card title="Calls this week" action={<button type="button" className="ba-btn sm" onClick={onOpen}>View calls</button>}>
      {week && total > 0 ? (
        <>
          <ul className="td-week" aria-label="Calls per day for the last 7 days">
            {week.map((d) => (
              <li key={d.date} className={d.date === selected ? "on" : ""}>
                <span className="td-week-n">{d.total}</span>
                <span className="td-week-bar" style={{ "--h": `${Math.round((d.total / max) * 100)}%` }}
                  role="img" aria-label={`${weekday(d.date)}: ${d.total} calls, ${d.ai} answered by your AI receptionist, ${d.missed} missed`}
                  title={`${d.total} calls, ${d.ai} by your AI receptionist, ${d.missed} missed`} />
                <span className="td-week-day">{weekday(d.date)}</span>
              </li>
            ))}
          </ul>
          <p className="td-week-sum">{total} {total === 1 ? "call" : "calls"}, {week.reduce((n, d) => n + d.ai, 0)} answered by your AI receptionist, {week.reduce((n, d) => n + d.missed, 0)} missed</p>
        </>
      ) : (
        <Empty title={loading ? "Loading…" : "No calls in the last 7 days"}>{!loading && "Each day's calls appear here as a bar."}</Empty>
      )}
    </Card>
  );
}

// Open work across this business's own record types: open, overdue and due today, each opening its list.
function WorkCard({ work, operations, loading, wide, onGo }) {
  const rows = work ?? [];
  return (
    <Card title="Open work" className={wide ? "td-span2" : ""}>
      {rows.length ? (
        <ul className="td-list">
          {rows.map((w) => (
            <li key={w.key}>
              <span className="ba-kpi-icon"><Icon name={w.icon || "folder"} size="sm" /></span>
              <div>
                <button type="button" className="ba-namebtn" onClick={() => onGo(`rec:${w.key}`)}>{w.plural}</button>
                <small>{w.open} open{w.due_today ? `, ${w.due_today} due today` : ""}{w.unassigned ? `, ${w.unassigned} unassigned` : ""}</small>
              </div>
              {w.overdue > 0 && <Pill tone="danger">{w.overdue} overdue</Pill>}
            </li>
          ))}
        </ul>
      ) : (
        <Empty title={loading ? "Loading…" : work === null ? "Open work isn't available yet" : operations.some((t) => t.enabled) ? "Nothing open" : "No records set up yet"}>
          {!loading && work !== null && !operations.some((t) => t.enabled) && "Your record types appear here once your industry setup is done."}
        </Empty>
      )}
    </Card>
  );
}

// Bookings that don't say yet which pet, vehicle, property ... they are for (zella_appointments_needing_record).
// Suggestions are confirmed here; with several on file the booking is opened to choose.
function NeedsRecordCard({ workspace, tz, canEdit, onGo, onNotice }) {
  const [version, setVersion] = useState(0);
  const [rows, setRows] = useState(null);
  useEffect(() => {
    let live = true;
    supabase.rpc("zella_appointments_needing_record", { p_business_id: workspace.id, p_days: 14 }).then(({ data, error }) => { if (live) setRows(error ? null : data ?? []); });
    return () => { live = false; };
  }, [workspace.id, version]);
  if (!rows?.length) return null;
  async function confirm(id) {
    const { error } = await supabase.rpc("zella_confirm_appointment_record", { p_appointment_id: id });
    onNotice(error ? "Couldn't confirm. Open the booking to choose." : "Confirmed.");
    setVersion((v) => v + 1);
  }
  const kind = rows[0]?.choices?.[0]?.type?.toLowerCase() ?? "record";
  return (
    <Card title={`Which ${kind}?`} action={<button type="button" className="ba-btn sm" onClick={() => onGo("calendar")}>Calendar</button>}>
      <ul className="td-list">
        {rows.slice(0, 6).map((r) => (
          <li key={r.appointment_id}>
            <div><strong>{r.title}</strong><small>{formatLongDate(r.start_time, tz)}, {formatTimeYours(r.start_time, tz)}
              {r.suggested ? `, ${r.suggested.title}?` : `, ${r.choices.length} on file`}</small></div>
            {canEdit && r.suggested && <button type="button" className="ba-btn sm" onClick={() => confirm(r.appointment_id)}>Confirm</button>}
          </li>
        ))}
      </ul>
    </Card>
  );
}

// refresh: changes when the workspace asks for fresh data (Refresh, pull to refresh); Today reads again without being
// remounted, so its chosen day and filter stay. onTaskDone: after a task is completed here (the bell and "Needs you
// now" read again).
export default function BusinessToday({ workspace, industry, operations = [], capabilities, canEdit = true, onAddLead, onBook, onGo, onNotice, onOpenPerson, refresh = 0, onTaskDone, redesign = false, onNewCallback, canGo }) {
  // What this business does (zella_capabilities). A shop or a firm without bookings gets no booking cards or buttons.
  const scheduling = capabilityOn(capabilities, "scheduling");
  const checkinsOn = scheduling && capabilityOn(capabilities, "checkins");
  const tablesOn = scheduling && capabilityOn(capabilities, "tables");
  const [tableNames, setTableNames] = useState(null);   // null until loaded; "failed" if the lookup failed
  const [tableRound, setTableRound] = useState(0);      // bumped by the page Refresh and Try again to read table names again
  useEffect(() => {
    if (!tablesOn) return undefined;
    let live = true;
    supabase.from("restaurant_tables").select("id, name").eq("business_id", workspace.id).then(({ data, error }) => {
      if (live) setTableNames(error ? "failed" : Object.fromEntries((data ?? []).map((t) => [t.id, t.name])));
    });
    return () => { live = false; };
  }, [tablesOn, workspace.id, refresh, tableRound]);   // any refresh also reloads the table names (a table added since Today opened)
  const tz = workspace.timezone;
  const term = makeTerm(workspace);
  const cfg = todayConfig(industry);
  const agent = receptionistState(workspace);

  const today = todayInput(tz);
  const [day, setDay] = useState(today);
  // What this Today leads with, for this industry, its capabilities and this person (crm/todayLayout.js). The live
  // menu keeps today's order until the owner merges the redesign; the preview's new menu shows the redesign.
  const layout = redesign
    ? todayLayout({ industry, capabilities, role: workspace.role, term, isToday: day === today })
    : legacyTodayLayout({ capabilities, tablesOn, term, isToday: day === today, role: workspace.role, industry });
  const shows = (key) => layout.stats.some((x) => x.key === key) || layout.sections.some((x) => x.key === key);
  const extras = useTodayExtras({ workspace, day, refresh, needs: { board: layout.list === "jobs", callbacks: shows("callbacks"), waitlist: shows("waitlist") } });
  const [tab, setTab] = useState("all");
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [actionError, setActionError] = useState("");
  const [working, setWorking] = useState(null);
  const [moving, setMoving] = useState(null);
  const [sheet, setSheet] = useState(null);
  const [askNoShow, setAskNoShow] = useState(null);   // the redesign confirms a no show first (ConfirmPopup)
  const [showAll, setShowAll] = useState(false);       // the folded cards, shown with Show all cards   // the booking whose actions are open in the phone sheet
  const opsKeys = useMemo(() => operations.filter((t) => t.enabled && capabilityOn(capabilities, t.capability)).slice(0, 2).map((t) => t.key), [operations, capabilities]);

  // On a phone a task ticked here goes through the app's quick change store, like Tasks: hidden at once, Undo for 5
  // seconds, sent after (navigation/PhoneNav.jsx usePendingStore). A desktop completes it at once, as before.
  const ui = usePhoneUi();
  const [ownStore] = useState(createPendingStore);
  const store = ui.pending ?? ownStore;
  // A newer load (another day, a refresh) wins: an older one that finishes later must not overwrite it.
  const loadSeq = useRef(0);
  const load = useCallback(async () => {
    const request = ++loadSeq.current;
    const settledBefore = store.settledSnapshot();   // acknowledged once this read's data is on screen
    setLoading(true);
    setError("");
    const id = workspace.id;
    const cur = dayBounds(day, tz);
    const prev = dayBounds(addDays(day, -7), tz);
    const next7 = { start: cur.end, end: dayBounds(addDays(day, 8), tz).start };
    const since90 = new Date(Date.now() - 90 * 864e5).toISOString();
    const iso = (d) => d.toISOString();
    try {
      const results = await Promise.all([
        supabase.from("appointments").select("*").eq("business_id", id).gte("start_time", iso(cur.start)).lt("start_time", iso(cur.end)).order("start_time"),
        supabase.from("appointments").select("id, party_size, status").eq("business_id", id).neq("status", "cancelled").gte("start_time", iso(prev.start)).lt("start_time", iso(prev.end)).limit(2000),
        supabase.from("customers").select("id, first_name, last_name, company_name, phone, email, source, notes, last_contacted_at, created_at").eq("business_id", id)
          .gte("created_at", iso(cur.start)).lt("created_at", iso(cur.end)).order("created_at", { ascending: false }).limit(500),
        supabase.from("customers").select("id", { count: "exact", head: true }).eq("business_id", id).gte("created_at", iso(prev.start)).lt("created_at", iso(prev.end)),
        supabase.from("calls_view").select("id, status, ai_handled, metadata").eq("business_id", id).gte("created_at", iso(cur.start)).lt("created_at", iso(cur.end)).limit(2000),
        supabase.from("calls_view").select("id, status, ai_handled").eq("business_id", id).gte("created_at", iso(prev.start)).lt("created_at", iso(prev.end)).limit(2000),
        // Receptionist activity: the latest calls and AI-handled conversations, whatever the date.
        supabase.from("calls_view").select("id, status, direction, ai_handled, needs_human, from_number, customer_id, created_at, summary, outcome, metadata").eq("business_id", id)
          .order("created_at", { ascending: false }).limit(8),
        supabase.from("conversations").select("id, subject, channel, status, last_message_at, customer_id, ai_handled").eq("business_id", id)
          .order("last_message_at", { ascending: false, nullsFirst: false }).limit(8),
        supabase.from("crm_tasks").select("id, title, body, priority, due_at, customer_id").eq("business_id", id).eq("status", "open")
          .order("due_at", { ascending: true, nullsFirst: false }).limit(6),
        supabase.from("appointments").select("customer_id, status").eq("business_id", id).eq("status", "completed").gte("start_time", since90).not("customer_id", "is", null).limit(3000),
        supabase.from("appointments").select("id, title, start_time, customer_id, status, party_size").eq("business_id", id).neq("status", "cancelled")
          .gte("start_time", iso(next7.start)).lt("start_time", iso(next7.end)).order("start_time").limit(6),
        opsKeys.length
          ? supabase.from("crm_records").select("id, type_key, title, status, due_at, customer_id, updated_at").eq("business_id", id).in("type_key", opsKeys)
            .is("closed_at", null).is("archived_at", null).order("due_at", { ascending: true, nullsFirst: false }).limit(12)
          : Promise.resolve({ data: [] }),
        cfg.staffColumn ? supabase.from("staff_members").select("id, name").eq("business_id", id) : Promise.resolve({ data: [] }),
        // the week chart: every call in the 7 days ending on the chosen day
        supabase.from("calls_view").select("created_at, status, ai_handled").eq("business_id", id)
          .gte("created_at", iso(dayBounds(addDays(day, -6), tz).start)).lt("created_at", iso(cur.end)).limit(5000),
      ]);
      const failed = results.find((r) => r.error);
      if (failed) throw failed.error;
      const [appts, prevAppts, leads, , calls, prevCalls, recentCalls, convos, tasks, visits, upcoming, records, staff, weekCalls] = results.map((r) => r.data ?? []);
      const prevLeadCount = results[3].count ?? 0;
      // Open work per enabled record type (zella_today_operations). Before that update is applied: none.
      const ops = await supabase.rpc("zella_today_operations", { p_business_id: id });
      const work = ops.error ? null : ops.data ?? [];

      const visitCount = {};
      for (const v of visits) visitCount[v.customer_id] = (visitCount[v.customer_id] ?? 0) + 1;
      const top = Object.entries(visitCount).sort((a, b) => b[1] - a[1]).slice(0, 5);

      const ids = [...new Set([...appts, ...recentCalls, ...convos, ...tasks, ...upcoming, ...records].map((r) => r.customer_id).concat(top.map(([cid]) => cid)).filter(Boolean))];
      // what each booking is for (pet, vehicle, property ...), where linked
      const forIds = [...new Set(appts.map((a) => a.record_id).filter(Boolean))];
      const forRes = forIds.length ? await supabase.from("crm_records").select("id, title").in("id", forIds) : { data: [] };
      const forTitle = Object.fromEntries((forRes.data ?? []).map((r) => [r.id, r.title]));
      let people = {};
      if (ids.length) {
        const { data: rows, error: e } = await supabase.from("customers").select("id, first_name, last_name, company_name, phone, source").in("id", ids);
        if (e) throw e;
        people = Object.fromEntries((rows ?? []).map((p) => [p.id, p]));
      }
      const withPerson = (r) => ({ ...r, customer: people[r.customer_id] });
      const missedOpen = (rows) => rows.filter((c) => c.status === "missed" && !c.metadata?.followed_up_at).length;

      if (request !== loadSeq.current) return;
      store.clearSettledSnapshot(settledBefore, "today");
      setData({
        appts: appts.map((a) => ({ ...withPerson(a), forTitle: forTitle[a.record_id] })),
        prev: {
          bookings: prevAppts.length, guests: prevAppts.reduce((n, a) => n + (a.party_size ?? 0), 0), leads: prevLeadCount,
          aiCalls: prevCalls.filter((c) => c.ai_handled).length, missed: prevCalls.filter((c) => c.status === "missed").length,
        },
        leads,
        aiCalls: calls.filter((c) => c.ai_handled).length,
        missed: calls.filter((c) => c.status === "missed").length,
        missedOpen: missedOpen(calls),
        activity: [
          ...recentCalls.map((c) => ({ kind: "call", at: c.created_at, ...withPerson(c) })),
          ...convos.filter((c) => c.ai_handled).map((c) => ({ kind: "message", at: c.last_message_at, ...withPerson(c) })),
        ].filter((x) => x.at).sort((a, b) => new Date(b.at) - new Date(a.at)).slice(0, 6),
        tasks: tasks.map(withPerson),
        top: top.map(([cid, n]) => ({ customer: people[cid], id: cid, visits: n })).filter((t) => t.customer),
        upcoming: upcoming.map(withPerson),
        records: records.map(withPerson),
        work,
        staff: Object.fromEntries(staff.map((s) => [s.id, s.name])),
        week: Array.from({ length: 7 }, (_, n) => {
          const date = addDays(day, n - 6);
          const rows = weekCalls.filter((c) => todayInput(tz, new Date(c.created_at)) === date);
          return { date, total: rows.length, ai: rows.filter((c) => c.ai_handled).length, missed: rows.filter((c) => c.status === "missed").length };
        }),
      });
    } catch (err) {
      if (request === loadSeq.current) setError(friendly(err));
    } finally {
      if (request === loadSeq.current) setLoading(false);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [workspace.id, day, tz, opsKeys, cfg.staffColumn, refresh]);

  useEffect(() => { load(); }, [load]);
  // the page Refresh and Try again read the table names again too, not only the bookings
  const reloadAll = useCallback(() => { setTableRound((n) => n + 1); load(); }, [load]);

  async function act(key, run, message) {
    setWorking(key);
    setActionError("");
    const { error: e } = await run();
    setWorking(null);
    if (e) { setActionError(friendly(e)); return false; }
    if (message) onNotice(message);
    load();
    return true;
  }
  async function markNoShow(a) {
    setWorking(`appt-${a.id}`);
    const { error: e } = await changed(supabase.from("appointments").update({ status: "no_show", updated_at: new Date().toISOString() }).eq("id", a.id));
    if (e) { setWorking(null); setActionError(friendly(e)); return; }
    const message = await noShowNotice(a.id, personName(a.customer) ?? a.title, tz);
    setWorking(null);
    onNotice(message);
    load();
  }
  const setStatus = (a, status, done) => act(`appt-${a.id}`, () => changed(supabase.from("appointments").update({ status, updated_at: new Date().toISOString() }).eq("id", a.id)), done);
  const checkIn = (a) => act(`appt-${a.id}`, () => setCheckIn(a.id, !a.checked_in_at), a.checked_in_at ? "Undone." : `${personName(a.customer) ?? a.title}: ${cfg.arrived.toLowerCase()}.`);
  const views = usePendingViews(store, () => { load(); }, "today");
  const completeTask = (t) => {
    if (!(ui.phone && ui.pending)) {
      return act(`task-${t.id}`, () => supabase.rpc("zella_complete_task", { p_task_id: t.id }), "Task done.").then((ok) => { if (ok) onTaskDone?.(); });
    }
    if (store.has(t.id)) return undefined;
    const change = deferChange({
      commit: async () => {
        const { error: failure } = await supabase.rpc("zella_complete_task", { p_task_id: t.id });
        if (failure) throw failure;
        store.succeed(t.id);
        onTaskDone?.();
      },
      revert: () => store.rollback(t.id),
      beacon: () => sendKeepalive("rpc", "zella_complete_task", { p_task_id: t.id }),
      beaconReady: keepaliveReady,
      onError: (err) => ui.toast(`Couldn't mark it done, so it's back on the list. ${friendly(err)}`),
    });
    store.add(t.id, change, { hidden: true });
    ui.toast(pendingToastText("Task marked done", store.waiting()), { undo: () => undoAll(store.changes()) });
    return undefined;
  };
  const todayTasks = (data?.tasks ?? []).filter((t) => !views.get(t.id)?.hidden);
  const person = (id, label) => (id && onOpenPerson ? <button type="button" className="ba-namebtn" onClick={() => onOpenPerson(id)}>{label}</button> : <span>{label}</span>);

  const now = Date.now();
  const appts = (data?.appts ?? []).map((a) => ({ ...a, stage: stage(a, now) }));
  const active = appts.filter((a) => !["cancelled", "no_show"].includes(a.stage));
  const guests = active.reduce((n, a) => n + (a.party_size ?? 0), 0);
  const showGuests = cfg.guests;
  const showStaff = cfg.staffColumn && appts.some((a) => a.staff_id);
  const TABS = [["all", "All", appts.length], ["upcoming", "Upcoming", appts.filter((a) => ["upcoming", "late"].includes(a.stage)).length],
    ["arrived", cfg.arrived, appts.filter((a) => a.stage === "arrived").length], ["completed", "Completed", appts.filter((a) => a.stage === "completed").length],
    ["cancelled", "Canceled", appts.filter((a) => ["cancelled", "no_show"].includes(a.stage)).length]]
    .filter(([key]) => key !== "arrived" || layout.arrivedTab);
  const rows = appts.filter((a) => tab === "all" || (tab === "upcoming" ? ["upcoming", "late"].includes(a.stage) : tab === "cancelled" ? ["cancelled", "no_show"].includes(a.stage) : a.stage === tab));
  const STAGE = { upcoming: ["Upcoming", "info"], late: ["Running late", "danger"], arrived: [cfg.arrived, "success"], completed: ["Completed", ""], cancelled: ["Canceled", ""], no_show: ["No show", "danger"] };
  const isToday = day === today;
  const dayLabel = isToday ? "today" : formatLongDate(dayBounds(day, tz).start, tz);
  const p = data?.prev;
  const bookingWord = term("appointments");
  const oneBooking = term("appointment");
  // Industry theme (owner, 9 Dec 2026): the header carries the industry's tint and picture (industryTheme.js)
  const theme = industryTheme(workspace);
  const opsTypes = operations.filter((t) => opsKeys.includes(t.key));

  const loadingFirst = loading && !data;
  const missingAll = !data && !loading;
  const stat = (key, label, value, change, extra = {}) => ({ key, label, value, note: change?.text ?? "", loading: loadingFirst, missing: missingAll, ...extra });
  // Today's figures as the admin's stat cards on a phone (the same figures and order as the cards on a desktop)
  const statItems = [
    stat("bookings", `${bookingWord} ${isToday ? "today" : ""}`.trim(), active.length, p && trend(active.length, p.bookings), { hidden: !scheduling }),
    stat("work", "Open work", (data?.work ?? []).reduce((n, w) => n + w.open, 0), null, { hidden: scheduling }),
    stat("guests", `Total ${term("customers").toLowerCase()}`, guests, p && trend(guests, p.guests), { hidden: !(scheduling && showGuests) }),
    stat("leads", "New leads", data?.leads.length ?? 0, p && trend(data.leads.length, p.leads)),
    stat("ai", "AI answered calls", data?.aiCalls ?? 0, p && trend(data.aiCalls, p.aiCalls)),
    stat("missed", "Missed calls", data?.missed ?? 0, p && trend(data.missed, p.missed, false),
      data?.missedOpen ? { note: `${data.missedOpen} waiting for a call back`, tone: "warning" } : {}),
  ];
  // The redesign's figures (layout.stats), each from the read that backs it; a read that failed is "Not available".
  const ex = extras;
  const jobs = ex.board.data?.jobs ?? [];
  const arrivedCount = appts.filter((a) => a.stage === "arrived" || (a.stage === "completed" && (a.checked_in_at || a.arrived_at))).length;
  const dueBacks = ex.callbacks.rows ?? [];
  const overdueBacks = dueBacks.filter((c) => c.queue === "overdue").length;
  const personBacks = dueBacks.filter((c) => c.queue === "person").length;
  const base = { loading: loadingFirst, missing: missingAll };
  const FIGURE = {
    jobs: () => ({ value: jobs.length, loading: ex.board.loading && !ex.board.data, missing: Boolean(ex.board.error) }),
    unassigned: () => { const n = jobs.filter((j) => !j.staff_id).length; return { value: n, loading: ex.board.loading && !ex.board.data, missing: Boolean(ex.board.error), tone: n ? "warning" : undefined, note: n ? "Not assigned yet" : "" }; },
    bookings: () => ({ ...base, value: active.length, change: p && trend(active.length, p.bookings) }),
    arrived: () => ({ ...base, value: arrivedCount, note: data ? `of ${active.length}` : "" }),
    guests: () => ({ ...base, value: guests, change: p && trend(guests, p.guests) }),
    waitlist: () => ({ value: ex.waitlist.count, loading: ex.waitlist.loading, missing: Boolean(ex.waitlist.error) }),
    callbacks: () => ({ value: dueBacks.length, loading: ex.callbacks.loading && !ex.callbacks.rows, missing: Boolean(ex.callbacks.error),
      tone: overdueBacks || personBacks ? "warning" : undefined,
      note: overdueBacks ? `${overdueBacks} overdue` : personBacks ? `${personBacks} need a person` : "" }),
    leads: () => ({ ...base, value: data?.leads.length ?? 0, change: p && trend(data.leads.length, p.leads) }),
    ai: () => ({ ...base, value: data?.aiCalls ?? 0, change: p && trend(data.aiCalls, p.aiCalls) }),
    // opens Calls on Missed (its own page, D-274) where this person can open Calls
    missed: () => ({ ...base, value: data?.missed ?? 0, change: p && trend(data.missed, p.missed, false), open: canGo?.("calls") ? "calls:missed" : undefined,
      ...(data?.missedOpen ? { note: `${data.missedOpen} waiting for a call back`, tone: "warning" } : {}) }),
    work: () => ({ ...base, value: (data?.work ?? []).reduce((n, w) => n + w.open, 0), missing: missingAll || (data && data.work === null) }),
  };
  const figures = layout.legacy ? [] : layout.stats.filter((x) => x.key !== "spam").map((x) => ({ ...x, ...FIGURE[x.key]() }));
  const showSpam = layout.stats.some((x) => x.key === "spam");
  // A booking's actions in the phone sheet: the same actions and conditions as the icon buttons on a desktop row
  const bookingActions = (a) => [
    canEdit && a.stage === "upcoming" && a.status === "scheduled" && { key: "confirm", label: "Confirm", icon: "check", run: () => setStatus(a, "confirmed", `${oneBooking} confirmed.`) },
    canEdit && checkinsOn && ["upcoming", "late"].includes(a.stage) && { key: "arrived", label: `Mark ${cfg.arrived.toLowerCase()}`, icon: "how_to_reg", run: () => checkIn(a) },
    canEdit && a.stage === "late" && { key: "noshow", label: "Mark no show", icon: "person_off", run: () => (layout.legacy ? markNoShow(a) : setAskNoShow(a)) },
    canEdit && a.stage === "arrived" && { key: "done", label: "Mark completed", icon: "task_alt", run: () => setStatus(a, "completed", `${oneBooking} completed.`) },
    canEdit && a.stage === "upcoming" && { key: "move", label: "Reschedule", icon: "event_repeat", run: () => setMoving(a) },
    canEdit && checkinsOn && a.stage === "arrived" && a.checked_in_at && { key: "undo", label: `Undo ${cfg.arrived.toLowerCase()}`, icon: "undo", run: () => checkIn(a) },
    a.customer?.phone && { key: "call", label: "Call", icon: "call", href: `tel:${a.customer.phone}` },
  ].filter(Boolean).map((x) => (x.run ? { ...x, run: () => { setSheet(null); x.run(); } } : x));

  const desk = !layout.legacy && !ui.phone;
  const headAction = { book: () => onBook(), walkin: () => onBook({ walkIn: true }), lead: onAddLead, callback: () => (onNewCallback ? onNewCallback() : onGo("callbacks")) };
  // Today's cards, in the order its layout gives (crm/todayLayout.js): the live menu keeps today's order.
  const renderSection = (sec) => {
    switch (sec.key) {
      case "work": return sec.wide ? (<Fragment key="work">
        {<WorkCard work={data?.work} operations={operations} loading={loading && !data} wide onGo={onGo} />}
      </Fragment>) : (<Fragment key="work">
        {scheduling && <WorkCard work={data?.work} operations={operations} loading={loading && !data} onGo={onGo} />}
      </Fragment>);
      case "list": return layout.list === "jobs" ? (
        <JobsCard key="list" section={sec} board={extras.board} tz={tz} term={term} phone={ui.phone} onGo={onGo} onOpenPerson={onOpenPerson} />
      ) : (<Fragment key="list">
        {scheduling && <Card className="td-span2" title={layout.legacy ? (isToday ? `Today's ${bookingWord.toLowerCase()}` : bookingWord) : sec.title}
          action={<button type="button" className="ba-btn sm" onClick={() => onGo("calendar")}>View calendar</button>}
          tabs={!layout.legacy ? (
            <PillTabs label={`${bookingWord} by status`} groups={[{ key: "filter", label: `${bookingWord} by status`, tabs: countTabs(TABS) }]}
              current={tab} onSelect={setTab} idPrefix="td-status" controls={() => null} className="crm-card-tabs" />
          ) : ui.phone ? (
            <PillTabs label={`${bookingWord} by status`} groups={filterTabs(`${bookingWord} by status`, TABS.map(([key, label, n]) => [key, `${label} ${n}`]))}
              current={tab} onSelect={setTab} idPrefix="td-status" controls={() => null} className="crm-card-tabs" />
          ) :
            <div className="td-tabs" role="tablist" aria-label={`${bookingWord} by status`}>
              {TABS.map(([key, label, n]) => (
                <button key={key} type="button" role="tab" aria-selected={tab === key} className={tab === key ? "active" : ""} onClick={() => setTab(key)}>
                  {label} <span>{n}</span>
                </button>
              ))}
            </div>
          }>
          {rows.length && ui.phone ? (
            <ul className="crm-list" aria-label={bookingWord}>
              {rows.map((a) => {
                const [stageLabel, tone] = STAGE[a.stage];
                const mins = minutes(a);
                const name = personName(a.customer) ?? a.title;
                const folded = [layout.staffFirst && a.staff_id ? data.staff[a.staff_id] ?? "" : "", personName(a.customer) ? a.title : "", showGuests && a.party_size ? `${a.party_size} ${term("customers").toLowerCase()}` : "", a.forTitle ? `for ${a.forTitle}` : ""].filter(Boolean).join(", ");
                return (
                  <PhoneRow key={a.id} time lead={<><b>{formatTime(a.start_time, tz)}</b>{mins ? <small>{mins} min</small> : null}</>}
                    name={name} line={folded} state={<PhoneState word={a.booking_state === "requested" ? `${stageLabel}, request` : stageLabel} tone={tone || "neutral"} />}
                    label={`${formatTime(a.start_time, tz)}, ${name}, ${stageLabel}. Open actions`} onOpen={() => setSheet(a.id)} />
                );
              })}
            </ul>
          ) : rows.length && desk ? (
            <div className="ba-table-wrap crm-table-wrap" tabIndex={0}>
              <table className="ba-table crm-table">
                <thead><tr>
                  <th className="crm-col-time">Time</th><th>{term("customer")}</th>{showGuests && <th className="num">{term("customers")}</th>}
                  {tablesOn && <th>Table</th>}{showStaff && <th>{term("staff")}</th>}<th className="crm-col-status">Status</th><th className="col-actions"><span className="ba-sr">Details</span></th>
                </tr></thead>
                <tbody>
                  {rows.map((a) => {
                    const [stageLabel, tone] = STAGE[a.stage];
                    const mins = minutes(a);
                    const name = personName(a.customer) ?? a.title;
                    const tableName = !(a.table_ids ?? []).length ? "Not set" : tableNames === null ? "…" : tableNames === "failed" ? "Not available" : a.table_ids.map((id) => tableNames[id] ?? "Not available").join(" + ");
                    // the whole row opens the drawer with every action; the name and the "…" are its keyboard ways in
                    return (
                      <tr key={a.id} className="ao-clickable" onClick={(e) => { if (!e.target.closest("button, a")) setSheet(a.id); }}>
                        <td className="crm-col-time">{formatTime(a.start_time, tz)}{mins ? <small className="owner-table-secondary">{mins} min</small> : null}</td>
                        <td><button type="button" className="td-row-open crm-row-name" onClick={() => setSheet(a.id)}>{name}</button>
                          <small className="owner-table-secondary">{[personName(a.customer) ? a.title : "", a.forTitle ? `for ${a.forTitle}` : ""].filter(Boolean).join(", ")}</small></td>
                        {showGuests && <td className="num">{a.party_size ?? <span className="op-muted">None</span>}</td>}
                        {tablesOn && <td>{tableName}</td>}
                        {showStaff && <td>{a.staff_id ? data.staff[a.staff_id] ?? "Not set" : <span className="op-muted">Not set</span>}</td>}
                        <td className="crm-col-status"><Pill tone={tone}>{stageLabel}</Pill>{a.booking_state === "requested" && <small className="owner-table-secondary">Request, not booked</small>}</td>
                        <td className="col-actions"><button type="button" className="ba-btn ghost sm crm-row-more" aria-label={`Details for ${name}`} title="Details" onClick={() => setSheet(a.id)}><Icon name="more_horiz" size="sm" /></button></td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : rows.length ? (
            <div className="ba-table-wrap" tabIndex={0}>
              <table className="ba-table static td-table">
                <thead><tr>
                  <th>Time</th><th>{term("customer")}</th>{showGuests && <th className="td-wide">{term("customers")}</th>}{tablesOn && <th className="td-wide">Table</th>}{showStaff && <th className="td-wide">{term("staff")}</th>}
                  <th className="td-wide">Status</th><th className="td-wide">Notes</th><th><span className="ba-sr">Actions</span></th>
                </tr></thead>
                <tbody>
                  {rows.map((a) => {
                    const [stageLabel, tone] = STAGE[a.stage];
                    const [src, srcIcon] = SOURCE[a.customer?.source] ?? (a.customer?.source ? [a.customer.source, "more_horiz"] : ["None", null]);
                    const busy = working === `appt-${a.id}`;
                    const mins = minutes(a);
                    const note = a.description || a.internal_notes || a.location || "";
                    const tableName = !(a.table_ids ?? []).length ? "Not set" : tableNames === null ? "…" : tableNames === "failed" ? "Not available" : a.table_ids.map((id) => tableNames[id] ?? "Not available").join(" + ");
                    const staffName = showStaff ? data.staff[a.staff_id] ?? "Not set" : "";
                    // on a phone the folded columns read under the name instead
                    const folded = [showGuests ? (a.party_size ? `${a.party_size} ${term("customers").toLowerCase()}` : `${term("customers")}: None`) : "",
                      tablesOn && (a.table_ids ?? []).length ? `Table ${tableName}` : "", showStaff && a.staff_id ? staffName : ""].filter(Boolean).join(", ");
                    return (
                      <tr key={a.id}>
                        <td className="td-time">{formatTime(a.start_time, tz)}{mins ? <small>{mins} min</small> : null}{yourTime(a.start_time, tz) ? <small>{yourTime(a.start_time, tz)}</small> : null}</td>
                        <td>{person(a.customer?.id, personName(a.customer) ?? a.title)}
                          <small className="td-sub">{srcIcon && <Icon name={srcIcon} size="sm" />} {src !== "None" ? src : ""}{src !== "None" && personName(a.customer) && a.title ? ", " : ""}{personName(a.customer) ? a.title : ""}{a.forTitle ? `, for ${a.forTitle}` : ""}</small>
                          {folded && <small className="td-sub td-folded">{folded}</small>}
                          {note && <small className="td-sub td-folded td-folded-note">{note}</small>}
                          <span className="td-folded td-folded-status"><Pill tone={tone}>{stageLabel}</Pill>
                            {a.booking_state === "requested" && <small className="td-sub">Request, not booked</small>}</span></td>
                        {showGuests && <td className="td-wide">{a.party_size ?? <span className="op-muted">None</span>}</td>}
                        {tablesOn && <td className="td-wide">{tableName}</td>}
                        {showStaff && <td className="td-wide">{staffName}</td>}
                        <td className="td-wide"><Pill tone={tone}>{stageLabel}</Pill>{a.booking_state === "requested" && <small className="td-sub">Request, not booked</small>}</td>
                        <td className="td-notes td-wide">{note}</td>
                        <td>
                          <div className="td-actions">
                            {a.customer?.phone && <a className="ba-btn ghost sm" href={`tel:${a.customer.phone}`} aria-label={`Call ${personName(a.customer) ?? ""}`} title="Call"><Icon name="call" size="sm" /></a>}
                            {/* Up to four actions, by state: upcoming = confirm, arrived, reschedule; late = arrived, no-show;
                                arrived = completed, undo. */}
                            {canEdit && a.stage === "upcoming" && a.status === "scheduled" && <button type="button" className="ba-btn ghost sm" disabled={busy} onClick={() => setStatus(a, "confirmed", `${oneBooking} confirmed.`)} title="Confirm" aria-label="Confirm"><Icon name="check" size="sm" /></button>}
                            {canEdit && checkinsOn && ["upcoming", "late"].includes(a.stage) && <button type="button" className="ba-btn ghost sm" disabled={busy} onClick={() => checkIn(a)} title={cfg.arrived} aria-label={`Mark ${cfg.arrived.toLowerCase()}`}><Icon name="how_to_reg" size="sm" /></button>}
                            {canEdit && a.stage === "upcoming" && <button type="button" className="ba-btn ghost sm" disabled={busy} onClick={() => setMoving(a)} title="Reschedule" aria-label="Reschedule"><Icon name="event_repeat" size="sm" /></button>}
                            {canEdit && a.stage === "late" && <button type="button" className="ba-btn ghost sm" disabled={busy} onClick={() => markNoShow(a)} title="Mark no show" aria-label="Mark no show"><Icon name="person_off" size="sm" /></button>}
                            {canEdit && a.stage === "arrived" && <button type="button" className="ba-btn ghost sm" disabled={busy} onClick={() => setStatus(a, "completed", `${oneBooking} completed.`)} title="Mark completed" aria-label="Mark completed"><Icon name="task_alt" size="sm" /></button>}
                            {canEdit && checkinsOn && a.stage === "arrived" && a.checked_in_at && <button type="button" className="ba-btn ghost sm" disabled={busy} onClick={() => checkIn(a)} title="Undo" aria-label={`Undo ${cfg.arrived.toLowerCase()}`}><Icon name="undo" size="sm" /></button>}
                          </div>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : (
            <Empty title={loading && !data ? "Loading…" : !layout.legacy && tab === "all" ? sec.empty.title : `No ${bookingWord.toLowerCase()} ${tab === "all" ? dayLabel : "here"}`}>
              {!loading && tab === "all" && (layout.legacy ? canEdit && `Book one with New ${oneBooking.toLowerCase()}.` : sec.empty.body)}
            </Empty>
          )}
        </Card>}
      </Fragment>);
      case "callbacks": return <CallbacksCard key="callbacks" section={sec} callbacks={extras.callbacks} phone={ui.phone} onGo={onGo} />;
      case "activity": return (<Fragment key="activity">
        <Card title="AI receptionist activity" action={<Pill tone={agent.tone} dot={agent.live} pulse={agent.live}>{agent.live ? "Live" : agent.label}</Pill>}>
          {data?.activity.length ? (
            <ul className="td-feed">
              {data.activity.map((x) => {
                const who = personName(x.customer) ?? x.from_number ?? "a caller";
                const [icon, tone, text, sub] = x.kind === "message"
                  ? ["sms", "", `Replied by ${x.channel === "email" ? "email" : "text"} to ${who}`, x.subject]
                  : x.status === "missed" ? ["phone_missed", "rose", `Missed call from ${who}`, x.metadata?.followed_up_at ? "Followed up" : "Waiting for a call back"]
                    : x.needs_human ? ["support_agent", "amber", `Handed ${who} to a person`, x.summary]
                      : !isAnswered(x.status) ? ["call", "", `Call with ${who}: ${callResult(x.status).label.toLowerCase()}`, x.summary || x.outcome] : ["call", "", `${x.ai_handled ? "Answered" : "Call with"} ${who}`, x.summary || x.outcome];
                return (
                  <li key={`${x.kind}-${x.id}`}>
                    <span className={`ba-kpi-icon ${tone}`}><Icon name={icon} size="sm" /></span>
                    <div><strong>{text}</strong>{sub && <small>{String(sub).slice(0, 90)}</small>}</div>
                    <time>{timeAgo(x.at)}</time>
                  </li>
                );
              })}
            </ul>
          ) : (
            <Empty title={loading && !data ? "Loading…" : "No activity yet"}>{!loading && (agent.live ? "Calls and messages your AI receptionist handles appear here." : "Starts once your AI receptionist is live.")}</Empty>
          )}
        </Card>
      </Fragment>);
      case "tables": return (<Fragment key="tables">
        {tablesOn && <TableLayoutCard workspace={workspace} tz={tz} refresh={data} onGo={onGo} />}
      </Fragment>);
      case "week": return (<Fragment key="week">
        <WeekChart week={data?.week} loading={loading && !data} selected={day} onOpen={() => onGo("calls")} />
      </Fragment>);
      case "needsRecord": return (<Fragment key="needsRecord">
        {scheduling && <NeedsRecordCard workspace={workspace} tz={tz} canEdit={canEdit} onGo={onGo} onNotice={onNotice} />}
      </Fragment>);
      case "records": return (<Fragment key="records">
        {opsTypes.map((t) => {
          const recs = (data?.records ?? []).filter((r) => r.type_key === t.key).slice(0, 5);
          return (
            <Card key={t.key} title={t.plural} action={<button type="button" className="ba-btn sm" onClick={() => onGo(`rec:${t.key}`)}>View all</button>}>
              {recs.length ? (
                <ul className="td-list">
                  {recs.map((r) => (
                    <li key={r.id}>
                      <div><strong>{r.title}</strong><small>{personName(r.customer) ?? (r.due_at ? `Due ${formatLongDate(r.due_at, tz)}` : `Updated ${timeAgo(r.updated_at)}`)}</small></div>
                      <Pill>{humanize(r.status)}</Pill>
                    </li>
                  ))}
                </ul>
              ) : <Empty title={loading && !data ? "Loading…" : `No open ${t.plural.toLowerCase()}`} />}
            </Card>
          );
        })}
      </Fragment>);
      case "top": return (<Fragment key="top">
        {scheduling && <Card title={layout.legacy ? `Top ${term("customers").toLowerCase()}` : sec.title} action={<button type="button" className="ba-btn sm" onClick={() => onGo("customers")}>View all</button>}>
          {data?.top.length ? (
            <ul className="td-list">
              {data.top.map((t, n) => (
                <li key={t.id}>
                  <span className="ba-avatar">{(personName(t.customer) ?? "?").split(/\s+/).map((w) => w[0]).slice(0, 2).join("").toUpperCase()}</span>
                  <div>{person(t.id, personName(t.customer) ?? "Unnamed")}<small>{t.visits} {t.visits === 1 ? "visit" : "visits"} in 90 days</small></div>
                  {n < 2 && <Icon name="workspace_premium" size="sm" className="td-star" />}
                </li>
              ))}
            </ul>
          ) : <Empty title={loading && !data ? "Loading…" : "No completed visits yet"}>{!loading && `Ranked by completed ${bookingWord.toLowerCase()} in the last 90 days.`}</Empty>}
        </Card>}
      </Fragment>);
      case "tasks": return (<Fragment key="tasks">
        <Card title={layout.legacy ? "Tasks and follow ups" : sec.title} action={<button type="button" className="ba-btn sm" onClick={() => onGo("tasks")}>View all</button>}>
          {todayTasks.length ? (
            <ul className="td-list">
              {todayTasks.map((t) => {
                const overdue = t.due_at && new Date(t.due_at).getTime() < now;
                return (
                  <li key={t.id}>
                    <input type="checkbox" disabled={!canEdit || working === `task-${t.id}`} aria-label={`Mark "${t.title}" done`} onChange={() => completeTask(t)} />
                    <div><strong>{t.title}</strong><small>{personName(t.customer) ?? t.body ?? ""}</small></div>
                    <div className="td-right">
                      {t.priority && t.priority !== "normal" && <Pill tone={PRIORITY_TONE[t.priority]}>{t.priority === "urgent" ? "Urgent" : "High"}</Pill>}
                      {t.due_at && <small className={overdue ? "td-overdue" : ""}>{overdue ? "Overdue" : `Due ${formatTime(t.due_at, tz)}`}</small>}
                    </div>
                  </li>
                );
              })}
            </ul>
          ) : <Empty title={loading && !data ? "Loading…" : "Nothing to follow up"}>{!loading && "Tasks from calls, leads and your team appear here."}</Empty>}
        </Card>
      </Fragment>);
      case "upcoming": return (<Fragment key="upcoming">
        {scheduling && <Card title={layout.legacy ? `Upcoming ${bookingWord.toLowerCase()}` : sec.title} action={<button type="button" className="ba-btn sm" onClick={() => onGo("calendar")}>View all</button>}>
          {data?.upcoming.length ? (
            <ul className="td-list">
              {data.upcoming.map((a) => (
                <li key={a.id}>
                  <span className="ba-kpi-icon"><Icon name="event" size="sm" /></span>
                  <div><strong>{personName(a.customer) ?? a.title}</strong><small>{formatLongDate(a.start_time, tz)}, {formatTimeYours(a.start_time, tz)}{a.party_size ? `, ${a.party_size} ${term("customers").toLowerCase()}` : ""}</small></div>
                </li>
              ))}
            </ul>
          ) : <Empty title={loading && !data ? "Loading…" : "Nothing in the next 7 days"} />}
        </Card>}
      </Fragment>);
      case "connect": return (<Fragment key="connect">
        {cfg.connect.filter((key) => !(key === "tables" && tablesOn)).map((key) => {   // the live layout replaces the placeholder
          const c = CONNECT[key];
          return (
            <Card key={key} title={c.title} className="td-connect">
              <div className="td-connect-body">
                <span className="ba-kpi-icon"><Icon name={c.icon} size="sm" /></span>
                <p>{c.text}</p>
                {key === "reviews" && <button type="button" className="ba-btn sm" onClick={() => onGo("settings/messages/reviews")}>Review link</button>}
                {key === "tables" && operations.some((t) => t.key === "tables" && t.enabled) && <button type="button" className="ba-btn sm" onClick={() => onGo("rec:tables")}>Open tables</button>}
                {key !== "reviews" && key !== "tables" && <button type="button" className="ba-btn sm" onClick={() => onGo("integrations")}>Integrations</button>}
              </div>
            </Card>
          );
        })}
      </Fragment>);
      default: return null;
    }
  };

  // ---------- Desktop in the CRM page system (redesign): band, one toolbar, figures, a 12 column grid ----------
  // The band holds one primary action and More; the toolbar under the tabs holds the date and Refresh (left) and the
  // view option (right). Cards: the day's list (with the table layout and "which record") in an 8 column main column,
  // the family's next three in a 4 column rail, the rest folded under Show all cards. A card with nothing in it is
  // left out (Top, Upcoming, Open work, the record lists); Callbacks due and Follow ups stay, compact, when empty.
  const emptyOnDesk = (key) => data && (
    (key === "top" && !data.top.length) || (key === "upcoming" && !data.upcoming.length)
    || (key === "work" && !(data.work ?? []).length) || (key === "records" && !(data.records ?? []).length));
  const deskSections = layout.sections.filter((x) => !emptyOnDesk(x.key))
    .map((x) => (["tables", "needsRecord"].includes(x.key) ? { ...x, keep: true } : x));
  const hasList = deskSections.some((x) => x.key === "list");
  const { main: firstCards, more: foldedCards } = splitSections(deskSections);
  // balance: the rail takes the next two cards, the third sits under the list so both columns end near each other
  const listCards = hasList ? firstCards.filter((x) => ["list", "tables", "needsRecord"].includes(x.key)) : firstCards.slice(0, 1);
  const others = firstCards.filter((x) => !listCards.includes(x));
  // (with the table layout already under the list, the third goes to the rail instead)
  const tallMain = listCards.some((x) => x.key === "tables");
  const rail = tallMain ? others : others.slice(0, 2);
  const mainColumn = tallMain ? listCards : [...listCards, ...others.slice(2)];
  const { primary: primaryAction, overflow } = headerActions(layout.actions);

  // the pop-ups: a booking's details (drawer on desktop, sheet on a phone), the no show confirm, reschedule
  const drawers = (
    <>
      {sheet && (() => {
        const a = appts.find((x) => x.id === sheet);
        if (!a) return null;
        const [stageLabel] = STAGE[a.stage];
        const mins = minutes(a);
        const name = personName(a.customer) ?? a.title;
        return (
          <PhoneSheet drawer={desk} icon="event" eyebrow={oneBooking} title={name} sub={<PhoneState word={stageLabel} tone={STAGE[a.stage][1] || "neutral"} />}
            busy={working === `appt-${a.id}`} onClose={() => setSheet(null)}
            facts={[
              { icon: "schedule", label: "Time", value: `${formatTime(a.start_time, tz)}${mins ? `, ${mins} min` : ""}` },
              personName(a.customer) && a.title && { icon: "event_note", label: term("service"), value: a.title },
              showGuests && a.party_size && { icon: "groups", label: term("customers"), value: String(a.party_size) },
              a.customer?.phone && { icon: "call", label: "Phone", value: formatPhone(a.customer.phone) },
              desk && a.staff_id && data?.staff[a.staff_id] && { icon: "badge", label: term("staff"), value: data.staff[a.staff_id] },
              desk && (a.description || a.internal_notes) && { icon: "notes", label: "Notes", value: a.description || a.internal_notes },
            ].filter(Boolean)}
            actions={bookingActions(a)}
            primary={a.customer?.id && onOpenPerson ? { label: "Open profile", icon: "person", run: () => { setSheet(null); onOpenPerson(a.customer.id); } } : null} />
        );
      })()}
      {askNoShow && (
        <ConfirmPopup title={`Mark ${personName(askNoShow.customer) ?? askNoShow.title} as a no show?`} icon="person_off" tint="biz"
          confirmLabel="Mark no show" busyLabel="Saving" onClose={() => setAskNoShow(null)}
          onConfirm={async () => { await markNoShow(askNoShow); }}>
          <p className="zp-p">The {oneBooking.toLowerCase()} at {formatTime(askNoShow.start_time, tz)} is marked as a no show. You can book them again from their profile.</p>
        </ConfirmPopup>
      )}
      {moving && (
        <RescheduleModal workspace={workspace} term={term} appt={moving} person={moving.customer}
          onClose={() => setMoving(null)} onSaved={(message) => { setMoving(null); onNotice(message); load(); }} />
      )}
    </>
  );

  if (desk) {
    return (
      <div className="crm-page">
        <PhoneHead workspace={workspace} className="crm-band" title={isToday ? "Today" : dayLabel} label="Today"
          line={formatLongDate(dayBounds(day, tz).start, tz)}
          chips={[<PhoneState key="agent" word={agent.live ? "AI receptionist live" : `AI receptionist: ${agent.label.toLowerCase()}`} tone={agent.live ? "success" : "neutral"} />]}
          actions={primaryAction ? [{ key: primaryAction.key, node: (
            <button type="button" className="owner-primary-button" onClick={headAction[primaryAction.key]}><Icon name={primaryAction.icon} size="sm" />{primaryAction.label}</button>
          ) }] : []}
          menu={overflow.length ? { items: overflow.map((x) => ({ key: x.key, label: x.label, run: headAction[x.key] })), id: "td-more", label: "More actions", text: "More" } : undefined}
          tabs={{ label: "Days of the week", groups: weekTabs(day, today), current: day, onSelect: setDay, idPrefix: "td-day", controls: () => null }} />
        <div className="crm-toolbar" role="toolbar" aria-label="Today's tools">
          <div className="crm-tools">
            <label className="crm-tool crm-tool-date">
              <Icon name="calendar_month" size="sm" />
              <input type="date" value={day} onChange={(e) => e.target.value && setDay(e.target.value)} aria-label="Day to show" />
            </label>
            {!isToday && <button type="button" className="ba-btn sm crm-tool" onClick={() => setDay(today)}>Back to today</button>}
            <button type="button" className="ba-btn sm crm-tool" onClick={reloadAll} disabled={loading}><Icon name="refresh" size="sm" />Refresh</button>
          </div>
          {foldedCards.length > 0 && (
            <div className="crm-tools crm-tools-end">
              <button type="button" className="ba-btn sm crm-tool" aria-pressed={showAll} onClick={() => setShowAll((v) => !v)}>
                <Icon name={showAll ? "unfold_less" : "unfold_more"} size="sm" />{showAll ? "Show fewer cards" : `Show all cards (${foldedCards.length} more)`}
              </button>
            </div>
          )}
        </div>
        {error && <div className="ba-banner error">Couldn't load everything: {error} <button type="button" className="ba-link" onClick={reloadAll}>Try again</button></div>}
        {actionError && <div className="ba-banner error" role="alert">{actionError}</div>}
        {isToday && <UsageLive key={refresh} workspace={workspace} onGo={onGo} />}
        <div className="td-kpis crm-figures" data-count={figures.length + (showSpam ? 1 : 0)}>
          {figures.map((f) => <Kpi key={f.key} icon={f.icon} label={f.label} value={f.value} loading={f.loading} unavailable={!f.loading && f.missing} change={f.change} note={f.note} tone={f.tone}
            onOpen={f.open ? () => onGo(f.open) : undefined} />)}
          {showSpam && <SpamKpi workspace={workspace} day={day} tz={tz} refresh={refresh} onOpen={() => onGo("spam")} />}
        </div>
        <div className={`crm-grid${rail.length ? "" : " no-rail"}`}>
          <div className="crm-main">{mainColumn.map(renderSection)}</div>
          {rail.length > 0 && <div className="crm-rail">{rail.map(renderSection)}</div>}
          {showAll && foldedCards.length > 0 && <div className="crm-more">{foldedCards.map(renderSection)}</div>}
        </div>
        {drawers}
      </div>
    );
  }

  return (
    <>
      {ui.phone && (
        <PhoneHead workspace={workspace} title={isToday ? "Today" : dayLabel} label="Today"
          line={formatLongDate(dayBounds(day, tz).start, tz)}
          chips={[<PhoneState key="agent" word={agent.live ? "AI receptionist live" : `AI receptionist: ${agent.label.toLowerCase()}`} tone={agent.live ? "success" : "neutral"} />]}
          actions={[
            { key: "date", node: (
              <label className="owner-secondary-button crm-date">
                <Icon name="calendar_month" size="sm" /><span>Pick a date</span>
                <input type="date" value={day} onChange={(e) => e.target.value && setDay(e.target.value)} aria-label="Pick another date"
                  onClick={(e) => { try { e.currentTarget.showPicker?.(); } catch { /* the browser opens its own picker */ } }} />
              </label>
            ) },
            !isToday && { key: "today", node: <button type="button" className="owner-secondary-button" onClick={() => setDay(today)}>Today</button> },
          ].filter(Boolean)}
          tabs={{ label: "Days of the week", groups: weekTabs(day, today), current: day, onSelect: setDay, idPrefix: "td-day", controls: () => null }} />
      )}
      {!ui.phone && <div className={`ba-page-head td-head${theme.themed ? " td-head--industry" : ""}`}>
        <div className="td-head-title">
          {theme.themed && <IndustryArt identity={theme.identity} className="td-head-art" />}
          {/* The page or the day as the title, then the date, then the business on a quieter line
              (approved 25 Nov 2026, changes 1 and 2; no "A, B" meta line, owner 25 Nov 2026) */}
          <h1>{isToday ? "Today" : dayLabel}</h1>
          {isToday && <p>{formatLongDate(dayBounds(day, tz).start, tz)}</p>}
          <p className="td-head-biz">{workspace.name}</p>
        </div>
        <div className="ba-page-actions">
          <label className="td-date">
            <Icon name="calendar_month" size="sm" />
            <input type="date" value={day} onChange={(e) => e.target.value && setDay(e.target.value)} aria-label="Day to show" />
          </label>
          {!isToday && <button type="button" className="ba-btn" onClick={() => setDay(today)}>Today</button>}
          {!layout.legacy && layout.actions.map((a) => (
            <button key={a.key} type="button" className={`ba-btn${a.primary ? " primary" : ""}`} onClick={headAction[a.key]}><Icon name={a.icon} size="sm" />{a.label}</button>
          ))}
          {layout.legacy && canEdit && scheduling && <button type="button" className="ba-btn primary" onClick={() => onBook()}><Icon name="add" size="sm" />New {oneBooking.toLowerCase()}</button>}
          {layout.legacy && canEdit && (scheduling && cfg.walkIn
            ? <button type="button" className="ba-btn" onClick={() => onBook({ walkIn: true })}><Icon name="directions_walk" size="sm" />Walk in</button>
            : <button type="button" className={`ba-btn ${scheduling ? "" : "primary"}`} onClick={onAddLead}><Icon name="person_add" size="sm" />Add lead</button>)}
          <button type="button" className="ba-btn ghost" onClick={reloadAll} disabled={loading} aria-label="Refresh"><Icon name="refresh" size="sm" /></button>
        </div>
      </div>}

      {error && <div className="ba-banner error">Couldn't load everything: {error} <button type="button" className="ba-link" onClick={reloadAll}>Try again</button></div>}
      {actionError && <div className="ba-banner error" role="alert">{actionError}</div>}
      {/* On a phone: "Needs you now" (approved 25 Nov 2026, P14). Nothing on a tablet or desktop. */}
      <TodayTopSlot />
      {isToday && <UsageLive key={refresh} workspace={workspace} onGo={onGo} />}

      {!layout.legacy && (ui.phone ? (
        <PhoneStats label="Today's figures" items={figures.map((f) => ({ key: f.key, label: f.label, value: f.value, loading: f.loading, missing: f.missing,
          note: f.note || f.change?.text || "", tone: f.tone, onClick: f.open ? () => onGo(f.open) : f.key === "callbacks" ? () => onGo("callbacks") : f.key === "unassigned" || f.key === "jobs" ? () => onGo("dispatch") : f.key === "waitlist" ? () => onGo("waitlist") : undefined }))}>
          {showSpam && <SpamKpi phone workspace={workspace} day={day} tz={tz} refresh={refresh} onOpen={() => onGo("spam")} />}
        </PhoneStats>
      ) : (
        <div className="td-kpis" data-count={figures.length + (showSpam ? 1 : 0)}>
          {figures.map((f) => <Kpi key={f.key} icon={f.icon} label={f.label} value={f.value} loading={f.loading} unavailable={!f.loading && f.missing} change={f.change} />)}
          {showSpam && <SpamKpi workspace={workspace} day={day} tz={tz} refresh={refresh} onOpen={() => onGo("spam")} />}
        </div>
      ))}
      {layout.legacy && (ui.phone ? (
        <PhoneStats label="Today's figures" items={statItems}>
          <SpamKpi phone workspace={workspace} day={day} tz={tz} refresh={refresh} onOpen={() => onGo("spam")} />
        </PhoneStats>
      ) : <div className="td-kpis">
        {scheduling && <Kpi icon="event" label={`${bookingWord} ${isToday ? "today" : ""}`.trim()} value={active.length} loading={loading && !data} unavailable={!data && !loading} change={p && trend(active.length, p.bookings)} />}
        {!scheduling && <Kpi icon="pending_actions" label="Open work" value={(data?.work ?? []).reduce((n, w) => n + w.open, 0)} loading={loading && !data} unavailable={!data && !loading} />}
        {scheduling && showGuests && <Kpi icon="groups" label={`Total ${term("customers").toLowerCase()}`} value={guests} loading={loading && !data} unavailable={!data && !loading} change={p && trend(guests, p.guests)} />}
        <Kpi icon="person_add" label="New leads" value={data?.leads.length ?? 0} loading={loading && !data} unavailable={!data && !loading} change={p && trend(data.leads.length, p.leads)} />
        <Kpi icon="smart_toy" label="AI answered calls" value={data?.aiCalls ?? 0} loading={loading && !data} unavailable={!data && !loading} change={p && trend(data.aiCalls, p.aiCalls)} />
        <Kpi icon="phone_missed" label="Missed calls" value={data?.missed ?? 0} loading={loading && !data} unavailable={!data && !loading} change={p && trend(data.missed, p.missed, false)} />
        <SpamKpi workspace={workspace} day={day} tz={tz} refresh={refresh} onOpen={() => onGo("spam")} />
      </div>)}

      <div className="td-grid">
        {layout.sections.map(renderSection)}
      </div>

      {drawers}
    </>
  );
}
