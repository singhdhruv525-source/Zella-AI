import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { personName } from "../BusinessUI";
import { loadPeople, plural, useLoad } from "../BusinessShared";
import { useRoster } from "../BusinessLeads";
import { makeTerm } from "../businessWorkspace";
import { todayInput } from "../businessTime";
import { supportProblems } from "../crm/inbox";
import { useServerPages, useSettled } from "../crm/paging";
import { DateRangePicker } from "../home/HomeCards";
import { rangeBounds } from "../home/homeReads";
import { useStopped } from "../paymentStopContext";
import { supabase } from "../supabase";
import { ConversationPane, PersonAvatar } from "./ConversationPane";
import { LIST_TABS, channelOf, isUnread, listName, listTime, needsPerson, openRow, pageTab, tabsFor } from "./messageModel";
import { receptionistName } from "../receptionistName";
import { NewMessage } from "./NewMessage";
import { notThereYet, readOldList } from "./oldList";
import { oneColumn } from "./oneColumn";
import { SendingFailed } from "./SendingFailed";
import { SuggestedTab } from "./Suggested";

// Messages (D-353, owner approved 22 Dec 2026): every text, email and social message in one list beside the conversation,
// with Suggested and Sending failed as its other tabs. Four addresses open it (/app/inbox, /messages, /drafts, /failed);
// page, list and onTab come from the shell, so a tab has its address. embedded: inside Settings, which has its own title.
// Callers give it the business as its key, so nothing of one business is ever left on another's page.
const PAGE = 50;
const TAB = "tw:h-auto tw:min-h-[var(--zella-tap-min)] tw:flex-none tw:px-3 tw:text-sm";

export function MessagesPage({ workspace, userId, page, list: chosen, onTab, refreshKey, onNotice, onOpenPerson, onChanged, embedded = false }) {
  const [own, setOwn] = useState("all");
  const [old, setOld] = useState(false);   // the database doesn't have this page's functions yet (oldList.js)
  const receptionist = receptionistName(workspace);
  const term = makeTerm(workspace);
  const client = term("customer").toLowerCase(), clients = term("customers").toLowerCase();
  const tz = workspace.timezone, today = todayInput(tz);
  const stopped = useStopped();
  const canWrite = workspace.role !== "viewer" && !stopped;
  const roster = useRoster(workspace);

  const asked = onTab ? pageTab(page, chosen) : own;
  const [lastList, setLastList] = useState("all");   // the list keeps its place while another tab is open
  const channel = LIST_TABS.includes(asked) ? asked : lastList;
  if (channel !== lastList) setLastList(channel);

  // ---------- The list: found, filtered, counted and paged by the server ----------
  const [show, setShow] = useState("all");
  const [search, setSearch] = useState("");
  const [range, setRange] = useState(null);   // null: any time, so nobody who still waits is hidden by a date
  const words = useSettled(search.trim());
  const bounds = range ? rangeBounds(range, tz) : null;
  const list = useServerPages(...(old ? ["conversations", { business: workspace.id, channel, show }, PAGE, { read: (args, limit, after) => readOldList(supabase, args, limit, after) }] : ["zella_messages_page", { p_business_id: workspace.id, p_channel: channel, p_show: show, p_search: words || null,
    p_from: bounds?.start.toISOString() ?? null, p_to: bounds?.end.toISOString() ?? null }, PAGE]));
  if (!old && notThereYet(list.code)) setOld(true);
  const { reload } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  // the tabs' counts stay while a new filter loads
  const [counts, setCounts] = useState({ from: null, waiting: {}, unread: 0, social: false });
  if (list.data && list.data !== counts.from) setCounts({ from: list.data, waiting: list.data.waiting ?? {}, unread: list.data.unread ?? 0, social: Boolean(list.data.has_social) });
  const rows = list.rows.map((r) => ({ ...r.row, at: r.at }));
  const filtered = Boolean(words || range || show !== "all" || channel !== "all");

  // ---------- The open conversation, kept when the list moves on ----------
  const [selected, setSelected] = useState(null);   // { id, row: the list's copy, or null for one just started }
  const openKey = `${workspace.id}:${selected?.id ?? ""}`;
  const conversation = useLoad(async () => {
    if (!selected) return null;
    const res = await supabase.from("conversations").select("*").eq("business_id", workspace.id).eq("id", selected.id).maybeSingle();
    if (res.error) throw res.error;
    if (!res.data) throw new Error("Conversation unavailable.");
    return { key: openKey, row: res.data };
  }, [openKey, refreshKey]);
  const read = conversation.data?.key === openKey ? conversation.data.row : null;
  const [kept, setKept] = useState({ key: openKey, row: null });
  const newest = openRow(kept.key === openKey ? kept.row : null, read, rows.find((r) => r.id === selected?.id));
  if (kept.key !== openKey || kept.row !== newest) setKept({ key: openKey, row: newest });
  const current = selected ? newest ?? selected.row : null;
  const ready = !conversation.loading && !conversation.error && Boolean(read);
  const refreshConversation = async () => { reload(); onChanged?.(); await conversation.reload(); };

  // ---------- What supports the list: each can fail on its own and says so (B3-06) ----------
  const ids = rows.map((r) => r.id);
  const previews = useLoad(async () => {
    if (!ids.length) return {};
    const res = await supabase.rpc("zella_inbox_previews", { p_business_id: workspace.id, p_conversation_ids: ids });
    if (res.error) throw res.error;
    return Object.fromEntries((res.data ?? []).map((r) => [r.conversation_id, r.preview]));
  }, [workspace.id, ids.join(","), list.data]);
  const peopleIds = [...new Set([...rows.map((r) => r.customer_id), current?.customer_id].filter(Boolean))].sort();
  const people = useLoad(async () => loadPeople(peopleIds), [peopleIds.join(","), list.data]);
  const connections = useLoad(async () => {
    const res = await supabase.from("integrations").select("provider, status").eq("business_id", workspace.id);
    if (res.error) throw res.error;
    return res.data ?? [];
  }, [workspace.id, refreshKey]);
  const status = useLoad(async () => {
    const res = await supabase.rpc("zella_messaging_status", { p_business_id: workspace.id });
    if (res.error) throw res.error;
    return res.data;
  }, [workspace.id, refreshKey]);
  const problems = supportProblems({ previews, people, integrations: connections });
  const retrySupport = () => { for (const part of [previews, people, connections]) if (part.error) part.reload(); };
  const integrations = { status: connections.error ? "failed" : connections.loading && !connections.data ? "loading" : "ok", rows: connections.data ?? [] };
  // while this page's people are loading, an earlier page's answer can't speak for them (no "not linked" flash)
  const personStatus = people.error ? "failed" : people.loading ? "loading" : "ok";

  const canSuggest = ["owner", "admin", "manager", "staff"].includes(workspace.role);
  const drafts = useLoad(async () => {
    if (!canSuggest) return [];
    const { data, error } = await supabase.rpc("zella_list_drafts", { p_business_id: workspace.id });
    if (error) throw error;
    return data ?? [];
  }, [workspace.id, refreshKey, canSuggest]);
  const suggestions = current?.customer_id && ["sms", "email"].includes(current.channel) ? (drafts.data ?? []).filter((d) => d.customer_id === current.customer_id) : [];

  // ---------- Tabs ----------
  const tabs = tabsFor({ role: workspace.role, hasSocial: counts.social || channel === "social", receptionist, waiting: counts.waiting, suggested: drafts.data?.length })
    .filter((t) => !embedded || LIST_TABS.includes(t.key));
  const tab = tabs.some((t) => t.key === asked) ? asked : "all";
  const choose = (key) => (onTab ? onTab(key) : setOwn(key));

  // ---------- Opening and going back ----------
  const listBox = useRef(null);
  const back = () => {
    const id = selected?.id;
    setSelected(null);
    setTimeout(() => listBox.current?.querySelector(`[data-conversation="${id}"]`)?.focus(), 0);
  };
  const [writing, setWriting] = useState(false);
  const notLive = status.data ? [status.data.texts === false && "texts", status.data.emails === false && "emails"].filter(Boolean).join(" and ") : "";
  const newButton = canWrite && !old && <Button onClick={() => setWriting(true)}><Icon name="edit" size="sm" />New message</Button>;

  // on a phone an open conversation has the screen to itself (Back returns); its reply box says when nothing is delivered
  const aside = selected && LIST_TABS.includes(tab) ? "tw:max-lg:hidden" : "";
  const tabBox = useRef(null);
  useEffect(() => {   // the open tab is in view where the row scrolls sideways
    const box = tabBox.current, on = box?.querySelector('[role="tab"][data-state="active"]');
    if (on) box.scrollLeft += on.getBoundingClientRect().left - box.getBoundingClientRect().left - 16;
  }, [tab, tabs.length]);

  return (
    <div className="zv tw:flex tw:flex-col tw:gap-4">
      <div className={`tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3 ${aside}`}>
        {!embedded && <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Messages</h1><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Texts and emails with your {clients}</p></div>}
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          {LIST_TABS.includes(tab) && !old && <DateRangePicker range={range} today={today} onChange={setRange} wide={!oneColumn()} all />}
          {newButton}
        </div>
      </div>

      {notLive && (
        <Alert role="status" className={aside}><Icon name="schedule" /><AlertTitle className="tw:line-clamp-none">{notLive[0].toUpperCase() + notLive.slice(1)} aren't live yet</AlertTitle>
          <AlertDescription>Messages are kept here, but {notLive} don't reach your {clients} until Zella Voice turns sending on.</AlertDescription></Alert>
      )}
      {old && <Notice className={aside} icon="info">Search, dates, counts and replies start once Zella Voice finishes an update. You can read every conversation until then.</Notice>}
      {status.error && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={status.reload}>Try again</Button>}>Couldn't check whether texts and emails are live.</Notice>}

      <Tabs value={tab} onValueChange={choose} activationMode="manual" className="tw:min-w-0 tw:gap-4">
        <div ref={tabBox} className={`tw:-m-1 tw:max-w-full tw:overflow-x-auto tw:p-1 ${aside}`}>
          <TabsList aria-label="Messages" className="tw:h-auto!">
            {tabs.map((t) => <TabsTrigger key={t.key} value={t.key} className={TAB}>{t.label}{t.count && <span className="tw:rounded-full tw:bg-secondary tw:px-1.5 tw:text-xs tw:tabular-nums">{t.count}<span className="tw:sr-only"> {t.counts}</span></span>}</TabsTrigger>)}
          </TabsList>
        </div>
        <TabsContent value={tab} tabIndex={-1}>
          {tab === "suggested" ? <Card className="tw:gap-0 tw:py-0"><SuggestedTab drafts={drafts} clients={clients} receptionist={receptionist} userId={userId} workspace={workspace} canWrite={canWrite} onNotice={onNotice} /></Card>
            : tab === "failed" ? <Card className="tw:gap-0 tw:py-0"><SendingFailed workspace={workspace} refreshKey={refreshKey} onNotice={onNotice} /></Card> : (
              <>
                {problems && <Notice data-partial="messages" className="tw:mb-4" tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={retrySupport}>Try again</Button>}>{problems}</Notice>}
                <Card className="tw:grid tw:gap-0 tw:overflow-clip tw:py-0 tw:lg:h-[max(38rem,calc(100dvh-14rem))] tw:lg:grid-cols-[300px_minmax(0,1fr)] tw:xl:grid-cols-[340px_minmax(0,1fr)]">
                  <div className={`tw:min-h-0 tw:min-w-0 tw:flex-col tw:border-border tw:lg:flex tw:lg:border-e ${selected ? "tw:hidden" : "tw:flex"}`}>
                    <div className="tw:flex tw:flex-col tw:gap-2 tw:border-b tw:border-border tw:p-3 tw:[&_[data-slot=native-select-wrapper]]:w-full">
                      {!old && <InputGroup className="tw:min-h-[var(--zella-tap-min)]"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" value={search} onChange={(e) => setSearch(e.target.value)} aria-label="Search messages by name, phone or subject" placeholder="Search name or subject" /></InputGroup>}
                      <NativeSelect aria-label="Show" value={show} onChange={(e) => setShow(e.target.value)} className="tw:min-h-[var(--zella-tap-min)] tw:w-full">
                        <NativeSelectOption value="all">All conversations</NativeSelectOption>{!old && <NativeSelectOption value="unread">Unread{counts.unread ? ` (${counts.unread})` : ""}</NativeSelectOption>}<NativeSelectOption value="human">Needs a person{counts.waiting.all ? ` (${counts.waiting.all})` : ""}</NativeSelectOption>
                      </NativeSelect>
                    </div>
                    {list.status === "stale" && <div className="tw:p-3 tw:pb-0"><Notice tone="warning" icon="history" action={<Button variant="outline" size="sm" onClick={reload}>Try again</Button>}>Couldn't refresh just now. Showing the last list loaded.</Notice></div>}
                    <div ref={listBox} aria-busy={list.loading} className="tw:min-h-0 tw:flex-1 tw:overflow-y-auto">
                      {list.status === "loading" ? <div className="tw:px-3"><StateView state="loading" rows={6} /></div>
                        : list.status === "failed" ? <StateView state="error" title="Your messages didn't load" onRetry={reload} />
                        : !rows.length ? (filtered
                          ? <div className="tw:pb-6 tw:text-center"><StateView state="empty" title="No matches" detail="No conversation matches what you chose." /><Button variant="outline" onClick={() => { setSearch(""); setShow("all"); setRange(null); choose("all"); }}>Show all</Button></div>
                          : <div className="tw:pb-6 tw:text-center"><StateView state="empty" title="No messages yet" detail={`Texts and emails with your ${clients} show here. ${receptionist} replies when it can, and asks you when it can't.`} />{newButton}</div>)
                        : <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{rows.map((c) => <li key={c.id}><Row c={c} person={people.data?.[c.customer_id]} failed={Boolean(people.error)} active={selected?.id === c.id} preview={previews.data?.[c.id]} previewFailed={Boolean(previews.error)} tz={tz} receptionist={receptionist} nameOf={roster.nameOf} onOpen={() => setSelected({ id: c.id, row: c })} /></li>)}</ul>}
                    </div>
                    {list.data && (list.hasNext || list.page > 0) && (
                      <nav aria-label="Pages" className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:p-3">
                        <span className="tw:text-xs tw:text-muted-foreground">{old ? `Page ${list.page + 1}` : `${plural(list.total, "conversation")}, page ${list.page + 1} of ${Math.max(list.pages, list.page + 1)}`}</span>
                        <span className="tw:flex tw:gap-2"><Button variant="outline" size="sm" disabled={list.page === 0 || list.loading} onClick={list.prev}>Previous</Button><Button variant="outline" size="sm" disabled={!list.hasNext || list.loading} onClick={list.next}>Next</Button></span>
                      </nav>
                    )}
                  </div>
                  <div className={`tw:min-h-0 tw:min-w-0 tw:flex-col tw:lg:flex ${selected ? "tw:flex" : "tw:hidden"}`}>
                    {!selected ? <div className="tw:m-auto"><StateView state="empty" title="Choose a conversation" detail="Select one to read it, reply, assign it or add a note." /></div>
                      : !current ? <div className="tw:p-4"><Button variant="ghost" className="tw:lg:hidden" onClick={back}><Icon name="arrow_back" size="sm" />Back to the list</Button><StateView state={conversation.error ? "error" : "loading"} title="This conversation didn't load" onRetry={conversation.reload} /></div>
                      : <ConversationPane key={openKey} c={current} ready={ready} readError={conversation.error} onRetryRead={conversation.reload} person={people.data?.[current.customer_id] ?? null} personStatus={current.customer_id ? personStatus : "ok"}
                        workspace={workspace} userId={userId} roster={roster} integrations={integrations} live={status.data} receptionist={receptionist} clientWord={client} clientsWord={clients} canReply={!old} suggestions={suggestions} onSuggestion={drafts.reload} canWrite={canWrite} stopped={stopped} focusOnOpen={oneColumn()}
                        onChanged={refreshConversation} onListChanged={reload} onNotice={onNotice} onOpenPerson={onOpenPerson} onBack={back} onRetrySupport={retrySupport} />}
                  </div>
                </Card>
              </>
            )}
        </TabsContent>
      </Tabs>

      {canWrite && !old && <NewMessage open={writing} onOpenChange={setWriting} workspace={workspace} userId={userId} integrations={integrations} onRetryIntegrations={() => { if (connections.error) connections.reload(); }} client={client} clients={clients}
        onSent={(id) => { setWriting(false); onNotice("Message queued to send."); reload(); onChanged?.(); if (id) { if (!LIST_TABS.includes(tab)) choose("all"); setSelected({ id, row: null }); } }} />}
    </div>
  );
}

// One line of the list. Names only: a phone number never shows here.
function Row({ c, person, failed, active, preview, previewFailed, tz, receptionist, nameOf, onOpen }) {
  const [icon, word] = channelOf(c.channel);
  const name = listName(personName(person), { failed, linked: Boolean(c.customer_id) });
  const unread = isUnread(c), high = c.priority === "urgent" ? "Urgent" : c.priority === "high" ? "High" : null;
  const last = preview || (previewFailed ? "Preview unavailable" : c.subject || `${word} conversation`);
  return (
    <button type="button" data-conversation={c.id} aria-current={active ? "true" : undefined} onClick={onOpen}
      className="tw:flex tw:min-h-16 tw:w-full tw:items-start tw:gap-3 tw:px-4 tw:py-3 tw:text-left tw:outline-none tw:hover:bg-accent tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset tw:aria-[current=true]:bg-secondary">
      <PersonAvatar name={name} known={Boolean(person) && name !== "No name yet"} />
      <span className="tw:min-w-0 tw:flex-1">
        <span className="tw:flex tw:items-baseline tw:justify-between tw:gap-2"><span className={`tw:truncate ${unread ? "tw:font-semibold" : "tw:font-medium"}`}>{name}</span><time dateTime={c.at} className="tw:shrink-0 tw:text-xs tw:text-muted-foreground">{listTime(c.at, tz)}</time></span>
        <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-muted-foreground"><Icon name={icon} size="sm" /><span className="tw:sr-only">{word}: </span><span className="tw:truncate">{last}</span></span>
        <span className="tw:mt-1 tw:flex tw:flex-wrap tw:gap-1 tw:empty:hidden">
          {needsPerson(c) && <StatusBadge tone="danger">Needs a person</StatusBadge>}
          {high && <StatusBadge tone={high === "Urgent" ? "danger" : "warning"}>{high}</StatusBadge>}
          {c.ai_handled && c.status !== "closed" && <StatusBadge>{`${receptionist} (AI)`}</StatusBadge>}
          {c.status === "closed" && <StatusBadge>Closed</StatusBadge>}
          {c.assigned_to && <StatusBadge>{nameOf[c.assigned_to] ?? "Team member"}</StatusBadge>}
        </span>
      </span>
      {unread && <span role="img" aria-label="Unread" className="tw:mt-2 tw:size-2.5 tw:shrink-0 tw:rounded-full tw:bg-primary" />}
    </button>
  );
}
