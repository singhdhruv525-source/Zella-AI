import { TodayTopSlot, usePhoneUi } from "./navigation/phoneContext";
import { usePendingViews } from "./navigation/PhoneNav";
import { createPendingStore, deferChange, pendingToastText, undoAll } from "./navigation/phoneHelpers";
import { keepaliveReady, sendKeepalive } from "./navigation/keepalive";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from "react";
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
import { mayWorkOn } from "./crm/assignee";
import { capabilityOn } from "./navigation/navConfig";
import { FloorPlan } from "./FloorPlan";
import { EmptyState } from "./ui/EmptyState";
import { ZellaLoader } from "./ui/ZellaLoader";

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
  if (prev === 0 && cur === 0) return null;   // nothing either week: a "same as last week" under a 0 says nothing
  if (prev === 0) return { text: "New vs last week", tone: upIsGood ? "up" : "down", arrow: "arrow_upward" };
  const pct = Math.round(((cur - prev) / prev) * 100);
  if (pct === 0) return { text: "Same as last week", tone: "" };
  const up = pct > 0;
  return { text: `${up ? "Up" : "Down"} ${Math.abs(pct)}% vs last week`, label: `${up ? "Up" : "Down"} ${Math.abs(pct)}% vs last week`, tone: up === upIsGood ? "up" : "down", arrow: up ? "arrow_upward" : "arrow_downward" };
}

function Kpi({ icon, label, value, change, loading, unavailable, unavailableText = "Couldn't load" }) {
  return (
    <div className="ba-kpi td-kpi">
      <span className="td-kpi-icon"><Icon name={icon} /></span>
      <div className="td-kpi-body">
        <span className="td-kpi-label">{label}</span>
        <div className="td-kpi-row">
          <span className="ba-kpi-value">{loading ? "…" : unavailable ? <span className="td-kpi-failed">{unavailableText}</span> : <CountUp value={value} />}</span>
          {change && (
            <span className={`td-trend ${change.tone}`} aria-label={change.label ?? change.text}>
              {change.arrow && <Icon name={change.arrow} size="sm" />}{change.text}
            </span>
          )}
        </div>
      </div>
    </div>
  );
}

// Spam: suspected spam incidents for the selected day, how many still need a look, and the same day last week.
// Real counts from zella_spam_overview (owners, admins and managers only); the whole card opens Spam protection.
const SPAM_ROLES = ["owner", "admin", "manager"];
function SpamKpi({ workspace, day, tz, refresh, onOpen }) {
  const [state, setState] = useState({ loading: true });
  const allowed = SPAM_ROLES.includes(workspace.role);
  // the answer names the query it belongs to, so a new day, business or refresh shows the loader from its first draw
  const queryKey = `${workspace.id}|${day}|${tz}|${refresh}`;
  useEffect(() => {
    if (!allowed) return undefined;
    let live = true;
    setState({ key: queryKey, loading: true });   // a new day, refresh or business: never the last query's count shown as current
    const cur = dayBounds(day, tz);
    const prev = dayBounds(addDays(day, -7), tz);
    const ask = (b) => supabase.rpc("zella_spam_overview", { p_business_id: workspace.id, p_from: b.start.toISOString(), p_to: b.end.toISOString() });
    Promise.all([ask(cur), ask(prev)]).then(([a, b]) => {
      if (!live) return;
      if (a.error) {
        // not deployed yet: the function (PGRST202) or the table behind it (42P01) is missing
        const missing = a.error.code === "PGRST202" || a.error.code === "42P01" || /could not find the function/i.test(a.error.message ?? "");
        setState({ key: queryKey, loading: false, missing, failed: !missing });
      } else {
        setState({ key: queryKey, loading: false, data: a.data, prev: b.error ? null : b.data });
      }
    });
    return () => { live = false; };
    // queryKey is made of these same inputs
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [allowed, workspace.id, day, tz, refresh]);
  if (!allowed) return null;
  const current = state.key === queryKey ? state : { loading: true };
  const d = current.data;
  const change = d && current.prev && trend(d.total, current.prev.total, false);
  return (
    <button type="button" className="ba-kpi td-kpi td-kpi-link td-kpi-spam" onClick={onOpen}
      aria-label={d ? `Spam: ${d.total} suspected, ${d.unreviewed} to review. Open Spam protection`
        : current.loading ? "Spam: loading. Open Spam protection"
        : current.missing ? "Spam: not set up yet. Open Spam protection" : "Spam: couldn't load. Open Spam protection"}>
      <span className="td-kpi-icon"><Icon name="gpp_maybe" /></span>
      <div className="td-kpi-body">
        <span className="td-kpi-label">Spam</span>
        <div className="td-kpi-row">
          {(current.loading || d) && <span className="ba-kpi-value">{current.loading ? "…" : <CountUp value={d.total} />}</span>}
          {d && d.unreviewed > 0 && <span className="td-spam-new">{d.unreviewed} to review</span>}
          {d && !d.unreviewed && change && (
            <span className={`td-trend ${change.tone}`} aria-label={change.label ?? change.text}>
              {change.arrow && <Icon name={change.arrow} size="sm" />}{change.text}
            </span>
          )}
          {!current.loading && !d && <span className="td-kpi-failed">{current.missing ? "Not set up yet" : "Couldn't load"}</span>}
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
    setState((s) => ({ ...s, loading: true }));   // a refresh: the last floor plan stays, dimmed and marked busy
    supabase.rpc("zella_table_board", { p_business_id: workspace.id }).then(({ data, error }) => {
      if (live) setState({ data: error ? null : data, error: error ? friendly(error) : "", loading: false });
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
      {state.error && !state.loading ? <Empty icon="error" title="Couldn't load the tables">{state.error}</Empty>
        : !state.data || (state.error && state.loading) ? <Empty title={LOADING} />
        : !tables.length ? <Empty icon="table_restaurant" title="No tables yet">Add them in Settings → Tables and seating.</Empty>
        : <div className={state.loading ? "td-layout-busy" : undefined} aria-busy={state.loading || undefined}><FloorPlan compact tables={tables.filter((t) => t.section === show)} onSelect={() => onGo("tables")} label={`${show} floor plan`} tz={tz} formatTime={formatTime} /></div>}
    </Card>
  );
}

function Card({ title, action, children, className = "", tabs }) {
  return (
    <section className={`ba-panel td-card ${className}`}>
      <div className="td-card-head"><h2>{title}</h2>{action}</div>
      {tabs}
      <div className="td-card-body">{children}</div>
    </section>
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
        <Empty icon="call" title={loading ? LOADING : "No calls in the last 7 days"}>{!loading && "Each day's calls appear here as a bar."}</Empty>
      )}
    </Card>
  );
}

// Open work across this business's own record types: open, overdue and due today, each opening its list.
function WorkCard({ work, operations, loading, failed, wide, onGo }) {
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
        <Empty icon={failed ? "error" : "assignment"} title={loading ? LOADING : failed ? "Couldn't load open work" : work === null ? "Open work isn't available yet" : operations.some((t) => t.enabled) ? "Nothing open" : "No records set up yet"}>
          {!loading && !failed && work !== null && !operations.some((t) => t.enabled) && "Your record types appear here once your industry setup is done."}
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

// Today's cards share the one empty state (ui/EmptyState.jsx) and the Zella Voice loader while a card waits.
const LOADING = "Loading…";
// true when Today's main read failed: every card built from it says so instead of looking empty (UX-1)
const TodayFailed = createContext(false);
function Empty({ title, children, icon = "inbox", action }) {
  const failed = useContext(TodayFailed);
  if (title === LOADING) return <ZellaLoader />;
  if (failed) return <EmptyState compact alert icon="error" title="Couldn't load this card">Nothing was changed. Use Try again at the top of the page.</EmptyState>;
  return <EmptyState compact icon={icon} title={title} action={action} alert={icon === "error"}>{children}</EmptyState>;
}

// refresh: changes when the workspace asks for fresh data (Refresh, pull to refresh); Today reads again without being
// remounted, so its chosen day and filter stay. onTaskDone: after a task is completed here (the bell and "Needs you
// now" read again).
export default function BusinessToday({ workspace, industry, operations = [], capabilities, canEdit = true, paymentStop = null, onAddLead, onBook, onGo, onNotice, onOpenPerson, refresh = 0, onTaskDone, onDayChange }) {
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
  const agent = receptionistState(workspace, paymentStop);

  const today = todayInput(tz);
  const [day, setDay] = useState(today);
  // the app's phone New booking books on the day shown here
  useEffect(() => { onDayChange?.(day); }, [day, onDayChange]);
  const [tab, setTab] = useState("all");
  const [loaded, setData] = useState(null);
  // the data names its own day: on the first render after another day is chosen it is already hidden, before any load
  const data = loaded?.day === day ? loaded : null;
  // a new day counts as loading from its first render, before its load starts, so no card says Couldn't load
  const [loadingState, setLoading] = useState(true);
  // the failure names its day too: an older day's failure never shows on a newly chosen day
  const [failure, setFailure] = useState(null);
  const error = failure?.day === day ? failure.text : "";
  // ...until that day's load fails: then the failure shows instead of a loader that never ends
  const loading = loadingState || (data === null && failure?.day !== day);
  const [actionError, setActionError] = useState("");
  const [working, setWorking] = useState(null);
  const [moving, setMoving] = useState(null);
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
    setFailure(null);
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
        supabase.from("calls_view").select("id, status, answered, direction, ai_handled, needs_human, from_number, customer_id, created_at, summary, outcome, metadata").eq("business_id", id)
          .order("created_at", { ascending: false }).limit(8),
        supabase.from("conversations").select("id, subject, channel, status, last_message_at, customer_id, ai_handled").eq("business_id", id)
          .order("last_message_at", { ascending: false, nullsFirst: false }).limit(8),
        supabase.from("crm_tasks").select("id, title, body, priority, due_at, customer_id, assigned_to").eq("business_id", id).eq("status", "open")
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
      // not deployed yet (null, "isn't available yet") is told apart from a failed read ("Couldn't load")
      const workMissing = !!ops.error && (ops.error.code === "PGRST202" || /could not find the function/i.test(ops.error.message ?? ""));
      const work = ops.error ? null : ops.data ?? [];
      const workFailed = !!ops.error && !workMissing;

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
        day,
        workFailed,
        workMissing,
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
      if (request === loadSeq.current) setFailure({ day, text: friendly(err) });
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
  // tasks ticked on a phone are hidden while their Undo is offered, and after it is sent until Today reads again: the card
  // says so instead of "Nothing to follow up", and offers Undo only while a change still waits (store.has)
  const hiddenTasks = (data?.tasks ?? []).filter((t) => views.get(t.id)?.hidden);
  const tasksWaitingUndo = hiddenTasks.some((t) => store.has(t.id));
  const person = (id, label) => (id && onOpenPerson ? <button type="button" className="ba-namebtn" onClick={() => onOpenPerson(id)}>{label}</button> : <span>{label}</span>);

  const now = Date.now();
  const appts = (data?.appts ?? []).map((a) => ({ ...a, stage: stage(a, now) }));
  const active = appts.filter((a) => !["cancelled", "no_show"].includes(a.stage));
  const guests = active.reduce((n, a) => n + (a.party_size ?? 0), 0);
  const showGuests = cfg.guests;
  const showStaff = cfg.staffColumn && appts.some((a) => a.staff_id);
  const TABS = [["all", "All", appts.length], ["upcoming", "Upcoming", appts.filter((a) => ["upcoming", "late"].includes(a.stage)).length],
    ["arrived", cfg.arrived, appts.filter((a) => a.stage === "arrived").length], ["completed", "Completed", appts.filter((a) => a.stage === "completed").length],
    ["cancelled", "Canceled", appts.filter((a) => ["cancelled", "no_show"].includes(a.stage)).length]];
  const rows = appts.filter((a) => tab === "all" || (tab === "upcoming" ? ["upcoming", "late"].includes(a.stage) : tab === "cancelled" ? ["cancelled", "no_show"].includes(a.stage) : a.stage === tab));
  const STAGE = { upcoming: ["Upcoming", "info"], late: ["Running late", "danger"], arrived: [cfg.arrived, "success"], completed: ["Completed", ""], cancelled: ["Canceled", ""], no_show: ["No show", "danger"] };
  const isToday = day === today;
  const dayLabel = isToday ? "today" : formatLongDate(dayBounds(day, tz).start, tz);
  const p = data?.prev;
  const bookingWord = term("appointments");
  const oneBooking = term("appointment");
  const opsTypes = operations.filter((t) => opsKeys.includes(t.key));

  return (
    <TodayFailed.Provider value={!loading && !data}>
    <>
      <div className="ba-page-head td-head">
        <div>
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
          {canEdit && scheduling && <button type="button" className="ba-btn primary" onClick={() => onBook({ date: day })}><Icon name="add" size="sm" />New {oneBooking.toLowerCase()}</button>}
          {canEdit && (scheduling && cfg.walkIn
            ? <button type="button" className="ba-btn" onClick={() => onBook({ walkIn: true })}><Icon name="directions_walk" size="sm" />Walk in</button>
            : <button type="button" className={`ba-btn ${scheduling ? "" : "primary"}`} onClick={onAddLead}><Icon name="person_add" size="sm" />Add lead</button>)}
          <button type="button" className="ba-btn ghost" onClick={reloadAll} disabled={loading} aria-label="Refresh"><Icon name="refresh" size="sm" /></button>
        </div>
      </div>

      {error && <div className="ba-banner error" role="alert">Couldn't load everything: {error}{data ? " Showing the last figures loaded." : ""} <button type="button" className="ba-link" onClick={reloadAll}>Try again</button></div>}
      {actionError && <div className="ba-banner error" role="alert">{actionError}</div>}
      {/* On a phone: "Needs you now" (approved 25 Nov 2026, P14). Nothing on a tablet or desktop. */}
      <TodayTopSlot />
      {isToday && <UsageLive key={refresh} workspace={workspace} onGo={onGo} />}

      <div className="td-kpis">
        {scheduling && <Kpi icon="event" label={`${bookingWord} ${isToday ? "today" : ""}`.trim()} value={active.length} loading={loading && !data} unavailable={!data && !loading} change={p && trend(active.length, p.bookings)} />}
        {!scheduling && <Kpi icon="pending_actions" label="Open work" value={(data?.work ?? []).reduce((n, w) => n + w.open, 0)} loading={loading && !data} unavailable={(!data && !loading) || (data != null && data.work === null)} unavailableText={data?.workMissing ? "Not set up yet" : "Couldn't load"} />}
        {scheduling && showGuests && <Kpi icon="groups" label={`Total ${term("customers").toLowerCase()}`} value={guests} loading={loading && !data} unavailable={!data && !loading} change={p && trend(guests, p.guests)} />}
        <Kpi icon="person_add" label="New leads" value={data?.leads.length ?? 0} loading={loading && !data} unavailable={!data && !loading} change={p && trend(data.leads.length, p.leads)} />
        <Kpi icon="smart_toy" label="AI answered calls" value={data?.aiCalls ?? 0} loading={loading && !data} unavailable={!data && !loading} change={p && trend(data.aiCalls, p.aiCalls)} />
        <Kpi icon="phone_missed" label="Missed calls" value={data?.missed ?? 0} loading={loading && !data} unavailable={!data && !loading} change={p && trend(data.missed, p.missed, false)} />
        <SpamKpi workspace={workspace} day={day} tz={tz} refresh={refresh} onOpen={() => onGo("spam")} />
      </div>

      <div className="td-grid">
        {!scheduling && <WorkCard work={data?.work} operations={operations} loading={loading && !data} failed={!loading && (!data || data.workFailed)} wide onGo={onGo} />}
        {scheduling && <Card className="td-span2" title={isToday ? `Today's ${bookingWord.toLowerCase()}` : bookingWord}
          action={<button type="button" className="ba-btn sm" onClick={() => onGo("calendar")}>View calendar</button>}
          tabs={
            <div className="td-tabs" role="tablist" aria-label={`${bookingWord} by status`}>
              {TABS.map(([key, label, n]) => (
                <button key={key} type="button" role="tab" aria-selected={tab === key} className={tab === key ? "active" : ""} onClick={() => setTab(key)}>
                  {label} <span>{n}</span>
                </button>
              ))}
            </div>
          }>
          {rows.length ? (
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
                    const tableName = !(a.table_ids ?? []).length ? "Not set" : tableNames === null ? "…" : tableNames === "failed" ? "Couldn't load" : a.table_ids.map((id) => tableNames[id] ?? "Table").join(" + ");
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
            <Empty icon={!loading && !data ? "error" : "event"} title={loading && !data ? LOADING : !data ? `Couldn't load ${bookingWord.toLowerCase()}` : `No ${bookingWord.toLowerCase()} ${tab === "all" ? dayLabel : "here"}`}
              action={!loading && data && tab === "all" && canEdit
                ? <button type="button" className="ba-btn sm" onClick={() => onBook({ date: day })}><Icon name="add" size="sm" />New {oneBooking.toLowerCase()}</button> : null}>
              {!loading && data && tab === "all" && canEdit && "Bookings your AI receptionist or your team make show up here."}
            </Empty>
          )}
        </Card>}

        <Card title="AI receptionist activity" action={<Pill tone={agent.tone} dot={agent.live} pulse={agent.live}>{agent.live ? "Live" : agent.label}</Pill>}>
          {data?.activity.length ? (
            <ul className="td-feed">
              {data.activity.map((x) => {
                const who = personName(x.customer) ?? x.from_number ?? "a caller";
                const [icon, tone, text, sub] = x.kind === "message"
                  ? ["sms", "", `Replied by ${x.channel === "email" ? "email" : "text"} to ${who}`, x.subject]
                  : x.status === "missed" ? ["phone_missed", "rose", `Missed call from ${who}`, x.metadata?.followed_up_at ? "Followed up" : "Waiting for a call back"]
                    : x.needs_human ? ["support_agent", "amber", `Handed ${who} to a person`, x.summary]
                      : !isAnswered(x) ? ["call", "", `Call with ${who}: ${callResult(x).label.toLowerCase()}`, x.summary || x.outcome] : ["call", "", `${x.ai_handled ? "Answered" : "Call with"} ${who}`, x.summary || x.outcome];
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
            <Empty icon={!loading && !data ? "error" : "smart_toy"} title={loading && !data ? LOADING : !data ? "Couldn't load activity" : "No activity yet"}>{!loading && data && (agent.note ?? (agent.live ? "Calls and messages your AI receptionist handles appear here." : "Starts once your AI receptionist is live."))}</Empty>
          )}
        </Card>

        {tablesOn && <TodayFailed.Provider value={false}><TableLayoutCard workspace={workspace} tz={tz} refresh={`${refresh}:${tableRound}`} onGo={onGo} /></TodayFailed.Provider>}

        <WeekChart week={data?.week} loading={loading && !data} selected={day} onOpen={() => onGo("calls")} />

        {scheduling && <WorkCard work={data?.work} operations={operations} loading={loading && !data} failed={!loading && (!data || data.workFailed)} onGo={onGo} />}
        {scheduling && <NeedsRecordCard workspace={workspace} tz={tz} canEdit={canEdit} onGo={onGo} onNotice={onNotice} />}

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
              ) : <Empty icon="assignment" title={loading && !data ? LOADING : `No open ${t.plural.toLowerCase()}`} />}
            </Card>
          );
        })}

        {scheduling && <Card title={`Top ${term("customers").toLowerCase()}`} action={<button type="button" className="ba-btn sm" onClick={() => onGo("customers")}>View all</button>}>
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
          ) : <Empty icon="star" title={loading && !data ? LOADING : "No completed visits yet"}>{!loading && `Ranked by completed ${bookingWord.toLowerCase()} in the last 90 days.`}</Empty>}
        </Card>}

        <Card title="Tasks and follow ups" action={<button type="button" className="ba-btn sm" onClick={() => onGo("tasks")}>View all</button>}>
          {todayTasks.length ? (
            <ul className="td-list">
              {todayTasks.map((t) => {
                const overdue = t.due_at && new Date(t.due_at).getTime() < now;
                return (
                  <li key={t.id}>
                    <input type="checkbox" disabled={!canEdit || !mayWorkOn(workspace, t.assigned_to, { nobody: true }) || working === `task-${t.id}`} aria-label={`Mark "${t.title}" done`} onChange={() => completeTask(t)} />
                    <div><strong>{t.title}</strong><small>{personName(t.customer) ?? t.body ?? ""}</small></div>
                    <div className="td-right">
                      {t.priority && t.priority !== "normal" && <Pill tone={PRIORITY_TONE[t.priority]}>{t.priority === "urgent" ? "Urgent" : "High"}</Pill>}
                      {t.due_at && <small className={overdue ? "td-overdue" : ""}>{overdue ? "Overdue" : `Due ${formatTime(t.due_at, tz)}`}</small>}
                    </div>
                  </li>
                );
              })}
            </ul>
          ) : <Empty icon="task_alt" title={loading && !data ? LOADING : hiddenTasks.length ? "Marked done" : "Nothing to follow up"}>{!loading && (tasksWaitingUndo ? "Saving. While the message below still shows Undo, you can bring a task back." : hiddenTasks.length ? "Saved. The list updates when Today reads again." : "Tasks from calls, leads and your team appear here.")}</Empty>}
        </Card>

        {scheduling && <Card title={`Upcoming ${bookingWord.toLowerCase()}`} action={<button type="button" className="ba-btn sm" onClick={() => onGo("calendar")}>View all</button>}>
          {data?.upcoming.length ? (
            <ul className="td-list">
              {data.upcoming.map((a) => (
                <li key={a.id}>
                  <span className="ba-kpi-icon"><Icon name="event" size="sm" /></span>
                  <div><strong>{personName(a.customer) ?? a.title}</strong><small>{formatLongDate(a.start_time, tz)}, {formatTimeYours(a.start_time, tz)}{a.party_size ? `, ${a.party_size} ${term("customers").toLowerCase()}` : ""}</small></div>
                </li>
              ))}
            </ul>
          ) : <Empty icon="event_upcoming" title={loading && !data ? LOADING : "Nothing in the next 7 days"} />}
        </Card>}

        {cfg.connect.filter((key) => !(key === "tables" && tablesOn)).map((key) => {   // the live layout replaces the placeholder
          const c = CONNECT[key];
          return (
            <Card key={key} title={c.title} className="td-connect">
              <div className="td-connect-body">
                <span className="ba-kpi-icon"><Icon name={c.icon} size="sm" /></span>
                <p>{c.text}</p>
                {key === "reviews" && <button type="button" className="ba-btn sm" onClick={() => onGo("settings/messages/reviews")}>Review link</button>}
                {key === "tables" && operations.some((t) => t.key === "tables" && t.enabled) && <button type="button" className="ba-btn sm" onClick={() => onGo("rec:tables")}>Open tables</button>}
                {key !== "reviews" && key !== "tables" && ["owner", "admin"].includes(workspace.role) && <button type="button" className="ba-btn sm" onClick={() => onGo("integrations")}>Integrations</button>}
              </div>
            </Card>
          );
        })}
      </div>

      {moving && (
        <RescheduleModal workspace={workspace} term={term} appt={moving} person={moving.customer}
          onClose={() => setMoving(null)} onSaved={(message) => { setMoving(null); onNotice(message); load(); }} />
      )}
    </>
    </TodayFailed.Provider>
  );
}
