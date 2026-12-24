import { useEffect, useMemo, useState } from "react";
import { ChipSelect } from "./ui/ChipSelect.jsx";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill, avatarHue, initials, personName } from "./BusinessUI";
import { formatDay, formatTime, timeAgo, timeAgoLabel, todayInput, zonedDateTime } from "./businessTime";
import { makeTerm } from "./businessWorkspace";
import { Empty, Notice, PAGE_SIZE, PageHead, Pager, Segment, clock, explain, useLoad, callResult, isAnswered } from "./BusinessShared";
import { useServerPages, useSettled } from "./crm/paging";
import { formatPhone } from "./lib/format";
import { ZellaLoader } from "./ui/ZellaLoader.jsx";
import { BulkBar, ColumnsMenu, SelectAll, SelectBox, SortHeader } from "./ui/table/TableKit.jsx";
import { bulkSummary, withUnchanged, loadPrefs, savePrefs, toggleAll, toggleColumn, toggleRow, visibleColumns } from "./ui/table/tableView.js";
import { useStopped } from "./paymentStopContext";
import { PAYMENT_STOP_READ_ONLY } from "./paymentStop";
import { canAssignWork, mayWorkOn } from "./crm/assignee";
import { taskTitle } from "./crm/taskTitle";

/* The lead pipeline: a board by status, or a list, with who owns each lead and
   when the next follow-up is due. Details open in a panel so this page stays calm. */

const when = (value, tz) => (value ? `${formatDay(value, tz)}, ${formatTime(value, tz)}` : "Not planned");
const PRIORITY_TONE = { urgent: "danger", high: "warning", normal: "" };
const PRIORITY_LABEL = { urgent: "Urgent", high: "High", normal: "Normal" };

// The five statuses people think in. The database keeps a few finer ones.
export const COLUMNS = [
  { key: "new", label: "New", stages: ["new"], set: "new" },
  { key: "contacted", label: "Contacted", stages: ["contacted"], set: "contacted" },
  { key: "qualified", label: "Qualified", stages: ["qualified", "quote_sent"], set: "qualified" },
  { key: "converted", label: "Converted", stages: ["won"], set: "won" },
  { key: "lost", label: "Lost", stages: ["lost", "unqualified"], set: "lost" },
];
const CLOSED = ["won", "lost", "unqualified"];

export const SOURCE_GROUPS = [
  ["ai_call", "AI call"], ["website", "Website"], ["referral", "Referral"], ["manual", "Manual entry"],
];
export function sourceGroup(source) {
  const s = (source ?? "").toLowerCase();
  if (/call|phone|voice|ai|receptionist/.test(s)) return "ai_call";
  if (/web|form|site|online|chat/.test(s)) return "website";
  if (/refer/.test(s)) return "referral";
  return "manual";
}
const sourceName = (source) => SOURCE_GROUPS.find(([k]) => k === sourceGroup(source))[1];

// A lead is anyone with a lead status, plus recent people who were never given one. The same rules decide the list,
// its filters, its sort and its counts on the server (zella_leads_page_sorted, sql/zella_crm_sorted_pages.sql).
export function leadStage(p) {
  if (p.lead_stage) return p.lead_stage;
  return p.last_contacted_at ? "contacted" : "new";
}
// newest of each pipeline column shown on the board; the column's header always shows its full count
const BOARD_SIZE = 40;
export function isOverdue(p, now = Date.now()) {
  const stage = leadStage(p);
  if (CLOSED.includes(stage)) return false;
  if (p.next_follow_up_at && new Date(p.next_follow_up_at).getTime() < now) return true;
  return stage === "new" && p.contact_deadline_at && new Date(p.contact_deadline_at).getTime() < now;
}

export function useRoster(workspace) {
  const { data } = useLoad(async () => {
    const res = await supabase.rpc("zella_team_roster", { p_business_id: workspace.id });
    return res.error || !Array.isArray(res.data) ? [] : res.data;
  }, [workspace.id]);
  const list = data ?? [];
  return { list, nameOf: Object.fromEntries(list.map((m) => [m.user_id, m.name])) };
}

export function Assignee({ id, nameOf }) {
  if (!id) return <span className="ba-muted">Unassigned</span>;
  const name = nameOf[id] ?? "Team member";
  return <span className="ba-assignee"><span className="ba-avatar xs" aria-hidden="true">{initials(name)}</span>{name}</span>;
}

/* ------------------------------------------------------------------ */

function LeadCard({ p, tz, nameOf, onOpen }) {
  const name = personName(p) ?? "Unnamed";
  const over = isOverdue(p);
  return (
    <button type="button" className={`ba-lead ${over ? "overdue" : ""}`} onClick={() => onOpen(p.id)}>
      <span className="ba-lead-top">
        <span className="ba-lead-who"><span className={`ba-avatar sm ${avatarHue(name)}`} aria-hidden="true">{initials(name)}</span><strong>{name}</strong></span>
        {p.priority && p.priority !== "normal" && <Pill tone={PRIORITY_TONE[p.priority]}>{PRIORITY_LABEL[p.priority]}</Pill>}
      </span>
      <small>{sourceName(p.source)}, {p.last_contacted_at ? `contacted ${timeAgo(p.last_contacted_at)}` : "not contacted"}</small>
      <span className="ba-lead-foot">
        {over
          ? <span className="ba-flag danger"><Icon name="schedule" size="sm" />Overdue</span>
          : p.next_follow_up_at ? <span className="ba-muted"><Icon name="event" size="sm" />{formatDay(p.next_follow_up_at, tz)}</span> : <span className="ba-muted">Not planned</span>}
        <Assignee id={p.assigned_to} nameOf={nameOf} />
      </span>
    </button>
  );
}

// The list view's columns: the lead's name is always shown; a person can show or hide the rest (Columns menu), and
// "Added" and "Priority" start hidden. Kept per person, per business, in their own browser (tableView.js).
export const LEAD_COLUMNS = [
  { key: "lead", label: "Lead", locked: true, sort: "name" },
  { key: "stage", label: "Stage" },
  { key: "source", label: "Source", wide: true },
  { key: "owner", label: "Owner", wide: true },
  { key: "last", label: "Last contact", wide: true, sort: "last" },
  { key: "next", label: "Next follow up", wide: true, sort: "next" },
  { key: "added", label: "Added", wide: true, hidden: true, sort: "added" },
  { key: "priority", label: "Priority", wide: true, hidden: true },
];
// The order before any header click (newest first), so Added reads as sorted for screen readers.
const LEAD_DEFAULT_SORT = { key: "added", dir: "desc" };
// On a phone the date columns are folded under the name, so their sorts are offered in a Sort by picker instead.
export const LEAD_SORT_CHOICES = [["added:desc", "Newest first"], ["added:asc", "Oldest first"], ["name:asc", "Name A to Z"], ["name:desc", "Name Z to A"], ["last:desc", "Last contact, latest first"], ["last:asc", "Last contact, earliest first"], ["next:asc", "Next follow up, soonest first"], ["next:desc", "Next follow up, latest first"]];
// The table's order in words, read by screen readers from its caption even when the sorted column is hidden.
export function leadSortCaption({ key, dir }) {
  const label = key === "name" ? "name" : (LEAD_COLUMNS.find((c) => c.sort === key)?.label ?? "Added").toLowerCase();
  return `Leads, sorted by ${label}, ${key === "name" ? (dir === "asc" ? "A to Z" : "Z to A") : dir === "asc" ? "earliest first" : "latest first"}`;
}
// Stages a group of leads can move to at once; Lost asks for a reason, so it stays one lead at a time.
const BULK_STAGES = [["new", "New"], ["contacted", "Contacted"], ["qualified", "Qualified"], ["won", "Converted"]];
const browserStore = () => { try { return window.localStorage; } catch { return null; } };

/**
 * Show server-filtered leads as a paged list or the newest leads in each pipeline column.
 * Search settles before querying; a selected lead remains open when it leaves the page.
 * Failed refreshes retain the last results with a retry notice.
 */
// embedded: inside Clients and Leads (clients/ClientsHub.jsx), which has the title and the search; List and Board are the hub's own there
export function LeadsPage({ workspace, query, refreshKey, onNotice, onOpenPerson, embedded = false }) {
  const tz = workspace.timezone;
  const [view, setView] = useState("list");   // the table first, like the big CRMs; the board is one click away
  const [filter, setFilter] = useState("all");
  const [source, setSource] = useState("all");
  const [assignee, setAssignee] = useState("all");
  const [opened, setOpened] = useState(null);   // the lead whose panel is open (kept if it leaves the page)
  const prefsKey = `${workspace.id}:leads`;
  const [prefs, setPrefs] = useState(() => loadPrefs(browserStore(), prefsKey));
  const updatePrefs = (next) => { setPrefs(next); savePrefs(browserStore(), prefsKey, next); };
  const shownCols = useMemo(() => visibleColumns(LEAD_COLUMNS, prefs.columns), [prefs.columns]);
  const showCol = (key) => shownCols.some((c) => c.key === key);
  const [selected, setSelected] = useState(() => new Set());
  const [bulkBusy, setBulkBusy] = useState(false);
  const stopped = useStopped();   // the failed payment stop: no selection or bulk change (R12b; CodeAnt on #888)
  const canEdit = workspace.role !== "viewer" && !stopped;
  const roster = useRoster(workspace);

  // B3-03: filtered, counted and paged by the server across every lead this person may see. The board shows the
  // newest of each column; the list pages through all of them.
  const search = useSettled((query ?? "").trim());
  // A header click sorts on the server, across every lead that matches (null: the default, newest first).
  const [sort, setSort] = useState(null);
  const list = useServerPages("zella_leads_page_sorted", {
    p_business_id: workspace.id, p_filter: filter, p_source: source, p_assignee: assignee, p_query: search || null, p_view: view,
    p_sort: sort?.key ?? "added", p_dir: sort?.dir ?? "desc",
  }, view === "pipeline" ? BOARD_SIZE : PAGE_SIZE);
  const { reload } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  const leads = list.rows;
  const data = list.data;
  const error = list.error;
  const overdueCount = Number(data?.overdue_total) || 0;
  const columnCount = (key) => Number(data?.columns?.[key]) || 0;
  const openId = opened?.id ?? null;
  // while a bulk action runs no lead opens, so the panel's own actions can't race it
  const setOpenId = (id) => { if (id && bulkBusy) return; setOpened(id ? leads.find((p) => p.id === id) ?? null : null); };
  const changed = () => reload();
  // a selection belongs to the rows on screen: a new page, filter or view starts it again
  const pageIds = leads.map((p) => p.id).join(",");
  useEffect(() => { setSelected(new Set()); }, [pageIds, view]);
  // and a new page, filter, search or sort clears it at once, while the old rows may still be on screen, so a bulk action
  // can never reach rows of the page being left
  // the raw search, not the settled one, so typing clears the selection before the new results arrive
  const selectionKey = [view, filter, source, assignee, (query ?? "").trim(), sort?.key, sort?.dir, list.page].join("|");
  useEffect(() => { setSelected(new Set()); }, [selectionKey]);
  // Acts on each selected lead through the same server functions as the lead panel (the server checks every one),
  // then says exactly how many changed (bulkSummary): never a success it didn't confirm.
  // unchanged(lead): true when the lead already has the value; it is not sent, and the notice says how many
  async function bulk(done, call, unchanged = null, unchangedText = "") {
    const same = unchanged ? [...selected].filter((id) => unchanged(leads.find((p) => p.id === id))) : [];
    const ids = [...selected].filter((id) => !same.includes(id));
    setBulkBusy(true);
    const results = await Promise.allSettled(ids.map((id) => call(id)));
    const ok = results.filter((r) => r.status === "fulfilled" && !r.value?.error).length;
    setBulkBusy(false);
    onNotice?.(withUnchanged(ids.length ? bulkSummary(done, ids.length, ok, ids.length - ok) : null, same.length, unchangedText));
    setSelected(new Set());
    reload();
  }
  const term = makeTerm(workspace);
  const filtered = Boolean(search) || filter !== "all" || source !== "all" || assignee !== "all";
  // Number cards: the server's own counts for this list (zella_leads_page_sorted), never made up.
  const cards = data ? [
    { icon: "person_add", tone: "info", label: "New", value: columnCount("new"), note: "Still in the New stage" },
    { icon: "forum", tone: "warning", label: "In progress", value: columnCount("contacted") + columnCount("qualified"), note: "Contacted or qualified" },
    { icon: "schedule", tone: "danger", label: "Overdue", value: overdueCount, note: filtered ? "Across all leads" : overdueCount ? "Follow up now" : "Nothing late" },
    { icon: "how_to_reg", tone: "success", label: "Converted", value: columnCount("converted"), note: `Now ${term("customers").toLowerCase()}` },
  ] : [];

  return (
    <>
{!embedded && <PageHead crumb="Customers / Leads" title="Leads"
        sub={overdueCount ? `${overdueCount} ${overdueCount === 1 ? "lead is" : "leads are"} overdue for a follow up.` : "Everyone who reached out, by where they are and who is following up."}>
        <span className="ba-lead-head"><Segment label="Lead view" value={view} onChange={setView} options={[["list", "List"], ["pipeline", "Board"]]} /></span>
      </PageHead>}

      {cards.length > 0 && (
        <div className="td-kpis ba-lead-kpis">
          {cards.map((c) => (
            <div key={c.label} className="ba-kpi td-kpi">
              <span className={`td-kpi-icon tone-${c.tone}`}><Icon name={c.icon} /></span>
              <div className="td-kpi-body">
                <span className="td-kpi-label">{c.label}</span>
                <div className="td-kpi-row"><span className="ba-kpi-value">{c.value.toLocaleString()}</span><span className="td-trend">{c.note}</span></div>
              </div>
            </div>
          ))}
        </div>
      )}

      <Notice error={list.status === "stale" ? `${error} Showing the last list loaded.` : error} onRetry={reload} />
      <div className="ba-toolbar ba-lead-tools">
        <Segment label="Lead filter" value={filter} onChange={setFilter}
          options={[["all", "All"], ["follow", "Needs follow up"], ["overdue", `Overdue${overdueCount ? ` (${overdueCount})` : ""}`], ["mine", "Mine"]]} />
        <ChipSelect label="Source" value={source} onChange={setSource} lead={<Icon name="hub" size="sm" />}
          options={[["all", "All sources"], ...SOURCE_GROUPS]} />
        {view === "list" && (
          <span className="ba-lead-sortpick">
            <ChipSelect label="Sort by" value={`${(sort ?? LEAD_DEFAULT_SORT).key}:${(sort ?? LEAD_DEFAULT_SORT).dir}`} lead={<Icon name="sort" size="sm" />}
              onChange={(v) => { const [key, dir] = v.split(":"); setSort(key === "added" && dir === "desc" ? null : { key, dir }); }}
              options={LEAD_SORT_CHOICES} />
          </span>
        )}
        {view === "list" && (
          <ColumnsMenu columns={LEAD_COLUMNS} shown={shownCols}
            onToggle={(key) => {
              const next = toggleColumn(LEAD_COLUMNS, prefs.columns, key);
              if (sort && !visibleColumns(LEAD_COLUMNS, next).some((c) => c.sort === sort.key)) setSort(null);
              updatePrefs({ ...prefs, columns: next });
            }}
            onReset={() => { if (sort && !visibleColumns(LEAD_COLUMNS, null).some((c) => c.sort === sort.key)) setSort(null); updatePrefs({ ...prefs, columns: null }); }} />
        )}
        {roster.list.length > 0 && (
          <ChipSelect label="Assigned to" value={assignee} onChange={setAssignee} lead={<Icon name="person" size="sm" />}
            options={[["all", "Anyone"], ["none", "Unassigned"], ...roster.list.map((m) => [m.user_id, m.name])]} />
        )}
      </div>

      {list.status === "loading" || (list.loading && !data) ? <ZellaLoader /> : list.status === "failed" ? null : !leads.length && list.page > 0 ? (
        <Empty icon="person_add" title="Nothing more on this page"
          action={<button type="button" className="ba-btn sm" onClick={list.first}>Back to the first page</button>}>
          Some leads were moved or removed since this list loaded.
        </Empty>
      ) : !leads.length ? (
        <Empty icon={filtered ? "search_off" : "person_add"} title={filtered ? "No matches" : "No leads yet"}>
          {filtered ? "Try a different search, or clear the filters." : "New leads from calls, your website and the team will appear here."}
        </Empty>
      ) : view === "pipeline" ? (
        <div className="ba-board" role="list">
          {COLUMNS.map((col) => {
            const items = leads.filter((p) => col.stages.includes(leadStage(p)));
            const count = columnCount(col.key);
            return (
              <section key={col.key} className="ba-board-col" role="listitem" aria-label={`${col.label}, ${count}`}>
                <header><strong>{col.label}</strong><span>{count}</span></header>
                <div className="ba-board-list">
                  {items.map((p) => <LeadCard key={p.id} p={p} tz={tz} nameOf={roster.nameOf} onOpen={setOpenId} />)}
                  {count > items.length && <p className="ba-muted">+{count - items.length} more. Switch to the list, or use a filter or search.</p>}
                  {!items.length && <p className="ba-muted ba-board-empty">{filtered ? "None match" : "No leads here yet"}</p>}
                </div>
              </section>
            );
          })}
        </div>
      ) : (
        <section className="ba-panel ba-lead-panel">
          <div className={`ba-table-wrap${list.loading ? " zv-table-busy" : ""}`} tabIndex={0} aria-busy={list.loading || undefined}>
            <table className="ba-table ba-lead-table">
              <caption className="zv-visually-hidden">{leadSortCaption(sort ?? LEAD_DEFAULT_SORT)}</caption>
              <thead><tr>
                {canEdit && <th className="zv-col-select"><SelectAll disabled={bulkBusy} selected={selected} ids={leads.map((p) => p.id)} noun="leads" onToggleAll={() => setSelected(toggleAll(selected, leads.map((p) => p.id)))} /></th>}
                {shownCols.map((c) => (c.sort && view === "list"
                  ? <SortHeader key={c.key} label={c.label} col={c.sort} sort={sort} fallback={LEAD_DEFAULT_SORT} onSort={setSort} className={c.wide ? "ba-wide" : undefined} />
                  : <th key={c.key} scope="col" className={c.wide ? "ba-wide" : undefined}>{c.label}</th>))}
                <th className="col-actions"><span className="zv-visually-hidden">Actions</span></th>
              </tr></thead>
              <tbody>
                {leads.map((p) => {
                  const name = personName(p) ?? "Unnamed";
                  const stage = leadStage(p);
                  const col = COLUMNS.find((c) => c.stages.includes(stage)) ?? COLUMNS[0];
                  // the person's own phone or mail app, and only where they have not opted out (NN-8)
                  const canCall = Boolean(p.phone) && !p.do_not_contact && !p.do_not_call;
                  const canEmail = Boolean(p.email) && !p.do_not_contact && !p.do_not_email;
                  return (
                    <tr key={p.id} onClick={() => setOpenId(p.id)} className={selected.has(p.id) ? "zv-row-selected" : undefined}>
                      {canEdit && <td className="zv-col-select"><SelectBox disabled={bulkBusy} checked={selected.has(p.id)} label={`Select ${name}`} onChange={() => setSelected(toggleRow(selected, p.id))} /></td>}
                      <td><div className="ba-person"><div className={`ba-avatar sm ${avatarHue(name)}`} aria-hidden="true">{initials(name)}</div><div><button type="button" className="ba-namebtn strong ba-cell-truncate" title={name} onClick={(e) => { e.stopPropagation(); setOpenId(p.id); }}>{name}</button>{p.priority && p.priority !== "normal" && <> <Pill tone={PRIORITY_TONE[p.priority]}>{PRIORITY_LABEL[p.priority]}</Pill></>}<small className="ba-cell-truncate" title={p.phone ? formatPhone(p.phone) : p.email ?? ""}>{p.phone ? formatPhone(p.phone) : p.email ?? ""}</small><small className="ba-phone-only">{sourceName(p.source)}, {p.assigned_to ? roster.nameOf[p.assigned_to] ?? "Team member" : "Unassigned"}</small><small className="ba-phone-only">{isOverdue(p) ? "Overdue" : p.next_follow_up_at ? `Next ${when(p.next_follow_up_at, tz)}` : "No follow up planned"}, {p.last_contacted_at ? `contacted ${timeAgo(p.last_contacted_at)}` : "never contacted"}</small></div></div></td>
                      {showCol("stage") && <td><Pill tone={stage === "won" ? "success" : stage === "lost" || stage === "unqualified" ? "danger" : stage === "new" ? "info" : "warning"}>{stage === "unqualified" ? "Not a fit" : col.label}</Pill></td>}
                      {showCol("source") && <td className="ba-wide">{sourceName(p.source)}</td>}
                      {showCol("owner") && <td className="ba-wide"><Assignee id={p.assigned_to} nameOf={roster.nameOf} /></td>}
                      {showCol("last") && <td className="ba-wide">{p.last_contacted_at ? timeAgoLabel(p.last_contacted_at) : <span className="ba-muted">Never</span>}</td>}
                      {showCol("next") && <td className="ba-wide">{isOverdue(p) ? <span className="ba-flag danger"><Icon name="schedule" size="sm" />Overdue{p.next_follow_up_at ? `, ${formatDay(p.next_follow_up_at, tz)}` : ""}</span> : p.next_follow_up_at ? when(p.next_follow_up_at, tz) : <span className="ba-muted">Not planned</span>}</td>}
                      {showCol("added") && <td className="ba-wide">{p.created_at ? formatDay(p.created_at, tz) : <span className="ba-muted">Not recorded</span>}</td>}
                      {showCol("priority") && <td className="ba-wide">{p.priority && p.priority !== "normal" ? <Pill tone={PRIORITY_TONE[p.priority]}>{PRIORITY_LABEL[p.priority]}</Pill> : "Normal"}</td>}
                      <td className="col-actions">
                        {canCall
                          ? <a className="ba-btn sm" href={`tel:${p.phone}`} onClick={(e) => e.stopPropagation()} aria-label={`Call ${name}`}><Icon name="call" size="sm" /><span className="ba-btn-label">Call</span></a>
                          : canEmail
                            ? <a className="ba-btn sm" href={`mailto:${p.email}`} onClick={(e) => e.stopPropagation()} aria-label={`Email ${name}`}><Icon name="mail" size="sm" /><span className="ba-btn-label">Email</span></a>
                            : p.do_not_contact || p.do_not_call || p.do_not_email ? <span className="ba-muted">Opted out</span> : null}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
          {canEdit && (
            <BulkBar count={selected.size} busy={bulkBusy} onClear={() => setSelected(new Set())}>
              {canAssignWork(workspace.role) && roster.list.length > 0 && (
                <ChipSelect label="Assign to" value="" disabled={bulkBusy} lead={<Icon name="person" size="sm" />}
                  options={[["", "Choose"], ["none", "Unassigned"], ...roster.list.map((m) => [m.user_id, m.name])]}
                  onChange={(v) => v && bulk("Owner changed", (id) => supabase.rpc("zella_assign_lead", { p_customer_id: id, p_user_id: v === "none" ? null : v }),
                    (p) => (p?.assigned_to ?? "none") === v, "already had that owner")} />
              )}
              <ChipSelect label="Move to" value="" disabled={bulkBusy} lead={<Icon name="swap_horiz" size="sm" />}
                options={[["", "Choose"], ...BULK_STAGES]}
                onChange={(v) => v && bulk("Stage changed", (id) => supabase.rpc("zella_set_lead_stage", { p_customer_id: id, p_stage: v }),
                  (p) => Boolean(p) && leadStage(p) === v, "already had that stage")} />
              {bulkBusy && <span className="ba-muted" role="status">Updating…</span>}
            </BulkBar>
          )}
          <Pager page={list.shownPage} pages={list.pages} total={list.total} hasNext={list.hasNext} busy={list.loading || bulkBusy}
            onPage={(n) => (n > list.shownPage ? (list.page > list.shownPage ? list.reload() : list.next()) : list.prev())} noun="lead" />
        </section>
      )}

      {openId && (
        <LeadPanel
          key={openId}
          person={leads.find((p) => p.id === openId) ?? opened}
          workspace={workspace}
          roster={roster}
          onClose={() => setOpenId(null)}
          onChanged={changed}
          onNotice={onNotice}
          onOpenProfile={(id) => { setOpenId(null); onOpenPerson(id); }}
        />
      )}
    </>
  );
}

/* ------------------------------------------------------------------ */

function LeadPanel({ person, workspace, roster, onClose, onChanged, onNotice, onOpenProfile }) {
  const tz = workspace.timezone;
  const stopped = useStopped();   // the failed payment stop: the lead can't be changed (R12b)
  const term = makeTerm(workspace);
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [note, setNote] = useState("");
  const [lostReason, setLostReason] = useState(null);
  const [plan, setPlan] = useState(() => {
    const d = person?.next_follow_up_at ? new Date(person.next_follow_up_at) : null;
    return {
      assigned: person?.assigned_to ?? "", priority: person?.priority ?? "normal",
      date: d ? d.toLocaleDateString("en-CA", { timeZone: tz }) : "",
      time: d ? d.toLocaleTimeString("en-GB", { timeZone: tz, hour: "2-digit", minute: "2-digit" }) : "09:00",
    };
  });
  const [cb, setCb] = useState({ open: false, date: todayInput(tz), time: "10:00", summary: "" });

  const { data, loading, reload } = useLoad(async () => {
    if (!person) return null;
    const [calls, tasks, cbs] = await Promise.all([
      supabase.from("calls_view").select("id, status, answered, started_at, created_at, duration_seconds, ai_handled, summary, needs_human").eq("customer_id", person.id).order("created_at", { ascending: false }).limit(10),
      supabase.from("crm_tasks").select("*").eq("customer_id", person.id).eq("status", "open").order("due_at", { ascending: true, nullsFirst: false }).limit(20),
      supabase.from("callbacks").select("*").eq("customer_id", person.id).not("status", "in", "(completed,cancelled)").order("due_at").limit(10),
    ]);
    return { calls: calls.data ?? [], tasks: tasks.data ?? [], cbs: cbs.data ?? [], callsFailed: Boolean(calls.error), tasksFailed: Boolean(tasks.error), callbacksFailed: Boolean(cbs.error) };
  }, [person?.id]);

  if (!person) return null;
  const name = personName(person) ?? "Unnamed";
  const stage = leadStage(person);

  async function run(key, work, message, after) {
    setBusy(key);
    setError("");
    const { error: failure } = await work();
    setBusy("");
    if (failure) { setError(explain(failure)); return false; }
    onNotice?.(message);
    onChanged();
    reload();
    after?.();
    return true;
  }
  const move = (col) => {
    if (col.key === "lost") return setLostReason("");
    return run(`stage-${col.key}`, () => supabase.rpc("zella_set_lead_stage", { p_customer_id: person.id, p_stage: col.set }), `${name} marked ${col.label.toLowerCase()}.`);
  };
  async function savePlan(event) {
    event.preventDefault();
    const ownerChanged = plan.assigned !== (person.assigned_to ?? "");
    if (ownerChanged) {
      const ok = await run("assign", () => supabase.rpc("zella_assign_lead", { p_customer_id: person.id, p_user_id: plan.assigned || null }), "Assignment saved.");
      if (!ok) return;
    }
    await run("plan", () => supabase.rpc("zella_set_lead_plan", {
      p_customer_id: person.id, p_priority: plan.priority,
      p_next_follow_up_at: plan.date ? zonedDateTime(plan.date, plan.time || "09:00", tz).toISOString() : null,
      p_clear_follow_up: !plan.date,
    }), "Follow up plan saved.");
  }
  const addNote = (event) => {
    event.preventDefault();
    if (!note.trim()) return;
    run("note", () => supabase.rpc("zella_add_lead_note", { p_customer_id: person.id, p_note: note.trim() }), "Note added.", () => setNote(""));
  };
  const scheduleCallback = (event) => {
    event.preventDefault();
    if (!person.phone) return setError("Add a phone number to this lead first.");
    run("cb", () => supabase.rpc("zella_staff_create_callback", {
      p_business_id: workspace.id, p_contact_number: person.phone, p_customer_id: person.id,
      p_summary: cb.summary.trim() || null, p_preferred_at: zonedDateTime(cb.date, cb.time, tz).toISOString(), p_priority: plan.priority,
    }), "Callback scheduled.", () => setCb({ ...cb, open: false, summary: "" }));
  };

  const col = COLUMNS.find((c) => c.stages.includes(stage)) ?? COLUMNS[0];
  // an opt-out (do not call, or do not contact at all) hides the Call link here too, as on the row
  const panelCanCall = Boolean(person.phone) && !person.do_not_contact && !person.do_not_call;
  return (
    <Modal wide title={name} onClose={onClose} busy={Boolean(busy)}
      description={`${sourceName(person.source)}, added ${timeAgo(person.created_at)}${person.last_contacted_at ? `, last contact ${timeAgo(person.last_contacted_at)}` : ", not contacted yet"}`}>
      <div className="ba-modal-body">
        {error && <p className="ba-error" role="alert">{error}</p>}
        <div className="ba-kn-head">
          <Pill tone={stage === "won" ? "success" : stage === "lost" || stage === "unqualified" ? "danger" : "warning"}>{stage === "unqualified" ? "Not a fit" : col.label}</Pill>
          {isOverdue(person) && <span className="ba-flag danger"><Icon name="schedule" size="sm" />Follow up overdue</span>}
          {panelCanCall
            ? <a className="ba-btn sm" href={`tel:${person.phone}`}><Icon name="call" size="sm" />{formatPhone(person.phone)}</a>
            : person.phone && <span className="ba-muted">{formatPhone(person.phone)}, opted out of calls</span>}
          <button type="button" className="ba-btn sm" onClick={() => onOpenProfile(person.id)}>Full profile</button>
        </div>
        {stage === "lost" && person.lost_reason && <p className="ba-item-text">Lost: {person.lost_reason}</p>}

        {stopped && <p className="ba-muted">{PAYMENT_STOP_READ_ONLY}</p>}
        {!stopped && (
        <div className="ba-form-actions wrap" role="group" aria-label="Move lead">
          {COLUMNS.filter((c) => c.key !== col.key && (!["converted", "lost"].includes(c.key) || mayWorkOn(workspace, person.assigned_to, { nobody: true }))).map((c) => (
            <button key={c.key} type="button" className={`ba-btn sm ${c.key === "lost" ? "danger-outline" : ""}`} disabled={Boolean(busy)} onClick={() => move(c)}>
              {c.key === "converted" ? "Mark converted" : c.key === "lost" ? "Mark lost" : `Move to ${c.label.toLowerCase()}`}
            </button>
          ))}
        </div>
        )}
        {lostReason !== null && (
          <form className="ba-inline-form" onSubmit={(e) => { e.preventDefault(); run("lost", () => supabase.rpc("zella_set_lead_stage", { p_customer_id: person.id, p_stage: "lost", p_reason: lostReason }), `${name} marked lost.`, () => setLostReason(null)); }}>
            <input autoFocus value={lostReason} onChange={(e) => setLostReason(e.target.value)} placeholder="Why was it lost?" aria-label="Reason lost" />
            <button type="submit" className="ba-btn sm primary" disabled={!lostReason.trim() || Boolean(busy)}>Save</button>
            <button type="button" className="ba-btn sm" onClick={() => setLostReason(null)}>Cancel</button>
          </form>
        )}

        <h3 className="ba-sub">Follow up</h3>
        {!stopped && <form className="ba-form-grid" onSubmit={savePlan}>
          {canAssignWork(workspace.role) ? (
            <Field label="Assigned to">
              <select value={plan.assigned} onChange={(e) => setPlan({ ...plan, assigned: e.target.value })}>
                <option value="">Unassigned</option>
                {roster.list.map((m) => <option key={m.user_id} value={m.user_id}>{m.name}</option>)}
              </select>
            </Field>
          ) : (
            <Field label="Assigned to" bare hint="An owner, admin or manager assigns leads."><Assignee id={person.assigned_to} nameOf={roster.nameOf} /></Field>
          )}
          <Field label="Priority">
            <select value={plan.priority} onChange={(e) => setPlan({ ...plan, priority: e.target.value })}>
              <option value="normal">Normal</option><option value="high">High</option><option value="urgent">Urgent</option>
            </select>
          </Field>
          <Field label="Next follow up day" hint="Leave empty for none."><input type="date" value={plan.date} onChange={(e) => setPlan({ ...plan, date: e.target.value })} /></Field>
          <Field label="Time"><input type="time" value={plan.time} disabled={!plan.date} onChange={(e) => setPlan({ ...plan, time: e.target.value })} /></Field>
          <div className="full ba-form-actions"><button type="submit" className="ba-btn primary sm" disabled={Boolean(busy)}>{busy === "plan" || busy === "assign" ? "Saving…" : "Save follow up"}</button></div>
        </form>}

        <h3 className="ba-sub">Callback</h3>
        {data?.callbacksFailed && <p className="ba-muted">Callbacks didn't load. Refresh the page to try again.</p>}
        {data?.cbs.length > 0 && (
          <ul className="ba-threads">
            {data.cbs.map((c) => <li key={c.id}><span className="ba-thread-icon"><Icon name="phone_callback" size="sm" /></span><div><strong>Call back {when(c.due_at, tz)}</strong><small>{c.attempts} of {c.max_attempts} tries{c.summary ? `, ${c.summary}` : ""}</small></div></li>)}
          </ul>
        )}
        {!stopped && (!cb.open ? (
          <div className="ba-form-actions"><button type="button" className="ba-btn sm" onClick={() => setCb({ ...cb, open: true })}><Icon name="add_call" size="sm" />Schedule a callback</button></div>
        ) : (
          <form className="ba-form-grid" onSubmit={scheduleCallback}>
            <Field label="Day"><input type="date" min={todayInput(tz)} value={cb.date} onChange={(e) => setCb({ ...cb, date: e.target.value })} required /></Field>
            <Field label="Time"><input type="time" value={cb.time} onChange={(e) => setCb({ ...cb, time: e.target.value })} required /></Field>
            <Field label="What is it about?" full><input value={cb.summary} onChange={(e) => setCb({ ...cb, summary: e.target.value })} placeholder="Optional" /></Field>
            <div className="full ba-form-actions">
              <button type="submit" className="ba-btn primary sm" disabled={Boolean(busy)}>Schedule</button>
              <button type="button" className="ba-btn sm" onClick={() => setCb({ ...cb, open: false })}>Cancel</button>
            </div>
          </form>
        ))}

        <h3 className="ba-sub">Notes</h3>
        {!stopped && <form className="ba-inline-form" onSubmit={addNote}>
          <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="Add a note for the team" aria-label="New note" />
          <button type="submit" className="ba-btn sm" disabled={!note.trim() || Boolean(busy)}>Add note</button>
        </form>}
        {person.notes ? <p className="ba-item-text ba-notes">{person.notes}</p> : <p className="ba-muted">No notes yet.</p>}

        <h3 className="ba-sub">Open to dos</h3>
        {!data?.tasks.length ? <p className="ba-muted">{loading && !data ? "Loading…" : data?.tasksFailed ? "Tasks didn't load. Refresh the page to try again." : "Nothing open."}</p> : (
          <ul className="ba-threads">
            {data.tasks.map((t) => <li key={t.id}><span className="ba-thread-icon"><Icon name="task_alt" size="sm" /></span><div><strong>{taskTitle(t.title)}</strong><small>{t.due_at ? `Due ${when(t.due_at, tz)}` : "No due time"}{t.assigned_to && roster.nameOf[t.assigned_to] ? `, ${roster.nameOf[t.assigned_to]}` : ""}</small></div></li>)}
          </ul>
        )}

        <h3 className="ba-sub">Call history</h3>
        {!data?.calls.length ? <p className="ba-muted">{loading && !data ? "Loading…" : data?.callsFailed ? "Calls didn't load. Refresh the page to try again." : `No calls from this ${term("customer").toLowerCase()} yet.`}</p> : (
          <ul className="ba-threads">
            {data.calls.map((c) => (
              <li key={c.id}>
                <span className="ba-thread-icon"><Icon name={c.status === "missed" ? "phone_missed" : "call"} size="sm" /></span>
                <div>
                  <strong>{c.status === "missed" ? "Missed call" : !isAnswered(c) ? `Call: ${callResult(c).label.toLowerCase()}` : c.ai_handled ? "Answered by the AI receptionist" : "Answered by the team"}</strong>
                  <small>{when(c.started_at ?? c.created_at, tz)}, {clock(c.duration_seconds)}</small>
                  {c.summary && <small>{c.summary}</small>}
                </div>
                {c.needs_human && <Pill tone="danger">Needs a person</Pill>}
              </li>
            ))}
          </ul>
        )}
      </div>
    </Modal>
  );
}
