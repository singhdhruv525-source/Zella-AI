import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { DropdownMenu, DropdownMenuContent, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuCheckboxItem, DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { personName } from "../BusinessUI";
import { explain, loadPeople, plural, useLoad } from "../BusinessShared";
import { useRoster } from "../BusinessLeads";
import { makeTerm } from "../businessWorkspace";
import { todayInput } from "../businessTime";
import { supportProblems } from "../crm/inbox";
import { useServerPages, useSettled } from "../crm/paging";
import { DateRangePicker } from "../home/HomeCards";
import { rangeBounds } from "../home/homeReads";
import { useMatchMedia } from "../navigation/usePhoneLayout.js";
import { useStopped } from "../paymentStopContext";
import { navigate, usePlace } from "../router";
import { supabase } from "../supabase";
import { ConversationPane } from "./ConversationPane";
import { CHANNELS, LIST_TABS, channelOf, draftKey, isUnread, listName, listTime, openRow, pageTab, readDraft, rowBadge, saveDraft, sentWords, tabsFor } from "./messageModel";
import { receptionistName } from "../receptionistName";
import { NewMessage } from "./NewMessage";
import { notThereYet, readOldList } from "./oldList";
import { AskAgain, FailedActions, useFailed } from "./SendingFailed";
import { SuggestionCard } from "./Suggested";

// Messages (D-353, D-369, owner approved 23 Dec 2026): the Calls layout. The title and its buttons, the choices as plain words with a
// line, the list on the left and the open conversation on the right; on a phone the conversation takes the list's place. Four addresses
// open it (/app/inbox, /messages, /drafts, /failed); page, list and onTab come from the shell, so a choice has its address. embedded:
// inside Settings, which has its own title. Callers give it the business as its key, so nothing of one business is left on another's page.
const PAGE = 50;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TAB = "tw:min-h-[var(--zella-tap-min)] tw:flex-none tw:rounded-[var(--zella-radius-sm)] tw:border-0 tw:-mx-2 tw:px-2 tw:outline-none! tw:data-[state=active]:bg-transparent! tw:after:inset-x-2! tw:after:bottom-0! tw:after:bg-[var(--zella-live)]";
const MENU_ITEM = "tw:min-h-[var(--zella-tap-min)]";

export function MessagesPage({ workspace, userId, page, list: chosen, onTab, refreshKey, onNotice, onOpenPerson, onChanged, callHref, onOpenCall, onBook, onPlans, embedded = false }) {
  const [own, setOwn] = useState("todo");
  const [old, setOld] = useState(false);   // the database doesn't have this page's functions yet (oldList.js)
  const receptionist = receptionistName(workspace);
  const term = makeTerm(workspace);
  const client = term("customer").toLowerCase(), clients = term("customers").toLowerCase();
  const tz = workspace.timezone, today = todayInput(tz);
  const stopped = useStopped();
  const canWrite = workspace.role !== "viewer" && !stopped;
  const roster = useRoster(workspace);

  const asked = onTab ? pageTab(page, chosen) : own;
  const [lastList, setLastList] = useState("todo");   // the list keeps its place while another choice is open
  const view = LIST_TABS.includes(asked) ? asked : lastList;
  if (view !== lastList) setLastList(view);
  const wide = useMatchMedia("(min-width: 1024px)");

  // ---------- The list: found, filtered, counted and paged by the server ----------
  const [channel, setChannel] = useState("all");
  const [unread, setUnread] = useState(false);
  const show = view === "all" ? (unread ? "unread" : "all") : view;
  const [search, setSearch] = useState("");
  const [range, setRange] = useState(null);   // null: any time, so nobody who still waits is hidden by a date
  const words = useSettled(search.trim());
  const bounds = range && view === "all" ? rangeBounds(range, tz) : null;
  const list = useServerPages(...(old ? ["conversations", { business: workspace.id, channel, show }, PAGE, { read: (args, limit, after) => readOldList(supabase, args, limit, after) }] : ["zella_messages_page", { p_business_id: workspace.id, p_channel: channel, p_show: show, p_search: words || null,
    p_from: bounds?.start.toISOString() ?? null, p_to: bounds?.end.toISOString() ?? null }, PAGE]));   // To do is never narrowed by days: nobody who waits is hidden
  if (!old && notThereYet(list.code)) setOld(true);
  const { reload } = list;
  useEffect(() => { if (refreshKey) reload(); }, [refreshKey, reload]);
  // the tabs' counts stay while a new filter loads
  const [counts, setCounts] = useState({ from: null, waiting: {}, unread: 0, spam: 0, social: false });
  if (list.data && list.data !== counts.from) setCounts({ from: list.data, waiting: list.data.waiting ?? {}, unread: list.data.unread ?? 0, spam: list.data.spam ?? 0, social: Boolean(list.data.has_social) });
  const rows = list.rows.map((r) => ({ ...r.row, at: r.at }));
  const filtered = Boolean(words || (view === "all" && (range || unread)) || channel !== "all");

  const [picked, setSelected] = useState(null);   // { id, row: the list's copy, or null for one just started; draft, failed: opened from those lists }
  // ---------- What the receptionist suggests, and what couldn't be sent ----------
  const canSuggest = ["owner", "admin", "manager", "staff"].includes(workspace.role), canFail = ["owner", "admin", "manager"].includes(workspace.role);
  const drafts = useLoad(async () => {
    if (!canSuggest) return [];
    const { data, error } = await supabase.rpc("zella_list_drafts", { p_business_id: workspace.id });
    if (error) throw error;
    return data ?? [];
  }, [workspace.id, refreshKey, canSuggest]);
  const failed = useFailed(workspace, refreshKey, onNotice, canFail);

  // ---------- The choices on top ----------
  const tabs = tabsFor({ role: workspace.role, todo: counts.waiting.all, suggested: drafts.data?.length, failed: failed.rows.length, spam: counts.spam, basic: old })
    .filter((t) => !embedded || LIST_TABS.includes(t.key));
  const tab = tabs.some((t) => t.key === asked) ? asked : "todo";
  const choose = (key) => { setSelected(null); (onTab ? onTab(key) : setOwn(key)); };

  // the open list's rows, whichever it is. key: what it is known by; open: what a press opens
  const items = tab === "suggested" ? (drafts.data ?? []).map((d) => ({ key: `draft-${d.id}`, id: d.conversation_id ?? null, row: null, draft: d }))
    : tab === "failed" ? failed.rows.map((r) => ({ key: r.key, id: r.conversation_id ?? null, row: null, failed: r }))
    : rows.map((c) => ({ key: c.id, id: c.id, row: c }));
  // beside the list, the first of it is open until someone chooses; that alone never marks it read
  const auto = !picked, selected = picked ?? (wide && list.status !== "loading" ? items[0] ?? null : null);

  // ---------- The open conversation, kept when the list moves on ----------
  const openKey = `${workspace.id}:${selected?.id ?? ""}`;
  const conversation = useLoad(async () => {
    if (!selected?.id) return null;
    const res = await supabase.from("conversations").select("*").eq("business_id", workspace.id).eq("id", selected.id).maybeSingle();
    if (res.error) throw res.error;
    if (!res.data) throw new Error("Conversation unavailable.");
    return { key: openKey, row: res.data };
  }, [openKey, refreshKey]);
  const read = conversation.data?.key === openKey ? conversation.data.row : null;
  const [kept, setKept] = useState({ key: openKey, row: null });
  const newest = openRow(kept.key === openKey ? kept.row : null, read, rows.find((r) => r.id === selected?.id));
  if (kept.key !== openKey || kept.row !== newest) setKept({ key: openKey, row: newest });
  const current = selected?.id ? newest ?? selected.row : null;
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
  const peopleIds = [...new Set([...rows.map((r) => r.customer_id), ...failed.rows.map((r) => r.customer_id), current?.customer_id, selected?.failed?.customer_id].filter(Boolean))].sort();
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

  const suggestions = !current ? [] : (drafts.data ?? []).filter((d) => (d.conversation_id ? d.conversation_id === current.id : d.customer_id === current.customer_id && ["sms", "email"].includes(current.channel)));
  const ai = useLoad(async () => {
    const res = await supabase.rpc("zella_messages_ai", { p_business_id: workspace.id });
    if (res.error) return null;   // unknown: nothing is offered, and nothing is handed back
    return res.data;
  }, [workspace.id, refreshKey]);

  // ---------- Opening and going back ----------
  const listBox = useRef(null);
  const back = () => {
    const key = picked?.key ?? picked?.id;
    setSelected(null);
    setTimeout(() => listBox.current?.querySelector(`[data-item="${key}"]`)?.focus(), 0);
  };
  const [writing, setWriting] = useState(false);
  // opened from elsewhere, a task for one: ?open= a conversation, ?to= a new message to someone. The address then goes back to the page's own.
  const place = usePlace();
  useEffect(() => {
    if (embedded || !/\/(inbox|messages)$/.test(place.path)) return;
    const q = new URLSearchParams(place.search), id = q.get("open"), to = q.get("to");
    if (!UUID.test(id ?? to ?? "")) return;
    navigate(place.path, { replace: true, force: true });
    if (id) { setSelected({ key: id, id, row: null }); return; }
    loadPeople([to]).then((found) => {
      if (!found[to]) return onNotice("This customer record no longer exists.");
      const key = draftKey(userId, workspace.id, "new"), before = readDraft(key);
      // a message still being sent, or half written to someone else, is never turned to another person
      if (before.state || (before.customer && before.customer !== to && before.body?.trim())) onNotice("You have an unfinished message. Send it or change the recipient first.");
      else saveDraft(key, { customer: to, name: listName(personName(found[to])), channel: null, error: "" });
      setWriting(true);
    }).catch((err) => onNotice(explain(err)));
  }, [place.path, place.search]);   // eslint-disable-line react-hooks/exhaustive-deps
  const notLive = status.data ? [status.data.texts === false && "texts", status.data.emails === false && "emails"].filter(Boolean).join(" and ") : "";
  const newButton = canWrite && !old && <Button aria-label="New message" onClick={() => setWriting(true)}><Icon name="edit" size="sm" /><span aria-hidden="true" className="tw:max-sm:hidden">New message</span></Button>;
  // a text that failed, by email instead: the new message opens with the person chosen, and the server checks they agreed to emails
  const emailInstead = (r) => { const p = people.data?.[r.customer_id]; saveDraft(draftKey(userId, workspace.id, "new"), { customer: r.customer_id, name: listName(personName(p)), channel: "email", error: "" }); setWriting(true); };
  const canEmail = (r) => { const p = people.data?.[r.customer_id]; return canWrite && !old && r.channel === "sms" && !r.unknown && Boolean(p?.email) && !p.do_not_email && !p.do_not_contact; };

  const over = Boolean(picked) && !wide;   // a conversation open over the list
  const tabBox = useRef(null);
  useEffect(() => {   // the open choice is in view where the row scrolls sideways
    const box = tabBox.current, on = box?.querySelector('[role="tab"][data-state="active"]');
    if (on) box.scrollLeft += on.getBoundingClientRect().left - box.getBoundingClientRect().left - 16;
  }, [tab, tabs.length]);
  const [ring, setRing] = useState(false);   // the focus ring only for the keyboard, so a click never draws a box (owner, 23 Dec 2026)

  const main = LIST_TABS.includes(tab), filters = Number(channel !== "all") + Number(view === "all" && unread);
  const source = tab === "suggested" ? { status: drafts.data ? (drafts.error ? "stale" : "ok") : drafts.error ? "failed" : "loading", reload: drafts.reload }
    : tab === "failed" ? { status: failed.loaded ? (failed.error ? "stale" : "ok") : failed.error ? "failed" : "loading", reload: failed.reload } : list;
  const EMPTY = {
    todo: ["No open items", `When one of your ${clients} needs a reply, the conversation appears here.`], all: ["No messages yet", `Texts and emails with your ${clients} appear here.`],
    spam: ["No spam", "Suspected spam messages appear here for review."], suggested: ["No suggestions", `Replies ${receptionist} suggests appear here until they are sent.`],
    failed: ["No failed messages", "All messages in the last 7 days were sent."],
  };
  const named = (id) => listName(personName(people.data?.[id]), { failed: Boolean(people.error), linked: Boolean(id) });
  const drawn = items.map((item) => ({ ...item, ...(item.draft ? { group: "Pending", name: listName(item.draft.customer), what: item.draft.body, at: item.draft.created_at, icon: "auto_awesome", word: item.draft.reason || "Suggested reply", badge: ["Not sent yet", "info"] }
    : item.failed ? { group: "Last 7 days", name: named(item.failed.customer_id), what: `${item.failed.label}: ${failed.why(item.failed)}`, at: item.failed.at || item.failed.due_at, icon: channelOf(item.failed.channel)[0], word: channelOf(item.failed.channel)[1], badge: item.failed.unknown ? ["Delivery unknown", "warning"] : ["Not sent", "danger"] }
    : (() => { const c = item.row, [icon, word] = channelOf(c.channel); return {
      group: tab === "todo" ? (c.handover_at ? "Needs a person" : "Waiting for a reply") : tab === "spam" ? (c.spam === "review" ? "Needs review" : "Spam") : "", name: named(c.customer_id), at: tab === "todo" ? c.last_inbound_at ?? c.at : c.at, icon, word,
      what: previews.data?.[c.id] || (previews.error ? "No preview available" : c.subject || `${word} conversation`), unread: isUnread(c), badge: rowBadge(c, { receptionist, assignee: roster.nameOf[c.assigned_to] }) }; })()) }));
  const groups = [...new Set(drawn.map((d) => d.group))].map((title) => [title, drawn.filter((d) => d.group === title)]);
  const isOpen = (item) => (selected?.key ?? selected?.id) === item.key;
  const failedNow = selected?.failed && failed.rows.find((r) => r.key === selected.failed.key);
  const failedBox = failedNow && (
    <section aria-label="Not sent" className="tw:flex tw:shrink-0 tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-3 tw:text-sm">
      <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">{failedNow.label}<StatusBadge tone={failedNow.unknown ? "warning" : "danger"}>{failedNow.unknown ? "Delivery unknown" : "Not sent"}</StatusBadge></p>
      <p className="tw:m-0">{failed.why(failedNow)}. {listTime(failedNow.at || failedNow.due_at, tz)}</p>
      <FailedActions r={failedNow} failed={failed} extra={canEmail(failedNow) && <Button onClick={() => emailInstead(failedNow)}>Send an email instead</Button>} />
    </section>
  );

  return (
    <div className={`zv tw:flex tw:flex-col tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card ${embedded ? "tw:lg:h-[40rem]" : "tw:lg:-mx-6 tw:lg:-mt-4 tw:lg:-mb-10 tw:lg:h-[max(36rem,calc(100dvh-6rem))] tw:lg:[.ba-content:has(.ba-banner)_&]:h-[max(36rem,calc(100dvh-11.5rem))]"} tw:lg:overflow-hidden`}>
      <Tabs value={tab} onPointerDownCapture={() => setRing(false)} onKeyDownCapture={() => setRing(true)} onValueChange={choose} activationMode="manual" className="tw:min-h-0 tw:min-w-0 tw:flex-1 tw:gap-0">
        <div hidden={over} className={over ? undefined : "tw:flex tw:shrink-0 tw:flex-col tw:border-b tw:border-border tw:px-4 tw:pt-3"}>
          <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-4">
            {embedded ? <span /> : <h1 className="tw:m-0 tw:text-xl tw:font-bold">Messages</h1>}
            <div className="tw:flex tw:flex-wrap tw:justify-end tw:gap-2">
              {tab === "all" && !old && <DateRangePicker range={range} today={today} onChange={setRange} wide={wide} all />}
              {main && (
                <DropdownMenu modal={false}>
                  <DropdownMenuTrigger asChild><Button variant="outline" aria-label={`Filters${filters ? `, ${filters} on` : ""}`}><Icon name="filter_list" size="sm" /><span aria-hidden="true" className="tw:max-sm:hidden">Filters</span>{filters > 0 && <Badge variant="secondary" aria-hidden="true">{filters}</Badge>}</Button></DropdownMenuTrigger>
                  <DropdownMenuContent align="end" className="zv">
                    <DropdownMenuLabel>Show</DropdownMenuLabel>
                    <DropdownMenuRadioGroup value={channel} onValueChange={(v) => { setSelected(null); setChannel(v); }}>{CHANNELS.filter(([k]) => k !== "social" || counts.social || channel === "social").map(([k, l]) => <DropdownMenuRadioItem key={k} value={k} className={MENU_ITEM}>{l}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup>
                    {tab === "all" && !old && <><DropdownMenuSeparator /><DropdownMenuCheckboxItem checked={unread} onCheckedChange={(v) => { setSelected(null); setUnread(Boolean(v)); }} className={MENU_ITEM}>Only unread{counts.unread ? ` (${counts.unread})` : ""}</DropdownMenuCheckboxItem></>}
                  </DropdownMenuContent>
                </DropdownMenu>
              )}
              {newButton}
            </div>
          </div>
          <div ref={tabBox} className="tw:-mx-4 tw:-mb-px tw:overflow-x-auto tw:px-4">
            <TabsList variant="line" aria-label="Messages to show" className="tw:h-auto! tw:gap-6 tw:border-0 tw:p-0">
              {tabs.map((t) => <TabsTrigger key={t.key} value={t.key} className={`${TAB} ${ring ? "tw:focus-visible:ring-2! tw:focus-visible:ring-inset" : "tw:focus-visible:ring-0!"}`}>{t.label}{t.count > 0 && <Badge variant="secondary" className="tw:tabular-nums">{t.count > 99 ? "99+" : t.count}<span className="tw:sr-only"> {t.noun}</span></Badge>}</TabsTrigger>)}
            </TabsList>
          </div>
        </div>

        <div hidden={over} className={over ? undefined : "tw:flex tw:shrink-0 tw:flex-col tw:gap-2 tw:p-3 tw:pb-0 tw:empty:hidden"}>
          {notLive && <Alert role="status"><Icon name="schedule" /><AlertTitle className="tw:line-clamp-none">{notLive[0].toUpperCase() + notLive.slice(1)} aren't live yet</AlertTitle>
            <AlertDescription>Messages are kept here, but {notLive} don't reach your {clients} until Zella Voice turns sending on.</AlertDescription></Alert>}
          {old && <Notice icon="info">Search, dates, spam, counts and replies start once Zella Voice finishes an update. You can read every conversation until then.</Notice>}
          {status.error && <Notice tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={status.reload}>Try again</Button>}>Couldn't check whether texts and emails are live.</Notice>}
          {problems && <Notice data-partial="messages" tone="warning" icon="warning" action={<Button variant="outline" size="sm" onClick={retrySupport}>Try again</Button>}>{problems}</Notice>}
          {tab === "failed" && failed.problem && <Notice role="alert" tone="warning" icon="error">{failed.problem}</Notice>}
        </div>

        <div className="tw:flex tw:min-h-0 tw:flex-1">
          <TabsContent value={tab} hidden={over} tabIndex={-1} className={over ? undefined : "tw:flex tw:min-h-0 tw:w-full tw:min-w-0 tw:flex-col tw:gap-3 tw:p-3 tw:lg:w-80 tw:lg:flex-none tw:lg:overflow-y-auto tw:lg:border-e tw:lg:border-border tw:xl:w-96"}>
            {main && !old && <InputGroup className="tw:min-h-[var(--zella-tap-min)] tw:shrink-0"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" value={search} onChange={(e) => { setSelected(null); setSearch(e.target.value); }} aria-label="Search messages by name, phone or subject" placeholder="Search name, phone or subject" /></InputGroup>}
            {source.status === "stale" && <Notice tone="warning" icon="history" action={<Button variant="outline" size="sm" onClick={source.reload}>Try again</Button>}>Couldn't refresh just now. Showing the last list loaded.</Notice>}
            <div ref={listBox} aria-busy={main && list.loading} className="tw:flex tw:flex-col tw:gap-2">
              {source.status === "loading" ? <StateView state="loading" rows={6} />
                : source.status === "failed" ? <StateView state="error" title="Your messages didn't load" detail="Nothing was sent or changed." onRetry={source.reload} />
                : !items.length ? (main && filtered
                  ? <div className="tw:pb-6 tw:text-center"><StateView state="empty" title="No matches" detail="No conversation matches what you chose." /><Button variant="outline" onClick={() => { setSearch(""); setUnread(false); setRange(null); setChannel("all"); }}>Show all</Button></div>
                  : <StateView state="empty" title={EMPTY[tab][0]} detail={EMPTY[tab][1]} />)
                : groups.map(([title, of]) => (
                  <section key={title} aria-label={title || "Conversations"} className="tw:flex tw:flex-col tw:gap-2">
                    {title && <h2 className="tw:m-0 tw:mt-1 tw:px-1 tw:text-xs tw:font-semibold tw:text-muted-foreground">{title}</h2>}
                    <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">{of.map((d) => <li key={d.key}><Row d={d} tz={tz} active={isOpen(d)} onOpen={() => setSelected({ key: d.key, id: d.id, row: d.row, draft: d.draft, failed: d.failed })} /></li>)}</ul>
                  </section>
                ))}
            </div>
            {main && list.data && items.length > 0 && (tab === "todo" ? list.total > items.length && <p className="tw:m-0 tw:px-1 tw:text-xs tw:text-muted-foreground">The first {items.length} of {list.total.toLocaleString("en-US")}. The rest show as these are answered.</p>
              : (list.hasNext || list.page > 0) && (
                <nav aria-label="Pages" className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:px-1">
                  <span className="tw:text-xs tw:text-muted-foreground">{old ? `Page ${list.page + 1}` : `${plural(list.total, "conversation")}, page ${list.page + 1} of ${Math.max(list.pages, list.page + 1)}`}</span>
                  <span className="tw:flex tw:gap-2"><Button variant="outline" disabled={list.page === 0 || list.loading} onClick={list.prev}>Previous</Button><Button variant="outline" disabled={!list.hasNext || list.loading} onClick={list.next}>Next</Button></span>
                </nav>
              ))}
          </TabsContent>

          <div className={`tw:min-h-0 tw:min-w-0 tw:flex-1 tw:flex-col tw:lg:flex ${over ? "tw:flex" : "tw:hidden"}`}>
            {!selected ? <div className="tw:m-auto"><StateView state="empty" title="No conversation selected" detail="Select a conversation from the list." /></div>
              : !selected.id ? (   // a suggestion or a failed message whose person has no conversation yet
                <div className="tw:flex tw:flex-col tw:gap-3 tw:p-4">
                  <Button variant="ghost" className="tw:self-start tw:lg:hidden" onClick={back}><Icon name="arrow_back" size="sm" />Back to the list</Button>
                  {selected.draft && <SuggestionCard key={selected.draft.id} draft={selected.draft} receptionist={receptionist} userId={userId} workspace={workspace} canWrite={canWrite} onDone={() => { setSelected(null); drafts.reload(); }} onNotice={onNotice} />}
                  {selected.failed && <><h2 className="tw:m-0 tw:text-base tw:font-semibold">{named(selected.failed.customer_id)}</h2>{failedBox ?? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">This item is no longer available.</p>}</>}
                </div>
              )
              : !current ? <div className="tw:p-4"><Button variant="ghost" className="tw:lg:hidden" onClick={back}><Icon name="arrow_back" size="sm" />Back to the list</Button><StateView state={conversation.error ? "error" : "loading"} title="This conversation didn't load" onRetry={conversation.reload} /></div>
              : <ConversationPane key={openKey} c={current} ready={ready} readError={conversation.error} onRetryRead={conversation.reload} person={people.data?.[current.customer_id] ?? null} personStatus={current.customer_id ? personStatus : "ok"}
                workspace={workspace} userId={userId} roster={roster} integrations={integrations} live={status.data} receptionist={receptionist} clientWord={client} clientsWord={clients} canReply={!old} suggestions={suggestions} onSuggestion={drafts.reload} canWrite={canWrite} stopped={stopped} focusOnOpen={over} auto={auto}
                canSpam={!old && ["owner", "admin", "manager"].includes(workspace.role)} ai={ai.data} failed={failedBox} callHref={callHref} onOpenCall={onOpenCall} onBook={onBook} visitWord={term("appointment").toLowerCase()}
                onOffer={ai.data?.price && onPlans ? { price: new Intl.NumberFormat("en-US", { style: "currency", currency: ai.data.price.currency, minimumFractionDigits: ai.data.price.minor % 100 ? 2 : 0 }).format(ai.data.price.minor / 100), open: onPlans } : null}
                onChanged={refreshConversation} onListChanged={reload} onNotice={onNotice} onOpenPerson={onOpenPerson} onBack={back} onRetrySupport={retrySupport} />}
          </div>
        </div>
      </Tabs>

      <AskAgain failed={failed} />
      {canWrite && !old && <NewMessage open={writing} onOpenChange={setWriting} workspace={workspace} userId={userId} integrations={integrations} onRetryIntegrations={() => { if (connections.error) connections.reload(); }} client={client} clients={clients}
        onSent={(answer) => { const id = answer?.conversation_id; setWriting(false); onNotice(sentWords(answer, { what: "Message", tz: workspace.timezone, live: status.data?.texts })); reload(); onChanged?.(); if (id) { if (tab !== "all") choose("all"); setSelected({ key: id, id, row: null }); } }} />}
    </div>
  );
}

// One line of a list. Names only: a phone number never shows here.
function Row({ d, tz, active, onOpen }) {
  return (
    <button type="button" data-item={d.key} aria-current={active ? "true" : undefined} onClick={onOpen}
      className={`tw:flex tw:w-full tw:scroll-my-24 tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-md)] tw:border tw:p-3 tw:text-left tw:text-foreground tw:outline-none tw:hover:bg-secondary/60 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring ${active ? "tw:border-border tw:lg:border-primary tw:lg:bg-secondary" : "tw:border-border"}`}>
      <span className="tw:flex tw:items-baseline tw:justify-between tw:gap-2"><span className="tw:flex tw:min-w-0 tw:items-center tw:gap-2 tw:text-sm tw:font-semibold">{d.unread && <span role="img" aria-label="Unread" className="tw:size-2 tw:shrink-0 tw:rounded-full tw:bg-primary" />}<span className="tw:truncate">{d.name}</span></span><time dateTime={d.at} className="tw:shrink-0 tw:text-xs tw:text-muted-foreground">{listTime(d.at, tz)}</time></span>
      <span className="tw:line-clamp-1 tw:text-sm">{d.what}</span>
      <span className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-2 tw:gap-y-1"><span className="tw:flex tw:min-w-0 tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name={d.icon} size="sm" /><span className="tw:truncate">{d.word}</span></span><StatusBadge tone={d.badge[1]}>{d.badge[0]}</StatusBadge></span>
    </button>
  );
}
