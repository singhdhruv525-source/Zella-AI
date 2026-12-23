import { useEffect, useMemo, useState } from "react";
import { ChipSelect } from "./ui/ChipSelect.jsx";
import { SortHeader } from "./ui/table/TableKit.jsx";
import { ZellaLoader } from "./ui/ZellaLoader";
import { useServerPages, useSettled } from "./crm/paging";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill, avatarHue, initials, personName } from "./BusinessUI";
import { makeTerm, receptionistState } from "./businessWorkspace";
import { dayRange, formatDay, formatLongDate, formatTime, formatTimeYours, timeAgoLabel, zonedDateTime } from "./businessTime";
import { formatInstant, yourTime } from "./lib/time";
import {
  APPT_LABEL, APPT_TONE, Empty, Notice, PAGE_SIZE, PageHead, Pager, Segment, changed, clock, friendly, loadPeople,
  availabilityAt, findConflict, orThrow, sourceLabel, useLoad,
} from "./BusinessShared";
import { blockCovers, resourceRefusal } from "./schedulingLogic";
import { AddCustomerModal, BookAppointmentModal } from "./BusinessForms";
import { MonthGrid, TimeGrid, clockText, dayInfo, minutesInto } from "./BusinessCalendar";
import { ActivationCard } from "./BusinessWork";
import { ReceptionistEditor } from "./BusinessReceptionist";
import { BookingPanel, WRITE_ROLES } from "./BookingPanel";
import { todayConfig } from "./todayConfig";
import { humanize } from "./copy/labels";
import { formatPhone, formatTimeZone } from "./lib/format";
import { PAYMENT_STOP_READ_ONLY } from "./paymentStop";
import { useStopped } from "./paymentStopContext";
import { receptionistName } from "./receptionistName";

// The rest of the business app: Leads, People (Patients / Customers / Clients…),
// Calendar, Calls, Messages, AI Receptionist, Automations, Team and Settings.
// Everything is read with the signed-in member's own session, so Row Level
// Security returns this business's records only. Where there is nothing yet,
// each page says so instead of showing made-up numbers.

/* ------------------------------------------------------------------ */
/* Leads and people                                                    */
/* ------------------------------------------------------------------ */

// Clients: searched, filtered, sorted, counted and paged by the server across every customer of the business
// (zella_clients_page, sql/zella_crm_sorted_pages.sql). It used to load the newest 1,000 and filter them here, so
// anyone older was missing from the list and its search.
// The Source filter's "every source" choice: sent as no filter, so it can't clash with a source named "all".
const ALL_SOURCES = "all";
// a real source is sent as "s:<source>", so no stored source (even one named "all") can look like All sources
const sourceKey = (s) => `s:${s}`;
// The order before any header click (newest first), so Added reads as sorted for screen readers.
const CLIENT_DEFAULT_SORT = { key: "added", dir: "desc" };

function ClientsPage({ workspace, query, refreshKey, onOpenPerson }) {
  const term = makeTerm(workspace);
  const stopped = useStopped();   // the failed payment stop: nobody can be added (R12b)
  const [source, setSource] = useState(ALL_SOURCES);
  const [adding, setAdding] = useState(false);
  const [added, setAdded] = useState("");
  // A header click sorts on the server, across every client (null: the default, newest first).
  const [sort, setSort] = useState(null);
  const search = useSettled((query ?? "").trim());
  const list = useServerPages("zella_clients_page", {
    p_business_id: workspace.id, p_query: search || null, p_source: source === ALL_SOURCES ? null : source.slice(2), p_sort: sort?.key ?? "added", p_dir: sort?.dir ?? "desc",
  }, PAGE_SIZE);
  const { reload } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  const rows = list.rows;
  // every source the business has (not only this page's), for the Source filter
  const sources = Array.isArray(list.data?.sources) ? list.data.sources : [];
  const noun = term("customer").toLowerCase();
  const nounMany = term("customers").toLowerCase();
  const searching = Boolean(search);   // the search the server answered (settled; only spaces is no search)
  const filtered = searching || source !== ALL_SOURCES;

  return (
    <>
      <PageHead crumb={`Customers / ${term("customers")}`} title={term("customers")}
        sub={`Everyone your business has spoken with, with their ${term("appointments").toLowerCase()} and calls.`}>
        {workspace.role !== "viewer" && !stopped && (
          <button type="button" className="ba-btn primary" onClick={() => { setAdded(""); setAdding(true); }}>
            <Icon name="person_add" /><span>Add {term("customer").toLowerCase()}</span>
          </button>
        )}
      </PageHead>
      {added && <div className="ba-banner success" role="status"><span>{added}</span></div>}
      {adding && (
        <AddCustomerModal workspace={workspace} term={term} onClose={() => setAdding(false)} onDone={(res) => {
          setAdding(false);
          setAdded(res?.result === "exists" ? "They're already on file, so nobody new was added. Their profile is open."
            : res?.result === "needs_review" ? "Someone similar is already on file. A duplicate check was added to Tasks."
            : "Added.");
          reload();
          if (res?.customer_id && res.result !== "needs_review") onOpenPerson(res.customer_id);
        }} />
      )}

      <Notice error={list.status === "stale" ? `${list.error} Showing the last list loaded.` : list.error} onRetry={list.reload} />
      <section className="ba-panel">
        <div className="ba-toolbar">
          <span className="ba-muted">Search by name, phone or email above.</span>
          <ChipSelect label="Source" value={source} onChange={setSource} lead={<Icon name="hub" size="sm" />}
            options={[[ALL_SOURCES, "All sources"], ...sources.map((s) => [sourceKey(s), sourceLabel(s)])]} />
        </div>

        {list.status === "loading" || (list.loading && !list.data) ? <div className="ba-panel-body"><ZellaLoader /></div> : list.status === "failed" ? null : !rows.length && list.page > 0 ? (
          <div className="ba-panel-body">
            <Empty icon="group" title="Nothing more on this page"
              action={<button type="button" className="ba-btn sm" onClick={list.first}>Back to the first page</button>}>
              {`Some ${nounMany} were removed or changed since this list loaded.`}
            </Empty>
          </div>
        ) : !rows.length ? (
          <div className="ba-panel-body">
            <Empty icon={filtered ? "search_off" : "group"}
              title={filtered ? "No matches" : `No ${nounMany} yet`}
              action={!filtered && workspace.role !== "viewer" && !stopped
                ? <button type="button" className="ba-btn sm" onClick={() => { setAdded(""); setAdding(true); }}><Icon name="person_add" size="sm" /><span>Add {term("customer").toLowerCase()}</span></button> : null}>
              {filtered ? "Try a different search or source." : `${term("customers")} appear when someone calls, books or is added by your team.`}
            </Empty>
          </div>
        ) : (
          <>
            <div className={`ba-table-wrap${list.loading ? " zv-table-busy" : ""}`} tabIndex={0} aria-busy={list.loading || undefined}>
              <table className="ba-table">
                <thead>
                  <tr>
                    <SortHeader label="Name" col="name" sort={sort} onSort={setSort} />
                    <th scope="col">Phone</th><th scope="col">Source</th>
                    <SortHeader label="Added" col="added" sort={sort} fallback={CLIENT_DEFAULT_SORT} onSort={setSort} />
                    <SortHeader label="Last contacted" col="last" sort={sort} onSort={setSort} />
                    <th />
                  </tr>
                </thead>
                <tbody>
                  {rows.map((p) => {
                    const name = personName(p) ?? "Unnamed";
                    return (
                      <tr key={p.id} onClick={() => onOpenPerson(p.id)} tabIndex={0} onKeyDown={(e) => e.key === "Enter" && onOpenPerson(p.id)}>
                        <td>
                          <div className="ba-person">
                            <div className={`ba-avatar sm ${avatarHue(name)}`}>{initials(name)}</div>
                            <div><strong>{name}</strong><small>{p.email ?? ""}</small>{p.tags?.length > 0 && <span className="ba-tags inline">{p.tags.slice(0, 3).map((t) => <Pill key={t} tone="indigo">{t}</Pill>)}</span>}</div>
                          </div>
                        </td>
                        <td>{p.phone ? formatPhone(p.phone) : <span className="ba-muted">No phone</span>}</td>
                        <td><Pill tone="indigo">{sourceLabel(p.source)}</Pill></td>
                        <td>{timeAgoLabel(p.created_at)}</td>
                        <td>{p.last_contacted_at ? timeAgoLabel(p.last_contacted_at) : <span className="ba-muted">Never</span>}</td>
                        <td className="ba-actions" onClick={(e) => e.stopPropagation()}>
                          {p.phone && <a className="ba-btn sm" href={`tel:${p.phone}`} aria-label={`Call ${name}`}><Icon name="call" size="sm" /></a>}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
            <Pager page={list.shownPage} pages={list.pages} total={list.total} hasNext={list.hasNext} busy={list.loading}
              onPage={(n) => (n > list.shownPage ? (list.page > list.shownPage ? list.reload() : list.next()) : list.prev())} noun={noun} nounMany={nounMany} />
          </>
        )}
      </section>
    </>
  );
}

export { LeadsPage } from "./BusinessLeads";
export const CustomersPage = ClientsPage;

/* ------------------------------------------------------------------ */
/* Calendar                                                            */
/* ------------------------------------------------------------------ */

const BLOCK_REASONS = ["Lunch break", "Time off", "Holiday", "Training", "Meeting", "Closed", "Other"];

export function BlockTimeModal({ workspace, staff = [], defaultStaffId = "", defaultDate, onClose, onSaved }) {
  const term = makeTerm(workspace);
  const tz = workspace.timezone;
  const [form, setForm] = useState({
    title: BLOCK_REASONS[0], staffId: defaultStaffId, date: defaultDate, endDate: defaultDate, start: "12:00", end: "13:00", allDay: false, note: "",
  });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (key) => (e) => setForm({ ...form, [key]: e.target.type === "checkbox" ? e.target.checked : e.target.value });

  async function save(event) {
    event.preventDefault();
    if (!form.date) return setError("Choose a date.");
    let start;
    let end;
    if (form.allDay) {
      if (!form.endDate || form.endDate < form.date) return setError("The last day can't be before the first day.");
      start = zonedDateTime(form.date, "00:00", tz);
      end = new Date(zonedDateTime(form.endDate, "23:59", tz).getTime() + 60000);
    } else {
      if (!form.start || !form.end) return setError("Choose a start and end time.");
      start = zonedDateTime(form.date, form.start, tz);
      end = zonedDateTime(form.date, form.end, tz);
      if (end <= start) return setError("The end time must be after the start time.");
    }
    setBusy(true);
    setError("");
    let userId = null;
    try { userId = (await supabase.auth.getUser())?.data?.user?.id ?? null; } catch { /* saved without a name */ }
    const { error: insertError } = await supabase.from("blocked_times").insert({
      business_id: workspace.id, staff_id: form.staffId || null, title: form.title, reason: form.note.trim() || null,
      start_time: start.toISOString(), end_time: end.toISOString(), all_day: form.allDay, created_by: userId,
    });
    setBusy(false);
    if (insertError) return setError(friendly(insertError));
    onSaved("Time blocked. Nobody can book into it.");
  }

  return (
    <Modal
      icon="block"
      title="Block time"
      description={`Times are in ${workspace.name}'s time zone (${formatTimeZone(tz)}). Your AI receptionist won't offer blocked times.${staff.length ? ` Pick a ${term("staff").toLowerCase()} if only they are away.` : ""}`}
      onClose={onClose}
      busy={busy}
    >
      <form className="ba-form-grid ba-modal-body" onSubmit={save}>
        {error && <div className="ba-banner error full">{error}</div>}
        {staff.length > 0 && (
          <Field label="Who is unavailable" full>
            <select value={form.staffId} onChange={set("staffId")}>
              <option value="">Whole business (everyone)</option>
              {staff.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}
            </select>
          </Field>
        )}
        <Field label="What for" full>
          <select value={form.title} onChange={set("title")}>{BLOCK_REASONS.map((r) => <option key={r}>{r}</option>)}</select>
        </Field>
        <label className="ba-check full"><input type="checkbox" checked={form.allDay} onChange={set("allDay")} /><span>Whole day (or several days)</span></label>
        <Field label={form.allDay ? "First day" : "Date"}><input type="date" value={form.date} onChange={set("date")} required /></Field>
        {form.allDay ? (
          <Field label="Last day"><input type="date" value={form.endDate} min={form.date} onChange={set("endDate")} required /></Field>
        ) : (
          <>
            <Field label="From"><input type="time" value={form.start} onChange={set("start")} required /></Field>
            <Field label="Until"><input type="time" value={form.end} onChange={set("end")} required /></Field>
          </>
        )}
        <Field label="Note (optional)" full><input value={form.note} onChange={set("note")} placeholder="For example: dentist conference" /></Field>
        <div className="full ba-form-actions">
          <button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="submit" className="ba-btn primary" disabled={busy}>{busy ? "Saving…" : "Block time"}</button>
        </div>
      </form>
    </Modal>
  );
}

function BlockDetail({ block, who, tz, canEdit = true, onClose, onChanged, onNotice }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function remove() {
    setBusy(true);
    const { error: deleteError } = await changed(supabase.from("blocked_times").delete().eq("id", block.id));
    setBusy(false);
    if (deleteError) return setError(friendly(deleteError));
    onNotice("Block removed. The time is open again.");
    onChanged();
  }
  return (
    <Modal
      icon="event_busy"
      title={`${block.title}${who ? `, ${who}` : ""}`}
      description={block.all_day ? `${formatDay(block.start_time, tz)} to ${formatDay(new Date(new Date(block.end_time).getTime() - 60000), tz)}, all day` : `${formatLongDate(block.start_time, tz)}, ${formatTime(block.start_time, tz)} to ${formatTimeYours(block.end_time, tz)}`}
      onClose={onClose}
      busy={busy}
      footer={canEdit ? <button type="button" className="ba-btn danger-outline" disabled={busy} onClick={remove}>Remove block</button> : null}
    >
      <div className="ba-detail">
        {error && <div className="ba-banner error">{error}</div>}
        <p className="ba-note">{block.reason || (block.resource_id ? "This room, chair or bay is blocked then; bookings that use it are refused." : block.staff_id ? "This person is unavailable then." : "This time is blocked, so nobody can book into it.")}</p>
      </div>
    </Modal>
  );
}

const VIEWS = [["day", "Day"], ["week", "Week"], ["month", "Month"], ["agenda", "Agenda"], ["staff", "Staff"]];
const AGENDA_DAYS = 14;
// Filters by where a booking stands. "Awaiting" = not confirmed yet (scheduled, held or requested).
const STATUS_FILTERS = [["all", "All"], ["awaiting", "Awaiting confirmation"], ["confirmed", "Confirmed"], ["completed", "Completed"], ["cancelled", "Canceled or no show"]];
const awaiting = (x) => x.status === "scheduled" || x.booking_state === "requested" || x.booking_state === "tentative";
const matchesStatus = (x, f) => f === "all" || (f === "awaiting" ? awaiting(x) && x.status !== "cancelled"
  : f === "cancelled" ? ["cancelled", "no_show"].includes(x.status) : x.status === f);

// Compact counts for the period on screen. The extra card follows the industry: expected guests where bookings have
// party sizes (restaurants, hotels), unassigned bookings where work is assigned to a team (field services).
function CalendarSummary({ appts, staff, cfg, term, period, loading }) {
  const live = appts.filter((x) => x.status !== "cancelled" && x.status !== "no_show");
  const cards = [
    ["event", `${term("appointments")} ${period}`, live.length],
    ["check_circle", "Confirmed", appts.filter((x) => x.status === "confirmed").length],
    ["pending", "Awaiting confirmation", appts.filter((x) => awaiting(x) && x.status !== "cancelled").length],
    ["event_busy", "Canceled", appts.filter((x) => x.status === "cancelled" || x.status === "no_show").length],
  ];
  if (cfg.guests) cards.push(["groups", `Expected ${term("customers").toLowerCase()}`, live.reduce((n, x) => n + (x.party_size ?? 0), 0)]);
  else if (cfg.arrived === "On site" && staff.length) cards.push(["person_alert", "Unassigned", live.filter((x) => !x.staff_id).length]);
  // a small grey icon next to each label, no coloured tile (owner approved, 25 Nov 2026)
  return (
    <div className="cal-summary">
      {cards.map(([icon, label, value]) => (
        <div key={label} className="ba-kpi cal-stat">
          <div><span className="crm-kpi-label"><Icon name={icon} size="sm" className="crm-kpi-glyph" />{label}</span><strong>{loading ? "…" : value}</strong></div>
        </div>
      ))}
    </div>
  );
}

// Agenda: bookings in time order, grouped by day.
function AgendaList({ days, appts, people, staffName, tz, term, cfg, onOpen }) {
  const groups = days.map((d) => ({ d, list: appts.filter((x) => { const t = new Date(x.start_time); return t >= d.start && t < d.end; }) })).filter((g) => g.list.length);
  if (!groups.length) return <Empty title={`No ${term("appointments").toLowerCase()} in these ${AGENDA_DAYS} days`}>Use New {term("appointment").toLowerCase()} to add one.</Empty>;
  return (
    <div className="cal-agenda">
      {groups.map(({ d, list }) => (
        <section key={d.dateStr} className="ba-panel cal-agenda-day">
          <h3>{formatLongDate(d.start, tz)}</h3>
          <ul>
            {list.map((x) => {
              const who = personName(people[x.customer_id]);
              const len = x.end_time ? Math.round((new Date(x.end_time) - new Date(x.start_time)) / 60000) : null;
              const state = x.booking_state === "requested" ? ["Requested", "warning"] : x.booking_state === "tentative" ? ["Held", "warning"] : [APPT_LABEL[x.status] ?? x.status, APPT_TONE[x.status]];
              return (
                <li key={x.id}>
                  <button type="button" className="cal-agenda-row" onClick={() => onOpen(x)}>
                    <span className="cal-agenda-time">{formatTime(x.start_time, tz)}{len ? <small>{len} min</small> : null}{yourTime(x.start_time, tz) ? <small>{yourTime(x.start_time, tz)}</small> : null}</span>
                    <span className="cal-agenda-main">
                      <strong>{who ?? x.title}</strong>
                      <small>{[who ? x.title : null, x.appointment_type, x.staff_id ? staffName[x.staff_id] : null, cfg.guests && x.party_size ? `${x.party_size} ${term("customers").toLowerCase()}` : null].filter(Boolean).join(", ")}</small>
                    </span>
                    {["zella", "ai_receptionist"].includes(x.metadata?.source) && <Icon name="smart_toy" size="sm" className="cal-ai" />}
                    <Pill tone={state[1]}>{state[0]}</Pill>
                  </button>
                </li>
              );
            })}
          </ul>
        </section>
      ))}
    </div>
  );
}

// stopped: the failed payment stop is enforced (R12e), so the database refuses members' writes (R12b): booking, blocking
// and moving are hidden here, as the shell's add and book actions are, and the banner says why (UX-3, UX-1). Viewers
// never write (TEN-9): the same roles as the booking panel's (CodeAnt nitpick on #683).
export function CalendarPage({ workspace, industry, stopped = false, refreshKey, onNotice, onOpenPerson }) {
  const tz = workspace.timezone;
  const canEdit = !stopped && WRITE_ROLES.includes(workspace.role);
  const term = makeTerm(workspace);
  const [view, setView] = useState("week");
  const [anchor, setAnchor] = useState(0); // whole days from today
  const [open, setOpen] = useState(null);
  const [openBlock, setOpenBlock] = useState(null);
  const [blocking, setBlocking] = useState(false);
  const [booking, setBooking] = useState(null);
  const [pending, setPending] = useState(null); // a drag that needs "Move anyway?"
  const [moving, setMoving] = useState(false);
  const [who, setWho] = useState("all");
  const [query, setQuery] = useState("");
  const [statusFilter, setStatusFilter] = useState("all");
  const [filtersOpen, setFiltersOpen] = useState(false);
  const cfg = todayConfig(industry);

  const a = useMemo(() => dayInfo(dayRange, tz, anchor), [tz, anchor]);
  const { first, count, month } = useMemo(() => {
    if (view === "day" || view === "staff") return { first: anchor, count: 1, month: a.m };
    if (view === "agenda") return { first: anchor, count: AGENDA_DAYS, month: a.m };
    if (view === "week") return { first: anchor - a.dow, count: 7, month: a.m };
    const monthStart = anchor - (a.d - 1);
    const dow = dayInfo(dayRange, tz, monthStart).dow;
    return { first: monthStart - dow, count: 42, month: a.m };
  }, [view, anchor, a, tz]);
  const days = useMemo(() => Array.from({ length: count }, (_, i) => dayInfo(dayRange, tz, first + i)), [tz, first, count]);
  const rangeStart = days[0].start;
  const rangeEnd = days[count - 1].end;

  const { data, error, loading, reload } = useLoad(async () => {
    const appts = orThrow(await supabase.from("appointments").select("*").eq("business_id", workspace.id)
      .gte("start_time", rangeStart.toISOString()).lt("start_time", rangeEnd.toISOString()).order("start_time"));
    // Blocked time and team are optional until the latest Zella Voice update is applied.
    const blockResult = await supabase.from("blocked_times").select("*").eq("business_id", workspace.id)
      .lt("start_time", rangeEnd.toISOString()).gt("end_time", rangeStart.toISOString()).order("start_time");
    const staffResult = await supabase.from("staff_members").select("*").eq("business_id", workspace.id)
      .eq("is_active", true).order("sort_order").order("name");
    return {
      appts,
      staff: staffResult.error ? [] : staffResult.data ?? [],
      blocks: blockResult.error ? [] : blockResult.data ?? [],
      people: await loadPeople(appts.map((x) => x.customer_id)),
    };
  }, [workspace.id, rangeStart.getTime(), rangeEnd.getTime(), refreshKey]);

  const staff = data?.staff ?? [];
  const staffName = Object.fromEntries(staff.map((m) => [m.id, m.name]));
  const people = data?.people ?? {};
  const q = query.trim().toLowerCase();
  const matchesQuery = (x) => !q || [personName(people[x.customer_id]), people[x.customer_id]?.phone, x.title, x.appointment_type, x.location]
    .some((v) => String(v ?? "").toLowerCase().includes(q));
  const appts = (data?.appts ?? []).filter((x) => (who === "all" || x.staff_id === who) && matchesStatus(x, statusFilter) && matchesQuery(x));
  const blocks = (data?.blocks ?? []).filter((b) => who === "all" || blockCovers(b, who));
  // what the grid actually draws: Month leaves canceled bookings out (BusinessCalendar.jsx MonthGrid)
  const onGrid = view === "month" ? appts.filter((x) => x.status !== "cancelled") : appts;
  const inDay = (list, d) => list.filter((x) => {
    const t = new Date(x.start_time).getTime();
    return t >= d.start.getTime() && t < d.end.getTime();
  });
  const blocksIn = (d, staffId) => blocks.filter((b) =>
    new Date(b.start_time) < d.end && new Date(b.end_time) > d.start && (staffId === undefined || blockCovers(b, staffId || null)));

  // Columns of the hour grid.
  const columns = (() => {
    if (view === "month") return [];
    const todayStart = dayRange(tz, 0).start.getTime();
    if (view === "week") {
      return days.map((d) => ({
        key: d.dateStr, title: formatDay(d.start, tz), dayStart: d.start, today: d.start.getTime() === todayStart,
        staffId: undefined, appts: inDay(appts, d), blocks: blocksIn(d),
      }));
    }
    const d = days[0];
    const today = d.start.getTime() === todayStart;
    const dayAppts = inDay(appts, d);
    if (view === "day" || !staff.length) return [{ key: "all", title: who === "all" ? "Everyone" : staffName[who] ?? "Everyone", dayStart: d.start, today, staffId: undefined, appts: dayAppts, blocks: blocksIn(d) }];
    const shown = who === "all" ? staff : staff.filter((m) => m.id === who);
    if (!shown.length) return [{ key: "all", title: "Everyone", dayStart: d.start, today, staffId: undefined, appts: dayAppts, blocks: blocksIn(d) }];
    const cols = shown.map((m) => ({
      key: m.id, title: m.name, color: m.color, dayStart: d.start, today, staffId: m.id,
      appts: dayAppts.filter((x) => x.staff_id === m.id), blocks: blocksIn(d, m.id),
    }));
    const loose = dayAppts.filter((x) => !x.staff_id || !shown.some((m) => m.id === x.staff_id));
    if (loose.length || who === "all") cols.push({ key: "none", title: "Unassigned", dayStart: d.start, today, staffId: "", appts: loose, blocks: blocksIn(d, "") });
    return cols;
  })();

  // Show the usual working day, and stretch it to fit anything outside it.
  let lo = 7 * 60;
  let hi = 20 * 60;
  columns.forEach((c) => c.appts.forEach((x) => {
    lo = Math.min(lo, minutesInto(x.start_time, c.dayStart));
    hi = Math.max(hi, minutesInto(x.end_time, c.dayStart));
  }));
  const startMin = Math.max(0, Math.floor(lo / 60) * 60);
  const endMin = Math.min(24 * 60, Math.ceil(hi / 60) * 60);

  const shift = (dir) => setAnchor((cur) => {
    if (view === "day" || view === "staff") return cur + dir;
    if (view === "agenda") return cur + dir * AGENDA_DAYS;
    if (view === "week") return cur + dir * 7;
    const info = dayInfo(dayRange, tz, cur);
    const target = new Date(Date.UTC(info.y, info.m - 1 + dir, 1));
    const lastDay = new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth() + 1, 0)).getUTCDate();
    const day = Math.min(info.d, lastDay);
    return cur + (Date.UTC(target.getUTCFullYear(), target.getUTCMonth(), day) - Date.UTC(info.y, info.m - 1, info.d)) / 86400000;
  });

  const title = view === "day" || view === "staff"
    ? formatLongDate(days[0].start, tz)
    : view === "agenda" ? `${formatDay(days[0].start, tz)} to ${formatDay(days[count - 1].start, tz)}`
    : view === "week"
      ? `${formatDay(days[0].start, tz)} to ${formatDay(days[6].start, tz)}`
      : new Date(Date.UTC(a.y, a.m - 1, 1)).toLocaleDateString("en-US", { timeZone: "UTC", month: "long", year: "numeric" });
  const total = appts.filter((x) => x.status !== "cancelled").length;
  const now = new Date();
  const dateOfColumn = (c) => days.find((d) => d.start.getTime() === c.dayStart.getTime())?.dateStr;

  function bookAt(colIndex, minute) {
    const c = columns[colIndex];
    setBooking({ date: dateOfColumn(c), time: clockText(minute), staffId: c.staffId ?? (who === "all" ? "" : who) });
  }

  async function applyMove(move) {
    setMoving(true);
    const { appt, start, end, staffId } = move;
    if (move.message) {
      // "Move anyway" overrides a staff warning, never a block on a room, chair or bay: check again (one may have been
      // added since the warning)
      const again = await supabase.from("blocked_times").select("*").eq("business_id", workspace.id)
        .lt("start_time", end.toISOString()).gt("end_time", start.toISOString());
      const refused = again.error || !again.data ? "Couldn't check for blocked times, so nothing was moved. Try again."
        : resourceRefusal({ blocks: again.data, start, end, resourceIds: appt.resource_ids });
      if (refused) { setMoving(false); setPending(null); onNotice(refused); return; }
    }
    const was = `${formatInstant(appt.start_time, tz, { style: "monthDay" })}, ${formatTime(appt.start_time, tz)}`;
    const note = `Rescheduled from ${was}.`;
    const { error: updateError } = await changed(supabase.from("appointments").update({
      start_time: start.toISOString(),
      end_time: end.toISOString(),
      status: "scheduled",
      checked_in_at: null,
      ...(staffId !== (appt.staff_id ?? "") ? { staff_id: staffId || null } : {}),
      description: appt.description ? `${appt.description}\n${note}` : note,
      updated_at: new Date().toISOString(),
    }).eq("id", appt.id));
    setMoving(false);
    setPending(null);
    if (updateError) { onNotice(friendly(updateError)); return; }
    const p = personName(people[appt.customer_id]);
    onNotice(`${appt.title} moved to ${formatDay(start, tz)}, ${formatTimeYours(start, tz)}${p ? ` for ${p}` : ""}.`);
    reload();
  }

  async function dropAppt(appt, colIndex, top) {
    const c = columns[colIndex];
    const start = zonedDateTime(dateOfColumn(c), clockText(top), tz);
    const end = new Date(start.getTime() + (new Date(appt.end_time) - new Date(appt.start_time)));
    const staffId = view === "staff" ? c.staffId ?? "" : appt.staff_id ?? "";
    const blockResult = await supabase.from("blocked_times").select("*").eq("business_id", workspace.id)
      .lt("start_time", end.toISOString()).gt("end_time", start.toISOString());
    // couldn't check: nothing is moved (a failed check is never "no conflicts")
    if (blockResult.error || !blockResult.data) { onNotice("Couldn't check for blocked times, so nothing was moved. Try again."); return; }
    const refused = resourceRefusal({ blocks: blockResult.data, start, end, resourceIds: appt.resource_ids });
    if (refused) { onNotice(refused); return; }   // no "Move anyway": the database would refuse it
    const message = findConflict({ staff, blocks: blockResult.data, start, end, staffId, timeZone: tz, resourceIds: appt.resource_ids });
    const move = { appt, start, end, staffId, message };
    if (message) setPending(move); else applyMove(move);
  }

  const showWhosIn = view !== "month" && staff.length > 0 && data
    && days.some((d) => d.start.getTime() === dayRange(tz, 0).start.getTime());

  return (
    <>
      <PageHead crumb="Schedule / Calendar" title="Calendar" sub={`${title}, ${formatTimeZone(tz)}`}>
        <div className="ba-segment" role="group" aria-label="Calendar view">
          {VIEWS.filter(([id]) => id !== "staff" || staff.length > 0).map(([id, label]) => (
            <button key={id} type="button" className={view === id ? "active" : ""} aria-pressed={view === id} onClick={() => setView(id)}>{id === "staff" ? term("staff_plural") : label}</button>
          ))}
        </div>
        <div className="ba-segment">
          <button type="button" onClick={() => shift(-1)} aria-label="Previous"><Icon name="chevron_left" size="sm" /></button>
          <button type="button" className={anchor === 0 ? "active" : ""} onClick={() => setAnchor(0)}>Today</button>
          <button type="button" onClick={() => shift(1)} aria-label="Next"><Icon name="chevron_right" size="sm" /></button>
        </div>
        <label className="td-date">
          <Icon name="calendar_month" size="sm" />
          <input type="date" value={a.dateStr} aria-label="Go to date" onChange={(e) => {
            if (!e.target.value) return;
            const [y, m, d] = e.target.value.split("-").map(Number);
            const t = dayInfo(dayRange, tz, 0);
            setAnchor(Math.round((Date.UTC(y, m - 1, d) - Date.UTC(t.y, t.m - 1, t.d)) / 86400000));
          }} />
        </label>
      </PageHead>

      <div className="cal-toolbar">
        <label className="ba-search cal-search">
          <Icon name="search" size="sm" />
          <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder={`Search ${term("appointments").toLowerCase()}`} aria-label={`Search ${term("appointments").toLowerCase()}`} />
        </label>
        <button type="button" className={`ba-btn ${filtersOpen ? "active" : ""}`} aria-expanded={filtersOpen} onClick={() => setFiltersOpen(!filtersOpen)}>
          <Icon name="filter_list" size="sm" />Filter{(statusFilter !== "all" ? 1 : 0) + (who !== "all" ? 1 : 0) ? ` (${(statusFilter !== "all" ? 1 : 0) + (who !== "all" ? 1 : 0)})` : ""}
        </button>
        <span className="cal-grow" />
        {canEdit && <button type="button" className="ba-btn" onClick={() => setBlocking(true)}><Icon name="block" size="sm" /><span>Block time</span></button>}
        {canEdit && <button type="button" className="ba-btn primary" onClick={() => setBooking({ date: a.dateStr, time: "09:00", staffId: who === "all" ? "" : who })}><Icon name="add" size="sm" /><span>New {term("appointment").toLowerCase()}</span></button>}
      </div>
      {filtersOpen && (
        <div className="cal-filters" role="group" aria-label="Filters">
          <div className="td-tabs">
            {STATUS_FILTERS.map(([id, label]) => (
              <button key={id} type="button" className={statusFilter === id ? "active" : ""} aria-pressed={statusFilter === id} onClick={() => setStatusFilter(id)}>{label}</button>
            ))}
          </div>
          {staff.length > 0 && (
            <ChipSelect label={term("staff")} value={who} onChange={setWho} lead={<Icon name="badge" size="sm" />}
              options={[["all", "Everyone"], ...staff.map((m) => [m.id, m.name])]} />
          )}
          {(statusFilter !== "all" || who !== "all") && <button type="button" className="ba-link" onClick={() => { setStatusFilter("all"); setWho("all"); }}>Clear filters</button>}
        </div>
      )}

      <CalendarSummary appts={data?.appts ?? []} staff={staff} cfg={cfg} term={term} period={view === "day" || view === "staff" ? (anchor === 0 ? "today" : "this day") : view === "week" ? "this week" : view === "month" ? "this month" : `next ${AGENDA_DAYS} days`} loading={loading && !data} />

      <Notice error={error} onRetry={reload} />
      {showWhosIn && (
        <div className="ba-whos-in" aria-label="Who is available right now">
          {staff.map((m) => {
            const st = availabilityAt(m, data.blocks, now, tz);
            return (
              <span key={m.id} className={`ba-who ${st.state}`} title={st.label}>
                <i style={{ background: m.color }} />
                <strong>{m.name}</strong>
                <small>{st.label}</small>
              </span>
            );
          })}
        </div>
      )}

      {view === "agenda" ? (
        <AgendaList days={days} appts={appts} people={people} staffName={staffName} tz={tz} term={term} cfg={cfg} onOpen={setOpen} />
      ) : view === "month" ? (
        <MonthGrid
          tz={tz}
          people={people}
          cells={days.map((d) => ({
            key: d.dateStr, offset: d.offset, d: d.d, inMonth: d.m === month,
            today: d.offset === 0, appts: inDay(appts, d), blocks: blocksIn(d),
          }))}
          onPickDay={(offset) => { setAnchor(offset); setView("day"); }}
          onOpen={setOpen}
        />
      ) : (
        <TimeGrid
          columns={columns} tz={tz} startMin={startMin} endMin={endMin} people={people} staffName={staffName}
          now={now} term={canEdit ? term("appointment") : null} showStaff={view !== "staff"} guestWord={cfg.guests ? term("customers").toLowerCase() : null}
          onOpen={setOpen} onOpenBlock={setOpenBlock} onBook={canEdit ? bookAt : undefined} onMove={canEdit ? dropAppt : undefined}
        />
      )}
      {!loading && !error && data && !onGrid.length && !blocks.length && view !== "agenda" && (
        <Empty icon="event" title={`No ${term("appointments").toLowerCase()} here`}
          action={canEdit && <button type="button" className="ba-btn sm" onClick={() => { setStatusFilter("all"); setQuery(""); setBooking({ date: a.dateStr, time: "09:00", staffId: who === "all" ? "" : who }); }}><Icon name="add" size="sm" /><span>New {term("appointment").toLowerCase()}</span></button>}>
          {!canEdit ? (stopped ? PAYMENT_STOP_READ_ONLY : `Your role can view ${term("appointments").toLowerCase()} but not change them.`)
            : view === "month"
            ? "Choose a day to see its times and book one, or let your AI receptionist fill the calendar."
            : "Click an empty time to book one, or let your AI receptionist fill the calendar."}
        </Empty>
      )}

      {open && (
        <BookingPanel
          workspace={workspace} industry={industry} stopped={stopped} appt={open} person={people[open.customer_id]} staff={staff} blocks={data?.blocks ?? []} tz={tz} term={term}
          onClose={() => setOpen(null)}
          onChanged={() => { setOpen(null); reload(); }}
          onNotice={onNotice}
          onOpenPerson={(id) => { setOpen(null); onOpenPerson(id); }}
        />
      )}
      {openBlock && (
        <BlockDetail block={openBlock} canEdit={canEdit} who={openBlock.staff_id ? staffName[openBlock.staff_id] : openBlock.resource_id ? "A room, chair or bay" : "Whole business"} tz={tz} onClose={() => setOpenBlock(null)} onChanged={() => { setOpenBlock(null); reload(); }} onNotice={onNotice} />
      )}
      {blocking && (
        <BlockTimeModal
          workspace={workspace} staff={staff} defaultStaffId={who === "all" ? "" : who} defaultDate={a.dateStr}
          onClose={() => setBlocking(false)}
          onSaved={(message) => { setBlocking(false); onNotice(message); reload(); }}
        />
      )}
      {booking && (
        <BookAppointmentModal
          workspace={workspace} term={term} initial={booking}
          onClose={() => setBooking(null)}
          onSaved={(message) => { setBooking(null); onNotice(message); reload(); }}
        />
      )}
      {pending && (
        <Modal
          icon="warning"
          tone="warning"
          title="Move anyway?"
          description={pending.message}
          onClose={() => setPending(null)}
          busy={moving}
          footer={
            <>
              <button type="button" className="ba-btn" onClick={() => setPending(null)} disabled={moving}>Keep it where it was</button>
              <button type="button" className="ba-btn primary" onClick={() => applyMove(pending)} disabled={moving}>{moving ? "Moving…" : "Move anyway"}</button>
            </>
          }
        >
          <p className="ba-note">{pending.appt.title} would move to {formatDay(pending.start, tz)}, {formatTimeYours(pending.start, tz)}.</p>
        </Modal>
      )}
    </>
  );
}

/* ------------------------------------------------------------------ */
/* Calls                                                               */
/* ------------------------------------------------------------------ */

export { CallsPage } from "./BusinessCalls";

/* ------------------------------------------------------------------ */
/* Messages                                                            */
/* ------------------------------------------------------------------ */

const CHANNEL_ICON = { sms: "sms", email: "mail", whatsapp: "chat", chat: "chat", voice: "call", phone: "call" };

export function MessagesPage({ workspace, refreshKey, onOpenPerson }) {
  const [filter, setFilter] = useState("all");
  const { data, error, loading, reload } = useLoad(async () => {
    const rows = orThrow(await supabase
      .from("conversations")
      .select("id, subject, channel, status, last_message_at, customer_id, ai_handled")
      .eq("business_id", workspace.id)
      .order("last_message_at", { ascending: false, nullsFirst: false })
      .limit(200));
    return { rows, people: await loadPeople(rows.map((r) => r.customer_id)) };
  }, [workspace.id, refreshKey]);

  const channels = [...new Set((data?.rows ?? []).map((r) => r.channel).filter(Boolean))];
  const rows = (data?.rows ?? []).filter((r) => filter === "all" || r.channel === filter);
  return (
    <>
      <PageHead crumb="Messages / Messages" title="Messages" sub="Conversations by text and email. Your AI receptionist answers the routine ones.">
        {channels.length > 1 && (
          <Segment label="Channel" value={filter} onChange={setFilter} options={[["all", "All"], ...channels.map((c) => [c, humanize(c)])]} />
        )}
      </PageHead>
      <Notice error={error} onRetry={reload} />
      <section className="ba-panel">
        {loading && !data ? <div className="ba-panel-body"><ZellaLoader /></div> : error && !data ? null : !rows.length ? (
          <div className="ba-panel-body"><Empty title="No conversations yet">Texts and emails from your {makeTerm(workspace)("customers").toLowerCase()} will appear here.</Empty></div>
        ) : (
          <ul className="ba-threads ba-message-threads">
            {rows.map((r) => {
              const name = personName(data.people[r.customer_id]) ?? "Unknown contact";
              return (
                <li key={r.id}>
                  <span className="ba-thread-icon"><Icon name={CHANNEL_ICON[r.channel] ?? "forum"} size="sm" /></span>
                  <div>
                    {r.customer_id ? <button type="button" className="ba-namebtn strong" onClick={() => onOpenPerson(r.customer_id)}>{name}</button> : <strong>{name}</strong>}
                    <small>{r.subject || (r.channel ? `${humanize(r.channel)} conversation` : "Conversation")}</small>
                  </div>
                  <div className="ba-thread-meta">
                    {r.ai_handled && <Pill tone="indigo">AI</Pill>}
                    <Pill tone={r.status === "open" ? "warning" : r.status === "pending" ? "info" : ""}>{humanize(r.status)}</Pill>
                    <span>{r.last_message_at ? timeAgoLabel(r.last_message_at) : <span className="ba-muted">Time not recorded</span>}</span>
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </section>
    </>
  );
}

/* ------------------------------------------------------------------ */
/* AI Receptionist and automations                                     */
/* ------------------------------------------------------------------ */

export function ReceptionistPage({ workspace, paymentStop = null, onNotice, onReload }) {
  const tz = workspace.timezone;
  const agent = receptionistState(workspace, paymentStop);
  const stopped = useStopped();   // the failed payment stop: drafts, publishing and rollback can't be saved (R12b; CodeAnt on #888)
  const { data, error, loading, reload } = useLoad(async () => {
    const week = dayRange(tz, -6).start.toISOString();
    const [agents, calls] = await Promise.all([
      supabase.from("ai_agents").select("id, name, status, description, channels, is_default").eq("business_id", workspace.id).order("is_default", { ascending: false }),
      supabase.from("calls_view").select("id, status, ai_handled, duration_seconds").eq("business_id", workspace.id).gte("created_at", week).limit(1000),
    ]);
    return { agents: orThrow(agents), calls: orThrow(calls) };
  }, [workspace.id]);

  const calls = data?.calls ?? [];
  const aiCalls = calls.filter((c) => c.ai_handled);
  const missed = calls.filter((c) => c.status === "missed").length;
  const primary = data?.agents?.[0];
  const checks = [
    ["AI receptionist created", Boolean(workspace.receptionist), "Zella Voice sets this up for you."],
    ["Phone line connected", workspace.phone_connected, "Zella Voice connects your number before going live."],
    ["AI receptionist connected", workspace.voice_connected, "The Zella Voice team connects your AI receptionist to your number."],
    ["AI receptionist switched on", workspace.receptionist?.status === "active", "It starts answering once everything above is done."],
  ];

  return (
    <>
      <PageHead crumb={`${receptionistName(workspace)} and growth / Voice and setup`} title={workspace.receptionist?.name ?? "AI receptionist"} sub="Answers your calls, books appointments and adds new people to your CRM.">
        <Pill tone={agent.tone} dot={agent.live} pulse={agent.live}>{agent.label}</Pill>
      </PageHead>
      <Notice error={error} onRetry={reload} />
      <ActivationCard workspace={workspace} onNotice={onNotice ?? (() => {})} onReload={onReload} />
      <div className="ba-grid-2">
        <section className="ba-panel">
          <div className="ba-panel-head"><div className="ba-panel-title"><div><h2>Setup status</h2><p>What has to be in place before calls are answered.</p></div></div></div>
          <ul className="ba-checks">
            {checks.map(([label, done, hint]) => (
              <li key={label} className={done ? "done" : ""}>
                <span><Icon name={done ? "check_circle" : "radio_button_unchecked"} size="sm" /></span>
                <div><strong>{label}</strong>{!done && <small>{hint}</small>}</div>
              </li>
            ))}
          </ul>
        </section>
        <section className="ba-panel">
          <div className="ba-panel-head"><div className="ba-panel-title"><div><h2>Last 7 days</h2><p>From your recorded calls.</p></div></div></div>
          <dl className="ba-stats">
            <div><dt>Calls</dt><dd>{calls.length}</dd></div>
            <div><dt>Handled by AI</dt><dd>{aiCalls.length}</dd></div>
            <div><dt>Missed</dt><dd>{missed}</dd></div>
            <div><dt>Avg length</dt><dd>{!data ? (loading ? "…" : "Not available") : aiCalls.length ? clock(Math.round(aiCalls.reduce((s, c) => s + (c.duration_seconds ?? 0), 0) / aiCalls.length)) : calls.length ? "No AI calls yet" : "No calls yet"}</dd></div>
          </dl>
          {primary?.description && <p className="ba-note pad">{primary.description}</p>}
          {primary?.channels?.length > 0 && (
            <p className="ba-note pad">Works on: {primary.channels.map(humanize).join(", ")}</p>
          )}
        </section>
      </div>
      {stopped ? <p className="ba-muted">{PAYMENT_STOP_READ_ONLY}</p> : <ReceptionistEditor workspace={workspace} agent={primary} onNotice={onNotice} />}
    </>
  );
}

export { AutomationsPage } from "./BusinessControls";

/* ------------------------------------------------------------------ */
/* Team and settings                                                   */
/* ------------------------------------------------------------------ */
