// Clients and Leads (D-371, owner approved 24 Dec 2026; ARCHITECTURE 18.4b): one item, two addresses (/app/customers and /app/leads), each
// industry's own word. ?person= opens one person as a full page, from anywhere in the app. ?view=list: the leads as a table.
import { useEffect, useRef, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { AddCustomerModal } from "../BusinessForms";
import { LeadsPage } from "../BusinessLeads";
import { explain, sourceLabel, useLoad } from "../BusinessShared";
import { makeTerm } from "../businessWorkspace";
import { PageRow } from "../calls/parts";
import { mayWorkOn } from "../crm/assignee";
import { useServerPages, useSettled } from "../crm/paging";
import { usePhoneUi } from "../navigation/phoneContext";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { navigate, usePlace } from "../router";
import { supabase } from "../supabase";
import { ClientCards, ClientTable, Groups } from "./ClientCards";
import { ClientPage } from "./ClientPage";
import { LeadsPath } from "./LeadsPath";
import { GROUPS, leadsSentence, listIn, notYet, personHref, personIn } from "./clientModel";

const PAGE = 24, MENU = "tw:min-h-[var(--zella-tap-min)]", ALL = "*";
const SORTS = [["added:desc", "Newest first"], ["name:asc", "Name, A to Z"], ["last_visit:desc", "Last visit"], ["next_visit:asc", "Next visit"]];
const HOW = [["cards", "Cards", "grid_view"], ["list", "List", "format_list_bulleted"]];
// what the database had before this page: the same people without their visits
const oldList = (a, limit, after) => supabase.rpc("zella_clients_page", { p_business_id: a.p_business_id, p_query: a.p_query, p_source: a.p_source && `s:${a.p_source}`, p_sort: a.p_sort === "name" ? "name" : "added", p_dir: a.p_sort === "name" ? a.p_dir : "desc", p_limit: limit, p_after: after });

// search, onSearch: the shell's own words, so the app's search opens this page with them. onBook: null when this person can't book here.
export function ClientsSection({ page, workspace, base, can, types, search: words, onSearch, refreshKey, onNotice, onChanged, onBook, onAddLead, onTask }) {
  const place = usePlace(), person = personIn(place.search), leads = page === "leads", table = leads && listIn(place.search);
  const tz = workspace.timezone, term = makeTerm(workspace), one = term("customer"), many = term("customers");
  const stopped = useStopped(), ui = usePhoneUi();
  const canEdit = workspace.role !== "viewer" && !stopped, visits = can("calendar"), messages = can("inbox");
  const [old, setOld] = useState(false);
  const [group, setGroup] = useState(null), [source, setSource] = useState(ALL), [tag, setTag] = useState(ALL), [sort, setSort] = useState({ key: "added", dir: "desc" });
  const [how, setHow] = useState("cards"), [adding, setAdding] = useState(false);
  const box = useRef(null), came = useRef(null);

  const settled = useSettled((words ?? "").trim());
  const list = useServerPages("zella_clients_list", { p_business_id: workspace.id, p_group: old ? null : group, p_query: settled || null, p_source: source === ALL ? null : source, p_tag: old || tag === ALL ? null : tag, p_assigned: null, p_sort: sort.key, p_dir: sort.dir, old }, PAGE,
    { read: ({ old: before, ...a }, limit, after) => (before ? oldList(a, limit, after) : supabase.rpc("zella_clients_list", { ...a, p_limit: limit, p_after: after })), onError: (e) => { if (!notYet(e) || old) return false; setOld(true); return true; } });
  const groups = useLoad(async () => { const { data, error } = await supabase.rpc("zella_clients_groups", { p_business_id: workspace.id }); if (notYet(error)) return null; if (error) throw error; return data; }, [workspace.id, refreshKey]);
  const board = useLoad(async () => { if (!leads || table) return null; const { data, error } = await supabase.rpc("zella_leads_board", { p_business_id: workspace.id, p_limit: 20 }); if (notYet(error)) return { old: true }; if (error) throw error; return data; }, [workspace.id, refreshKey, leads && !table]);
  const { reload } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  const again = () => { reload(); groups.reload(); board.reload(); onChanged?.(); };

  // ---------- Opening someone, and coming back to them ----------
  const open = (id) => { came.current = { id, from: place.path + place.search }; navigate(personHref(base, id)); };
  const back = () => (came.current ? window.history.back() : navigate(`${base}/customers`));
  useEffect(() => { if (!person && came.current) { const { id } = came.current; came.current = null; setTimeout(() => box.current?.querySelector(`[data-client="${id}"]`)?.focus(), 0); } }, [person]);
  const write = (id) => navigate(`${base}/inbox?to=${id}`);
  if (person) return <ClientPage key={`${workspace.id}:${person}`} id={person} workspace={workspace} base={base} can={can} types={types} visits={visits} messages={messages} canEdit={canEdit} refreshKey={refreshKey} onBack={back} onOpen={(id) => navigate(personHref(base, id))} onNotice={onNotice} onChanged={again} onBook={onBook} onTask={onTask} onWrite={write} />;

  async function move(r, stage, name) {
    const { error } = await supabase.rpc("zella_set_lead_stage", { p_customer_id: r.id, p_stage: stage });
    if (error) return ui.toast(`That wasn't saved, so it's back where it was. ${explain(error)}`);
    ui.toast(`Moved to ${name}`);
    again();
  }
  const g = groups.data, sources = list.data?.sources ?? [], tags = list.data?.tags ?? [], filters = Number(source !== ALL) + Number(tag !== ALL), narrowed = Boolean(settled || group || filters);
  const everyone = () => { onSearch(""); setGroup(null); setSource(ALL); setTag(ALL); };
  const find = (hint) => <InputGroup className="tw:h-[var(--zella-tap-min)] tw:min-w-60 tw:flex-1 tw:sm:max-w-sm"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" value={words ?? ""} onChange={(e) => onSearch(e.target.value)} aria-label={`Search ${leads ? "leads" : many.toLowerCase()}`} placeholder={hint} /></InputGroup>;
  const total = g?.total ?? (narrowed ? null : list.data && list.total);
  return (
    <div ref={box} className="zv tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
        <div><h1 className="tw:m-0 tw:text-2xl tw:font-bold">{leads ? "Leads" : many}</h1><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{leads ? (g ? leadsSentence(g.leads?.open ?? 0, g.leads?.waiting ?? 0).replace("a client", `a ${one.toLowerCase()}`).replace("clients", many.toLowerCase()) : "People who asked and haven't booked yet.") : total == null ? "Everyone you know, and when they come." : `${total.toLocaleString("en-US")} ${total === 1 ? "person" : "people"}.${g?.groups?.new?.n ? ` ${g.groups.new.n} new this month.` : ""}`}</p></div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
          {leads && <Tabs value={table || board.data?.old ? "list" : "path"} onValueChange={(v) => navigate(`${base}/leads${v === "list" ? "?view=list" : ""}`)} activationMode="manual"><TabsList aria-label="How to see the leads" className="tw:h-[var(--zella-tap-min)]!"><TabsTrigger value="path" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="view_kanban" size="sm" />Steps</TabsTrigger><TabsTrigger value="list" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="format_list_bulleted" size="sm" />List</TabsTrigger></TabsList></Tabs>}
          {can("leads") && can("customers") && <Tabs value={page} onValueChange={(v) => navigate(`${base}/${v}`)} activationMode="manual"><TabsList aria-label={`${many} or leads`} className="tw:h-[var(--zella-tap-min)]!"><TabsTrigger value="customers" className="tw:min-h-9 tw:px-3">{many}</TabsTrigger><TabsTrigger value="leads" className="tw:min-h-9 tw:gap-2 tw:px-3">Leads{g?.leads?.open > 0 && <Badge variant="secondary" className="tw:tabular-nums">{g.leads.open}</Badge>}</TabsTrigger></TabsList></Tabs>}
          {["owner", "admin"].includes(workspace.role) && <Button variant="outline" size="icon" aria-label="Export" title="Export" onClick={() => navigate(`${base}/settings/crm/export`)}><Icon name="download" size="sm" /></Button>}
          {canEdit && <Button data-pn-page-action onClick={() => (leads ? onAddLead() : setAdding(true))}><Icon name="person_add" size="sm" />Add {leads ? "lead" : one.toLowerCase()}</Button>}
        </div>
      </div>
      {stopped && workspace.role !== "viewer" && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{PAYMENT_STOP_READ_ONLY}</p>}
      {groups.error && <Notice tone="warning" icon="group" role="alert" title="The groups and counts didn't load" action={<Button variant="outline" onClick={groups.reload}>Try again</Button>}>{groups.error}</Notice>}

      {leads ? (
        <>
          {table || board.data?.old ? <>{find("Search name, phone or email")}<LeadsPage workspace={workspace} query={words} refreshKey={refreshKey} onNotice={onNotice} onOpenPerson={open} /></>
            : !board.data ? (board.error ? <StateView state="error" title="The leads didn't load" detail={board.error} onRetry={board.reload} retrying={board.loading} /> : <StateView state="loading" rows={6} />)
            : <>{board.error && <Notice tone="warning" icon="history" role="alert" title="Showing the last leads we loaded" action={<Button variant="outline" onClick={board.reload}>Try again</Button>}>{board.error}</Notice>}
              <LeadsPath board={board.data} noun={many.toLowerCase()} messages={messages} onBook={onBook} canMove={(r) => canEdit && !ui.phone && mayWorkOn(workspace, r.assigned_to, { nobody: true })} onMove={move} onOpen={open} onWrite={(r) => (r.conversation_id ? navigate(`${base}/inbox?open=${r.conversation_id}`) : write(r.id))} onList={() => navigate(`${base}/leads?view=list`)} /></>}
        </>
      ) : (
        <>
          {visits && g?.groups && <Groups groups={g.groups} active={group} onPick={setGroup} tz={tz} />}
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
            {find("Search name, phone, email or company")}
            <DropdownMenu modal={false}>
              <DropdownMenuTrigger asChild><Button variant="outline" aria-label={`Filters${filters ? `, ${filters} on` : ""}`}><Icon name="filter_list" size="sm" />Filters{filters > 0 && <Badge variant="secondary" aria-hidden="true">{filters}</Badge>}</Button></DropdownMenuTrigger>
              <DropdownMenuContent align="start" className="zv tw:max-h-96 tw:overflow-y-auto">
                <DropdownMenuLabel>Order</DropdownMenuLabel><DropdownMenuRadioGroup value={`${sort.key}:${sort.dir}`} onValueChange={(v) => { const [key, dir] = v.split(":"); setSort({ key, dir }); }}>{SORTS.filter(([k]) => (visits && !old) || !k.includes("visit")).map(([k, l]) => <DropdownMenuRadioItem key={k} value={k} className={MENU}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup>
                {sources.length > 0 && <><DropdownMenuSeparator /><DropdownMenuLabel>Where they came from</DropdownMenuLabel><DropdownMenuRadioGroup value={source} onValueChange={setSource}>{[[ALL, "Anywhere"], ...sources.map((s) => [s, sourceLabel(s)])].map(([k, l]) => <DropdownMenuRadioItem key={k ?? "none"} value={k} className={MENU}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup></>}
                {tags.length > 0 && <><DropdownMenuSeparator /><DropdownMenuLabel>Tag</DropdownMenuLabel><DropdownMenuRadioGroup value={tag} onValueChange={setTag}>{[[ALL, "Any tag"], ...tags.map((t) => [t, t])].map(([k, l]) => <DropdownMenuRadioItem key={k} value={k} className={MENU}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup></>}
                {filters > 0 && <><DropdownMenuSeparator /><DropdownMenuItem className={MENU} onSelect={() => { setSource(ALL); setTag(ALL); }}>Clear the filters</DropdownMenuItem></>}
              </DropdownMenuContent>
            </DropdownMenu>
            {narrowed && <p role="status" className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm">{list.data ? `${list.total.toLocaleString("en-US")} ${group ? `in "${GROUPS.find(([k]) => k === group)[1]}"` : "found"}` : ""}<Button variant="ghost" onClick={everyone}>Show everyone</Button></p>}
            <Tabs value={how} onValueChange={setHow} className="tw:ms-auto"><TabsList aria-label={`How to see your ${many.toLowerCase()}`} className="tw:h-[var(--zella-tap-min)]!">{HOW.map(([k, l, i]) => <TabsTrigger key={k} value={k} className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name={i} size="sm" />{l}</TabsTrigger>)}</TabsList></Tabs>
          </div>
          {list.status === "stale" && <Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={reload}>Try again</Button>}>{list.error}</Notice>}
          <div aria-busy={list.loading} className="tw:flex tw:flex-col tw:gap-4">
            {list.status === "loading" || (!list.data && !list.error) ? <StateView state="loading" rows={6} /> : list.status === "failed" ? <StateView state="error" title={`Your ${many.toLowerCase()} didn't load`} detail={list.error} onRetry={reload} />
              : !list.rows.length && list.page > 0 ? <div className="tw:pb-6 tw:text-center"><StateView state="empty" title="Nothing more on this page" detail="Some people were removed or changed since this list loaded." /><Button variant="outline" onClick={list.first}>Back to the first page</Button></div>
              : !list.rows.length ? <div className="tw:pb-6 tw:text-center">{narrowed ? <><StateView state="empty" title="No matches" detail="Nobody matches what you chose." /><Button variant="outline" onClick={everyone}>Show everyone</Button></> : <><StateView state="empty" title={`No ${many.toLowerCase()} yet`} detail={`${many} appear when someone calls, books or is added by your team.`} />{canEdit && <Button variant="outline" onClick={() => setAdding(true)}><Icon name="person_add" size="sm" />Add {one.toLowerCase()}</Button>}</>}</div>
              : how === "cards" ? <ClientCards rows={list.rows} tz={tz} visits={visits} messages={messages && canEdit} onOpen={open} onWrite={write} onBook={onBook} /> : <ClientTable rows={list.rows} tz={tz} visits={visits} noun={one} sort={sort} onSort={setSort} onOpen={open} />}
            {list.rows.length > 0 && <PageRow page={list.shownPage} total={list.total} shown={list.rows.length} size={PAGE} hasNext={list.hasNext} busy={list.loading} onPrev={list.prev} onNext={() => (list.page > list.shownPage ? reload() : list.next())} noun={one.toLowerCase()} nounMany={many.toLowerCase()} />}
          </div>
        </>
      )}
      {adding && <AddCustomerModal workspace={workspace} term={term} onClose={() => setAdding(false)} onDone={(res) => { setAdding(false); again(); onNotice(res?.result === "exists" ? "They're already on file, so nobody new was added. Their page is open." : res?.result === "needs_review" ? "Someone similar is already on file. A duplicate check was added to Tasks." : "Added."); if (res?.customer_id && res.result !== "needs_review") open(res.customer_id); }} />}
    </div>
  );
}
