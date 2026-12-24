import { usePhoneUi } from "./navigation/phoneContext";
import { usePendingViews } from "./navigation/PhoneNav";
import { createPendingStore, deferChange, pendingToastText, undoAll } from "./navigation/phoneHelpers";
import { keepaliveReady, sendKeepalive } from "./navigation/keepalive";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from "react";
import { UsageBanners, useUsage } from "./UsageLive";
import { supabase } from "./supabase";
import { Icon, Pill, personName } from "./BusinessUI";
import { makeTerm, receptionistState } from "./businessWorkspace";
import { formatLongDate, formatTime, formatTimeYours, timeAgo, todayInput } from "./businessTime";
import { yourTime } from "./lib/time";
import { changed, friendly, noShowNotice, setCheckIn } from "./BusinessShared";
import { Reschedule } from "./calendar/BookingSheet";
import { CONNECT, todayConfig } from "./todayConfig";
import { humanize } from "./copy/labels";
import { mayWorkOn } from "./crm/assignee";
import { ContactLink } from "./crm/ContactLink";
import { hideNumbers, taskTitle } from "./crm/taskTitle";
import { capabilityOn } from "./navigation/navConfig";
import { FloorPlan } from "./FloorPlan";
import { EmptyState } from "./ui/EmptyState";
import { ZellaLoader } from "./ui/ZellaLoader";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { useMatchMedia } from "./navigation/usePhoneLayout";
import { addDays, comparison, dayBounds, messagesWaiting, openRecords, trend } from "./home/homeReads";
import { ActivityCard, AvaCard, CallsCard, CountStat, DateRangePicker, FactRow, HomeCard, NeedsAttentionCard, StatCard, StatRow } from "./home/HomeCards";
import { receptionistName } from "./receptionistName";

// Home (the renamed Today, D-352; its layout approved 22 Dec 2026): the figures, what needs attention, the receptionist,
// calls and activity (home/HomeCards.jsx, each reading for itself), then the day's bookings and the cards Today always
// had. Built only from this business's real records, read with the member's own session so row level
// security returns this business's data only. Words follow the industry (Reservations, Patients, Technicians ...)
// and todayConfig.js decides the few industry-specific columns and cards. Where Zella Voice has no data source yet it says
// so plainly instead of showing numbers.

const SOURCE = {
  manual: ["Team", "person"], phone: ["Phone", "call"], call: ["Phone", "call"], phone_call: ["Phone", "call"], voice: ["AI receptionist", "smart_toy"], ai_call: ["AI receptionist", "smart_toy"],
  walk_in: ["Walk in", "directions_walk"], website: ["Online", "language"], website_chat: ["Online chat", "chat"],
  google: ["Google", "travel_explore"], meta: ["Meta", "thumb_up"], referral: ["Referral", "group"], other: ["Other", "more_horiz"],
};
const PRIORITY_TONE = { urgent: "danger", high: "warning", normal: "" };

const minutes = (a) => (a.end_time ? Math.round((new Date(a.end_time) - new Date(a.start_time)) / 60000) : null);

// Where a booking is in its day. Final states first.
function stage(a, now) {
  if (a.status === "cancelled") return "cancelled";
  if (a.status === "no_show") return "no_show";
  if (a.status === "completed") return "completed";
  if (a.checked_in_at || a.arrived_at || a.in_service_at) return "arrived";
  return new Date(a.start_time).getTime() < now ? "late" : "upcoming";
}

// Spam: suspected spam incidents for the selected day, how many still need a look, and the same day last week.
// Real counts from zella_spam_overview (owners, admins and managers only); the whole card opens Spam protection.
const SPAM_ROLES = ["owner", "admin", "manager"];
function SpamRow({ workspace, day, tz, refresh, onOpen }) {
  const [state, setState] = useState({ loading: true });
  const allowed = SPAM_ROLES.includes(workspace.role);
  // the answer names the query it belongs to, so a new day, business or refresh shows the loader from its first draw
  const queryKey = `${workspace.id}|${day}|${tz}|${refresh}`;
  useEffect(() => {
    if (!allowed) return undefined;
    let live = true;
    setState({ key: queryKey, loading: true });   // a new day, refresh or business: never the last query's count shown as current
    const cur = dayBounds(day, tz);
    const prev = comparison({ from: day, to: day }, tz, { toNow: true });
    const ask = (b) => supabase.rpc("zella_spam_overview", { p_business_id: workspace.id, p_from: b.start.toISOString(), p_to: b.end.toISOString() });
    Promise.all([ask(cur), ask(prev)]).then(([a, b]) => {
      if (!live) return;
      if (a.error) {
        // not deployed yet: the function (PGRST202) or the table behind it (42P01) is missing
        const missing = a.error.code === "PGRST202" || a.error.code === "42P01" || /could not find the function/i.test(a.error.message ?? "");
        setState({ key: queryKey, loading: false, missing, failed: !missing });
      } else {
        setState({ key: queryKey, loading: false, data: a.data, prev: b.error ? null : b.data, words: prev });
      }
    });
    return () => { live = false; };
    // queryKey is made of these same inputs
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [allowed, workspace.id, day, tz, refresh]);
  if (!allowed) return null;
  const current = state.key === queryKey ? state : { loading: true };
  const d = current.data;
  const change = d && current.prev && trend(d.total, current.prev.total, false, current.words);
  return <FactRow label="Spam" onOpen={onOpen} value={d?.total} status={current.loading ? "loading" : d ? "ready" : "failed"}
    failedText={current.missing ? "Not set up yet" : "Couldn't load"}
    note={d && (d.unreviewed > 0 ? `${d.unreviewed} to review` : change?.text)} tone={d?.unreviewed > 0 ? "down" : change?.tone}
    openLabel={d ? `Spam: ${d.total} suspected, ${d.unreviewed} to review. Open Spam protection`
      : current.loading ? "Spam: loading. Open Spam protection"
        : current.missing ? "Spam: not set up yet. Open Spam protection" : "Spam: couldn't load. Open Spam protection"} />;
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
    <Card className="td-layout" title="Table layout" action={<Button variant="outline" onClick={() => onGo("tables")}>View full layout</Button>}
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

const PAIR = "tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-6 tw:xl:grid-cols-12", WIDE = "tw:min-w-0 tw:xl:col-span-8", SIDE = "tw:min-w-0 tw:xl:col-span-4";
const article = (word) => (/^[aeiou]/i.test(word) ? "an" : "a");
const shortDate = (date) => formatLongDate(`${date}T12:00:00Z`, "UTC").replace(/^\w+, /, "");
const noteOf = (change) => ({ note: change?.text, tone: change?.tone });

// The cards Today always had, in the kit's card.
const BOOKINGS_PANEL = "home-bookings-panel";   // what the status tabs show
function Card({ title, description, action, children, className = "", tabs, panel }) {
  return <HomeCard natural title={title} description={description} action={action} className={className}>{tabs}{panel ? <div role="tabpanel" {...panel}>{children}</div> : children}</HomeCard>;
}

const workWords = (w) => [`${w.open} open`, w.due_today && `${w.due_today} due today`, w.overdue && `${w.overdue} overdue`, w.unassigned && `${w.unassigned} unassigned`].filter(Boolean).join(", ");
// Open work of the record types that don't have a card of their own here (the first two have theirs, with the same counts).
function WorkCard({ work, onGo }) {
  if (!work.length) return null;
  return (
    <Card title="Other open work">
      <ul className="td-list">
        {work.map((w) => (
          <li key={w.key}>
            <span className="ba-kpi-icon"><Icon name={w.icon || "folder"} size="sm" /></span>
            <div><button type="button" className="ba-namebtn" onClick={() => onGo(`rec:${w.key}`)}>{w.plural}</button><small>{workWords(w)}</small></div>
            {w.overdue > 0 && <Pill tone="danger">{w.overdue} overdue</Pill>}
          </li>
        ))}
      </ul>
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
    <Card title={`Which ${kind}?`} action={<Button variant="outline" onClick={() => onGo("calendar")}>Calendar</Button>}>
      <ul className="td-list">
        {rows.slice(0, 6).map((r) => (
          <li key={r.appointment_id}>
            <div><strong>{r.title}</strong><small>{formatLongDate(r.start_time, tz)}, {formatTimeYours(r.start_time, tz)}
              {r.suggested ? `, ${r.suggested.title}?` : `, ${r.choices.length} on file`}</small></div>
            {canEdit && r.suggested && <Button variant="outline" onClick={() => confirm(r.appointment_id)}>Confirm</Button>}
          </li>
        ))}
      </ul>
    </Card>
  );
}

// Today's cards share the one empty state (ui/EmptyState.jsx) and the Zella Voice loader while a card waits.
const LOADING = "Loading…";
// Set around a card whose own read failed: the retry to offer. The card says so instead of looking empty (UX-1).
const PartFailed = createContext(null);
function Empty({ title, children, icon = "inbox", action }) {
  const failed = useContext(PartFailed);
  if (title === LOADING) return <ZellaLoader />;
  if (failed) return <EmptyState compact alert icon="error" title="Couldn't load this card" action={<Button variant="outline" onClick={failed}>Try again</Button>}>Nothing was changed.</EmptyState>;
  return <EmptyState compact icon={icon} title={title} action={action} alert={icon === "error"}>{children}</EmptyState>;
}

// signals, urgent: the callers waiting, overdue tasks and spam the shell reads for the bell and the menu, and how many of
// all that waits is urgent. actions: what this person may add (the More menu). can: which pages this person has.
// refresh: changes when the workspace asks for fresh data (Refresh, pull to refresh); Today reads again without being
// remounted, so its chosen day and filter stay. onTaskDone: after a task is completed here (the bell and "Needs you
// now" read again).
export default function BusinessToday({ workspace, industry, operations = [], capabilities, canEdit = true, paymentStop = null, signals, urgent = 0, actions = [], phone, can = () => true, onAddLead, onBook, onGo, onNotice, onOpenPerson, onTestVoice, refresh = 0, onTaskDone }) {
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
  // the days the figures cover; the bookings, new leads and other day cards show the last of them
  const [picked, setRange] = useState(null);   // null: today, also after midnight
  const range = picked ?? { from: today, to: today };
  const day = range.to;
  const name = receptionistName(workspace);
  const usage = useUsage(workspace, refresh);
  const wide = useMatchMedia("(min-width: 1024px)");
  const phoneRows = !useMatchMedia("(min-width: 768px)");   // under this the bookings are simple rows, not a table
  const [tab, setTab] = useState("all");
  const [loaded, setData] = useState(null);
  // the data names its own day: on the first render after another day is chosen it is already hidden, before any load
  const data = loaded?.day === day ? loaded : null;
  // a new day counts as loading from its first render, before its load starts, so no card says Couldn't load
  const [loadingState, setLoading] = useState(true);
  // the failure names its day too: an older day's failure never shows on a newly chosen day. It is only for a read that
  // failed altogether; one part failing marks that part (data.failed), and the other cards show as usual.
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
    const before = comparison({ from: day, to: day }, tz, { toNow: true });   // new leads: up to the same time of day
    const next7 = { start: cur.end, end: dayBounds(addDays(day, 8), tz).start };
    const since90 = new Date(Date.now() - 90 * 864e5).toISOString();
    const iso = (d) => d.toISOString();
    try {
      const parts = {
        appts: supabase.from("appointments").select("*").eq("business_id", id).gte("start_time", iso(cur.start)).lt("start_time", iso(cur.end)).order("start_time"),
        prevAppts: supabase.from("appointments").select("id, party_size").eq("business_id", id).not("status", "in", "(cancelled,no_show)").gte("start_time", iso(prev.start)).lt("start_time", iso(prev.end)).limit(1000),
        leads: supabase.from("customers").select("id", { count: "exact", head: true }).eq("business_id", id).gte("created_at", iso(cur.start)).lt("created_at", iso(cur.end)),
        prevLeads: supabase.from("customers").select("id", { count: "exact", head: true }).eq("business_id", id).gte("created_at", iso(before.start)).lt("created_at", iso(before.end)),
        tasks: supabase.from("crm_tasks").select("id, title, body, priority, due_at, customer_id, assigned_to").eq("business_id", id).eq("status", "open")
          .order("due_at", { ascending: true, nullsFirst: false }).limit(6),
        visits: supabase.from("appointments").select("customer_id, status").eq("business_id", id).eq("status", "completed").gte("start_time", since90).not("customer_id", "is", null).limit(3000),
        upcoming: supabase.from("appointments").select("id, title, start_time, customer_id, status, party_size").eq("business_id", id).neq("status", "cancelled")
          .gte("start_time", iso(next7.start)).lt("start_time", iso(next7.end)).order("start_time").limit(6),
        records: opsKeys.length ? openRecords(supabase, id, opsKeys) : { data: [] },
        staff: cfg.staffColumn ? supabase.from("staff_members").select("id, name").eq("business_id", id) : { data: [] },
      };
      // each part on its own: one that fails is named in `failed`, and only its card says so
      const keys = Object.keys(parts);
      const answers = await Promise.all(keys.map((k) => Promise.resolve(parts[k]).catch((e) => ({ error: e }))));
      const result = Object.fromEntries(keys.map((k, n) => [k, answers[n]]));
      const failed = Object.fromEntries(keys.filter((k) => result[k].error).map((k) => [k, true]));
      if (failed.appts && failed.tasks && failed.leads && failed.upcoming) throw result.appts.error;   // nothing answered: the page says so
      const { appts, prevAppts, tasks, visits, upcoming, records, staff } = Object.fromEntries(keys.map((k) => [k, result[k].data ?? []]));
      // Open work per enabled record type (zella_today_operations). Before that update is applied: none.
      const ops = await supabase.rpc("zella_today_operations", { p_business_id: id });
      // not deployed yet (null, "isn't available yet") is told apart from a failed read ("Couldn't load")
      const workMissing = !!ops.error && (ops.error.code === "PGRST202" || /could not find the function/i.test(ops.error.message ?? ""));
      const work = ops.error ? null : ops.data ?? [];
      const workFailed = !!ops.error && !workMissing;

      const visitCount = {};
      for (const v of visits) visitCount[v.customer_id] = (visitCount[v.customer_id] ?? 0) + 1;
      const top = Object.entries(visitCount).sort((a, b) => b[1] - a[1]).slice(0, 5);

      const ids = [...new Set([...appts, ...tasks, ...upcoming, ...records].map((r) => r.customer_id).concat(top.map(([cid]) => cid)).filter(Boolean))];
      // what each booking is for (pet, vehicle, property ...), where linked
      const forIds = [...new Set(appts.map((a) => a.record_id).filter(Boolean))];
      const forRes = forIds.length ? await supabase.from("crm_records").select("id, title").in("id", forIds) : { data: [] };
      const forTitle = Object.fromEntries((forRes.data ?? []).map((r) => [r.id, r.title]));
      let people = {};
      if (ids.length) {
        // names that can't be read never empty the page: a booking shows its title instead
        const { data: rows } = await supabase.from("customers").select("id, first_name, last_name, company_name, phone, source").in("id", ids);
        people = Object.fromEntries((rows ?? []).map((p) => [p.id, p]));
      }
      const withPerson = (r) => ({ ...r, customer: people[r.customer_id] });

      if (request !== loadSeq.current) return;
      store.clearSettledSnapshot(settledBefore, "today");
      setData({
        day,
        workFailed,
        workMissing,
        appts: appts.map((a) => ({ ...withPerson(a), forTitle: forTitle[a.record_id] })),
        failed,
        prevGuests: failed.prevAppts ? null : prevAppts.reduce((n, a) => n + (a.party_size ?? 0), 0),
        before,
        leads: result.leads.count ?? 0,
        prevLeads: failed.prevLeads ? null : result.prevLeads.count ?? 0,
        tasks: tasks.map(withPerson),
        top: top.map(([cid, n]) => ({ customer: people[cid], id: cid, visits: n })).filter((t) => t.customer),
        upcoming: upcoming.map(withPerson),
        records: records.map(withPerson),
        work,
        staff: Object.fromEntries(staff.map((s) => [s.id, s.name])),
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

  // what a booking's row says and offers: the same on a phone's simple rows and in the table
  const bookingParts = (a) => {
    const [stageLabel, tone] = STAGE[a.stage];
    const [src, srcIcon] = SOURCE[a.customer?.source] ?? (a.customer?.source ? [a.customer.source, "more_horiz"] : ["", null]);
    const busy = working === `appt-${a.id}`;
    const mins = minutes(a);
    const note = a.description || a.internal_notes || a.location || "";
    const tableName = !(a.table_ids ?? []).length ? "–" : tableNames === null ? "…" : tableNames === "failed" ? "Couldn't load" : a.table_ids.map((id) => tableNames[id] ?? "Table").join(" + ");
    const staffName = data.staff[a.staff_id] ?? "–";
    const who = (
      <>
        {person(a.customer?.id, personName(a.customer) ?? a.title)}
        <span className="tw:block tw:text-xs tw:text-muted-foreground">{srcIcon && <Icon name={srcIcon} size="sm" className="tw:me-1 tw:align-middle" />}{[src, personName(a.customer) ? a.title : "", a.forTitle ? `for ${a.forTitle}` : ""].filter(Boolean).join(", ")}</span>
      </>
    );
    const action = (label, icon, run) => <Button key={label} variant="ghost" size="icon" disabled={busy} onClick={run} title={label} aria-label={`${label}: ${personName(a.customer) ?? a.title}`}><Icon name={icon} size="sm" /></Button>;
    const status = <><StatusBadge tone={tone}>{stageLabel}</StatusBadge>{a.booking_state === "requested" && <span className="tw:mt-1 tw:block tw:text-xs tw:text-muted-foreground">Request, not booked</span>}</>;
    const actions = (
      <>
        {a.customer?.phone && <Button asChild variant="ghost" size="icon"><ContactLink channel="call" id={a.customer.id} to={a.customer.phone} aria-label={`Call ${personName(a.customer) ?? ""}`} title="Call"><Icon name="call" size="sm" /></ContactLink></Button>}
        {/* Up to four actions, by state: upcoming = confirm, arrived, reschedule; late = arrived, no show;
            arrived = completed, undo. */}
        {canEdit && a.stage === "upcoming" && a.status === "scheduled" && action("Confirm", "check", () => setStatus(a, "confirmed", `${oneBooking} confirmed.`))}
        {canEdit && checkinsOn && ["upcoming", "late"].includes(a.stage) && action(`Mark ${cfg.arrived.toLowerCase()}`, "how_to_reg", () => checkIn(a))}
        {canEdit && a.stage === "upcoming" && action("Reschedule", "event_repeat", () => setMoving(a))}
        {canEdit && a.stage === "late" && action("Mark no show", "person_off", () => markNoShow(a))}
        {canEdit && a.stage === "arrived" && action("Mark completed", "task_alt", () => setStatus(a, "completed", `${oneBooking} completed.`))}
        {canEdit && checkinsOn && a.stage === "arrived" && a.checked_in_at && action(`Undo ${cfg.arrived.toLowerCase()}`, "undo", () => checkIn(a))}
      </>
    );
    return { mins, note, tableName, staffName, who, status, actions };
  };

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
  const STAGE = { upcoming: ["Upcoming", "info"], late: ["Running late", "danger"], arrived: [cfg.arrived, "success"], completed: ["Completed", "neutral"], cancelled: ["Canceled", "neutral"], no_show: ["No show", "danger"] };
  const round = `${refresh}:${tableRound}`;   // any refresh of the page reads every card again
  const isToday = day === today;
  // a card's own part failed (or nothing loaded): its retry; null while loading or loaded
  const partFailed = (part) => (!loading && (!data || data.failed[part]) ? reloadAll : null);
  const partStatus = (part) => (loading && !data ? "loading" : partFailed(part) ? "failed" : "ready");
  const dayLabel = isToday ? "today" : formatLongDate(dayBounds(day, tz).start, tz);
  const bookingWord = term("appointments");
  const oneBooking = term("appointment");
  const connect = cfg.connect.filter((key) => !(key === "tables" && tablesOn));   // the live layout replaces the placeholder
  const opsTypes = operations.filter((t) => opsKeys.includes(t.key));

  return (
    <div className="zv-home tw:flex tw:flex-col tw:gap-6">
      <div className="zv tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:text-2xl tw:font-semibold">Home</h1>
          <p className="tw:text-sm tw:text-muted-foreground">{formatLongDate(new Date(), tz)} at {workspace.name}</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <DateRangePicker range={range} today={today} wide={wide} onChange={(next) => setRange(next.from === today && next.to === today ? null : next)} />
          {canEdit && scheduling && <Button onClick={() => onBook({ date: day })} aria-label={`Book ${article(oneBooking)} ${oneBooking.toLowerCase()}`}><Icon name="add" size="sm" />Book<span className="tw:-ms-1 tw:hidden tw:sm:inline">{article(oneBooking)} {oneBooking.toLowerCase()}</span></Button>}
          {canEdit && !scheduling && <Button onClick={onAddLead}><Icon name="person_add" size="sm" />Add lead</Button>}
          <DropdownMenu modal={false}>
            <DropdownMenuTrigger asChild><Button variant="outline" size="icon" aria-label="More actions"><Icon name="more_horiz" size="sm" /></Button></DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="tw:w-56">
              {[...actions, { key: "refresh", label: "Refresh", icon: "refresh", onClick: reloadAll }].map((a) => <DropdownMenuItem key={a.key} className="tw:min-h-[var(--zella-tap-min)] tw:gap-2" onSelect={a.onClick}><Icon name={a.icon} size="sm" />{a.label}</DropdownMenuItem>)}
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
      </div>

      {error && <div className="ba-banner error" role="alert">Couldn't load everything: {error}{data ? " Showing the last figures loaded." : ""} <button type="button" className="ba-link" onClick={reloadAll}>Try again</button></div>}
      {actionError && <div className="ba-banner error" role="alert">{actionError}</div>}
      <UsageBanners workspace={workspace} usage={usage} onGo={onGo} />
      {/* Finish setting up goes here (approved layout); nothing shows until that feature exists. */}
      <div data-home-setup-slot hidden />

      <StatRow label="Key figures">
        <CountStat id="answered" workspace={workspace} label={`Calls answered by ${name}`} icon="call" range={range} toNow refresh={round}
          count={(b) => supabase.from("calls_view").select("id", { count: "exact", head: true }).eq("business_id", workspace.id).eq("ai_handled", true).gte("created_at", b.start.toISOString()).lt("created_at", b.end.toISOString())} />
        <CountStat id="missed" workspace={workspace} label="Missed calls" icon="phone_missed" range={range} toNow upIsGood={false} refresh={round}
          count={(b) => supabase.from("calls_view").select("id", { count: "exact", head: true }).eq("business_id", workspace.id).eq("status", "missed").gte("created_at", b.start.toISOString()).lt("created_at", b.end.toISOString())} />
        {scheduling && <CountStat id="booked" workspace={workspace} label={`${bookingWord} booked`} icon="event_available" range={range} refresh={round}
          count={(b) => supabase.from("appointments").select("id", { count: "exact", head: true }).eq("business_id", workspace.id).not("status", "in", "(cancelled,no_show)").gte("start_time", b.start.toISOString()).lt("start_time", b.end.toISOString())} />}
        {!scheduling && <StatCard icon="pending_actions" label="Open work" value={(data?.work ?? []).reduce((n, w) => n + w.open, 0)} status={loading && !data ? "loading" : data?.work ? "ready" : "failed"} failedText={data?.workMissing ? "Not set up yet" : "Couldn't load"} note="Right now" />}
        <CountStat id="messages" workspace={workspace} label="Messages waiting" icon="sms" refresh={round} onOpen={() => onGo("inbox")}
          count={() => messagesWaiting(supabase.from("conversations").select("id", { count: "exact", head: true }), workspace.id)} />
        <CountStat id={`tasks-${today}`} workspace={workspace} label="Tasks due today" icon="task_alt" refresh={round} onOpen={() => onGo("tasks")}
          count={() => supabase.from("crm_tasks").select("id", { count: "exact", head: true }).eq("business_id", workspace.id).eq("status", "open").gte("due_at", dayBounds(today, tz).start.toISOString()).lt("due_at", dayBounds(today, tz).end.toISOString())} />
      </StatRow>

      <div className={PAIR}>
        <div className={WIDE}><NeedsAttentionCard workspace={workspace} signals={signals} urgent={urgent} receptionist={name} refresh={round} can={can} onGo={onGo} /></div>
        <div className={`${SIDE} tw:flex tw:flex-col tw:gap-6`}><AvaCard workspace={workspace} agent={agent} name={name} phone={phone} usage={usage} stopped={Boolean(paymentStop?.paused)} refresh={round} can={can} onGo={onGo} onTest={onTestVoice} />
          <HomeCard natural title={isToday ? "Also today" : `Also on ${shortDate(day)}`}>
            <ul className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
              <FactRow label="New leads" value={data?.leads ?? 0} status={partStatus("leads")} retry={reloadAll} {...noteOf(data && trend(data.leads, data.prevLeads, true, data.before))} />
              {scheduling && showGuests && <FactRow label={`Total ${term("customers").toLowerCase()}`} value={guests} status={partStatus("appts")} retry={reloadAll} {...noteOf(data && trend(guests, data.prevGuests))} />}
              <SpamRow workspace={workspace} day={day} tz={tz} refresh={round} onOpen={() => onGo("spam")} />
            </ul>
          </HomeCard>
        </div>
      </div>
      <div className={PAIR}>
        <div className={WIDE}><CallsCard workspace={workspace} to={day} refresh={round} receptionist={name} onOpen={can("calls") ? () => onGo("calls") : null} /></div>
        <div className={SIDE}><ActivityCard workspace={workspace} refresh={round} receptionist={name} note={agent.live ? `Calls and messages ${name} handles appear here.` : `Starts once ${name} is live.`} /></div>
      </div>

      {scheduling && <PartFailed.Provider value={partFailed("appts")}>
        <Card title={isToday ? `Today's ${bookingWord.toLowerCase()}` : `${bookingWord}, ${dayLabel}`}
          action={<Button variant="outline" onClick={() => onGo("calendar")}>Open calendar</Button>}
          panel={{ id: BOOKINGS_PANEL, "aria-label": bookingWord }}
          tabs={
            <Tabs value={tab} onValueChange={setTab} className="tw:mb-2 tw:max-w-full tw:overflow-x-auto">
              <TabsList aria-label={`${bookingWord} by status`} className="tw:pointer-coarse:h-auto">
                {TABS.map(([key, label, n]) => <TabsTrigger key={key} value={key} aria-controls={BOOKINGS_PANEL} className="tw:px-3 tw:pointer-coarse:min-h-[var(--zella-tap-min)]">{label} <span className="tw:text-xs tw:text-muted-foreground tw:tabular-nums">{n}</span></TabsTrigger>)}
              </TabsList>
            </Tabs>
          }>
          {rows.length && phoneRows ? (
            <ul className="tw:divide-y tw:divide-border">
              {rows.map((a) => {
                const { mins, note, tableName, staffName, who, status, actions } = bookingParts(a);
                const yours = yourTime(a.start_time, tz);
                const facts = [formatTime(a.start_time, tz), mins ? `${mins} min` : "", showStaff && a.staff_id ? staffName : "", showGuests && a.party_size ? `${a.party_size} ${term("customers").toLowerCase()}` : "", tablesOn && (a.table_ids ?? []).length ? `Table ${tableName}` : ""].filter(Boolean).join(", ");
                return (
                  <li key={a.id} className="tw:py-3">
                    <div className="tw:font-medium">{who}</div>
                    <p className="tw:mt-1 tw:text-sm tw:tabular-nums">{facts}</p>
                    {yours && <p className="tw:text-xs tw:text-muted-foreground">{yours}</p>}
                    {note && <p className="tw:truncate tw:text-xs tw:text-muted-foreground">{note}</p>}
                    <div className="tw:mt-2 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
                      <div>{status}</div>
                      <div className="tw:ms-auto tw:flex tw:shrink-0 tw:*:size-[var(--zella-tap-min)]">{actions}</div>
                    </div>
                  </li>
                );
              })}
            </ul>
          ) : rows.length ? (
            <Table>
              <TableHeader><TableRow>
                <TableHead>Time</TableHead><TableHead>{term("customer")}</TableHead>{showGuests && <TableHead>{term("customers")}</TableHead>}{tablesOn && <TableHead>Table</TableHead>}{showStaff && <TableHead>{term("staff")}</TableHead>}
                <TableHead>Notes</TableHead><TableHead>Status</TableHead><TableHead><span className="tw:sr-only">Actions</span></TableHead>
              </TableRow></TableHeader>
              <TableBody>
                {rows.map((a) => {
                  const { mins, note, tableName, staffName, who, status, actions } = bookingParts(a);
                  return (
                    <TableRow key={a.id}>
                      <TableCell className="tw:font-medium tw:tabular-nums tw:whitespace-normal">{formatTime(a.start_time, tz)}{mins ? <span className="tw:block tw:text-xs tw:font-normal tw:text-muted-foreground">{mins} min</span> : null}{yourTime(a.start_time, tz) ? <span className="tw:block tw:text-xs tw:font-normal tw:text-muted-foreground">{yourTime(a.start_time, tz)}</span> : null}</TableCell>
                      <TableCell>{who}</TableCell>
                      {showGuests && <TableCell>{a.party_size ?? "–"}</TableCell>}
                      {tablesOn && <TableCell>{tableName}</TableCell>}
                      {showStaff && <TableCell className="tw:text-muted-foreground">{staffName}</TableCell>}
                      <TableCell className="tw:max-w-56 tw:truncate tw:text-muted-foreground" title={note}>{note || "–"}</TableCell>
                      <TableCell className="tw:whitespace-normal">{status}</TableCell>
                      <TableCell className="tw:p-0">
                        <div className="tw:flex tw:flex-wrap tw:justify-end">
                          {actions}
                        </div>
                      </TableCell>
                    </TableRow>
                  );
                })}
              </TableBody>
            </Table>
          ) : (
            <Empty icon={!loading && !data ? "error" : "event"} title={loading && !data ? LOADING : !data ? `Couldn't load ${bookingWord.toLowerCase()}` : `No ${bookingWord.toLowerCase()} ${tab === "all" ? dayLabel : "here"}`}
              action={!loading && data && tab === "all" && canEdit
                ? <Button variant="outline" onClick={() => onBook({ date: day })}><Icon name="add" size="sm" />New {oneBooking.toLowerCase()}</Button> : null}>
              {!loading && data && tab === "all" && canEdit && "Bookings your AI receptionist or your team make appear here."}
            </Empty>
          )}
        </Card>
      </PartFailed.Provider>}

      {/* as many beside each other as fit, and the last row fills the width: never a hole */}
      <div className="tw:flex tw:flex-wrap tw:gap-6 tw:*:min-w-0 tw:*:basis-72 tw:*:grow">
        {tablesOn && <TableLayoutCard workspace={workspace} tz={tz} refresh={round} onGo={onGo} />}

        <WorkCard work={(data?.work ?? []).filter((w) => !opsKeys.includes(w.key))} onGo={onGo} />
        {scheduling && <NeedsRecordCard workspace={workspace} tz={tz} canEdit={canEdit} onGo={onGo} onNotice={onNotice} />}

        <PartFailed.Provider value={partFailed("records")}>{opsTypes.map((t) => {
          const recs = (data?.records ?? []).filter((r) => r.type_key === t.key);
          const count = data?.work?.find((w) => w.key === t.key);
          return (
            <Card key={t.key} title={t.plural} description={count ? workWords(count) : data?.workFailed ? "Couldn't load how many are open" : null} action={<Button variant="outline" onClick={() => onGo(`rec:${t.key}`)}>View all</Button>}>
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
        })}</PartFailed.Provider>

        {scheduling && <PartFailed.Provider value={partFailed("visits")}><Card title={`Top ${term("customers").toLowerCase()}`} action={<Button variant="outline" onClick={() => onGo("customers")}>View all</Button>}>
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
        </Card></PartFailed.Provider>}

        <PartFailed.Provider value={partFailed("tasks")}><Card title="Tasks and follow ups" action={<Button variant="outline" onClick={() => onGo("tasks")}>View all</Button>}>
          {todayTasks.length ? (
            <ul className="td-list">
              {todayTasks.map((t) => {
                const overdue = t.due_at && new Date(t.due_at).getTime() < now;
                return (
                  <li key={t.id}>
                    <label className="tw:-m-3.5 tw:grid tw:size-[var(--zella-tap-min)] tw:shrink-0 tw:cursor-pointer tw:place-items-center"><input type="checkbox" disabled={!canEdit || !mayWorkOn(workspace, t.assigned_to, { nobody: true }) || working === `task-${t.id}`} aria-label={`Mark "${taskTitle(t.title)}" done`} onChange={() => completeTask(t)} /></label>
                    <div><strong>{taskTitle(t.title)}</strong><small>{personName(t.customer) ?? hideNumbers(t.body)}</small></div>
                    <div className="td-right">
                      {t.priority && t.priority !== "normal" && <Pill tone={PRIORITY_TONE[t.priority]}>{t.priority === "urgent" ? "Urgent" : "High"}</Pill>}
                      {t.due_at && <small className={overdue ? "td-overdue" : ""}>{overdue ? "Overdue" : `Due ${formatTime(t.due_at, tz)}`}</small>}
                    </div>
                  </li>
                );
              })}
            </ul>
          ) : <Empty icon="task_alt" title={loading && !data ? LOADING : hiddenTasks.length ? "Marked done" : "Nothing to follow up"}>{!loading && (tasksWaitingUndo ? "Saving. While the message below still shows Undo, you can bring a task back." : hiddenTasks.length ? "Saved. The list updates when Home reads again." : "Tasks from calls, leads and your team appear here.")}</Empty>}
        </Card></PartFailed.Provider>

        {scheduling && <PartFailed.Provider value={partFailed("upcoming")}><Card title={`Upcoming ${bookingWord.toLowerCase()}`} action={<Button variant="outline" onClick={() => onGo("calendar")}>View all</Button>}>
          {data?.upcoming.length ? (
            <ul className="td-list">
              {data.upcoming.map((a) => (
                <li key={a.id}>
                  <span className="ba-kpi-icon"><Icon name="event" size="sm" /></span>
                  <div><strong>{personName(a.customer) ?? a.title}</strong><small className="tw:whitespace-normal!">{formatLongDate(a.start_time, tz)}, {formatTimeYours(a.start_time, tz)}{a.party_size ? `, ${a.party_size} ${term("customers").toLowerCase()}` : ""}</small></div>
                </li>
              ))}
            </ul>
          ) : <Empty icon="event_upcoming" title={loading && !data ? LOADING : "Nothing in the next 7 days"} />}
        </Card></PartFailed.Provider>}

      </div>

      {connect.length > 0 && (
        <ul aria-label="Not connected yet" className="zv tw:grid tw:gap-x-6 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:px-6 tw:py-2 tw:md:grid-cols-2">
          {connect.map((key) => {
            const c = CONNECT[key];
            const [label, to] = key === "reviews" ? ["Review link", "settings/messages/reviews"] : key === "tables" ? (operations.some((t) => t.key === "tables" && t.enabled) ? ["Open tables", "rec:tables"] : []) : ["owner", "admin"].includes(workspace.role) ? ["Integrations", "integrations"] : [];
            return (
              <li key={key} className="tw:flex tw:items-center tw:gap-3 tw:py-3">
                <Icon name={c.icon} size="sm" className="tw:shrink-0 tw:text-muted-foreground" />
                <p className="tw:min-w-0 tw:flex-1 tw:text-xs tw:text-muted-foreground"><span className="tw:block tw:text-sm tw:font-medium tw:text-foreground">{c.title}</span>{c.text}</p>
                {to && <Button variant="outline" onClick={() => onGo(to)}>{label}</Button>}
              </li>
            );
          })}
        </ul>
      )}

      {moving && (
        <Reschedule workspace={workspace} can={can} booking={moving} person={moving.customer}
          onClose={() => setMoving(null)} onSaved={(message) => { setMoving(null); onNotice(message); load(); }} />
      )}
    </div>
  );
}
