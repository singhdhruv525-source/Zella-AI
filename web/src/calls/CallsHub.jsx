// Calls: one screen (owner approved 23 Dec 2026; D-367, ARCHITECTURE 18.4b). One row on top, the list on the left and the open call beside it,
// each scrolling by itself. Under 1024 wide the list comes first and a call opens over it. Every address the four old pages had still works,
// and what is open is in the address, so a link opens it and Back returns to the list where it was left.
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuCheckboxItem, DropdownMenuContent, DropdownMenuLabel, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { useRoster } from "../BusinessLeads";
import { useLoad } from "../BusinessShared";
import { NewCallbackModal } from "../BusinessWork";
import { todayInput } from "../businessTime";
import { DateRangePicker } from "../home/HomeCards";
import { countOf } from "../home/useCard";
import { useMatchMedia } from "../navigation/usePhoneLayout.js";
import { useStopped } from "../paymentStopContext";
import { receptionistName } from "../receptionistName";
import { navigate, usePlace } from "../router";
import { supabase } from "../supabase";
import { CallList } from "./CallList";
import { CallSuggestions } from "./CallSuggestions";
import { CallView } from "./CallView";
import { SpamList, TO_CHECK, spamCalls } from "./SpamList";
import { TODO_SHOW, TodoList } from "./TodoList";
import { filtersOn, itemHref, listHref, missingFunction, openIn, viewHref, viewIn, viewsFor } from "./callsHub";

// remembered for the visit, so a missing function isn't asked for again each time
let searchMissing = false, markKnown = null;
// On a phone the Calls page and its old addresses are drawn in different places: focus follows the choice that was made.
let focusView = false;
// Whether the last choice was made with the keyboard: only then does the chosen word show the focus ring, so a click never draws a box.
let byKeyboard = false;
const idOf = (t) => t?.call ?? t?.callback ?? null;

// The Filters button. choices: [[key, label]]; extra: a switch beside them
function Filters({ choices, value, onChange, extra }) {
  const on = Number(value !== choices[0][0]) + Number(Boolean(extra?.on));
  return (
    <DropdownMenu modal={false}>
      <DropdownMenuTrigger asChild><Button variant="outline" aria-label={`Filters${on ? `, ${on} on` : ""}`}><Icon name="filter_list" size="sm" /><span aria-hidden="true" className="tw:max-sm:hidden">Filters</span>{on > 0 && <Badge variant="secondary" aria-hidden="true">{on}</Badge>}</Button></DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="zv">
        <DropdownMenuLabel>Show</DropdownMenuLabel>
        <DropdownMenuRadioGroup value={value} onValueChange={onChange}>{choices.map(([key, label]) => <DropdownMenuRadioItem key={key} value={key} className="tw:min-h-[var(--zella-tap-min)]">{label}</DropdownMenuRadioItem>)}</DropdownMenuRadioGroup>
        {extra && <><DropdownMenuSeparator /><DropdownMenuCheckboxItem checked={extra.on} onCheckedChange={extra.set} className="tw:min-h-[var(--zella-tap-min)]">{extra.label}</DropdownMenuCheckboxItem></>}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

export function CallsSection({ page, workspace, base, can, todo, refreshKey, onNotice, onOpenPerson, onChanged, onBook }) {
  const { path, search: query } = usePlace(), businessId = workspace.id, tz = workspace.timezone;
  const shown = path.replace(/\/+$/, "") === `${base}/${page}`;
  const view = viewIn(path, page, query, base), linked = openIn(path, page, query, base), linkedId = idOf(linked);
  const [bump, setBump] = useState(0);
  const [range, setRange] = useState(null);   // null: all dates
  const [text, setText] = useState("");
  const [show, setShow] = useState("open");   // To do: who waits, or what is behind it
  const [filter, setFilter] = useState("all");
  const [transcripts, setTranscripts] = useState(null);   // null: as the address says (/transcripts)
  const [adding, setAdding] = useState(false);
  const [first, setFirst] = useState({ view: null, target: null });
  const [basic, setBasic] = useState(searchMissing);
  const [canMark, setCanMark] = useState(markKnown === true);
  const onBasic = useCallback(() => { searchMissing = true; setBasic(true); }, []);
  const wide = useMatchMedia("(min-width: 1024px)"), stopped = useStopped();
  const roster = useRoster(workspace), receptionist = receptionistName(workspace);
  const refresh = refreshKey + bump;
  const changed = () => { setBump((n) => n + 1); onChanged?.(); };
  const withTranscripts = can("transcripts") && (transcripts ?? page === "transcripts");
  useEffect(() => { setTranscripts(null); }, [page]);

  const canSpam = can("spam") && can("calls") && ["owner", "admin", "manager"].includes(workspace.role);
  const spam = useLoad(async () => (canSpam ? countOf(spamCalls(supabase.from("spam_incidents").select("id", { count: "exact", head: true }), businessId, TO_CHECK)) : 0), [businessId, canSpam, refresh]);
  // is Mark as spam on the server (sql/zella_call_mark_spam.sql)? Asked once, with nothing to mark: the function refuses that, a missing one says so
  useEffect(() => {
    if (!canSpam || markKnown !== null) return undefined;
    let live = true;
    supabase.rpc("zella_call_mark_spam", { p_call_id: null, p_spam: null }).then(({ error }) => { markKnown = Boolean(error) && /BAD_INPUT/.test(error.message ?? ""); if (!markKnown && !missingFunction(error)) markKnown = null; if (live) setCanMark(markKnown === true); });
    return () => { live = false; };
  }, [canSpam, refresh]);
  const views = viewsFor(can, { todo: todo.rows?.length, spam: spam.data });

  // ---------- what is open ----------
  // beside the list, the first of it is open until someone chooses; on a phone only what the address names
  const firstOf = `${view}|${show}`;
  const onFirst = useCallback((target) => setFirst({ view: firstOf, target }), [firstOf]);
  const target = linked ?? (wide && first.view === firstOf ? first.target : null);
  const over = Boolean(linked) && !wide;   // a call open over the list
  const box = useRef(null), left = useRef(null);   // the item opened from the list, and where the list was
  const hrefOf = (t) => itemHref(`${base}/${page}`, query, t);
  const isOpen = (t) => idOf(t) === idOf(target);
  const open = (t) => {
    const at = left.current ?? { id: idOf(t), scroll: window.scrollY };
    // beside the list, going from one call to the next is one step back, not many
    if (navigate(hrefOf(t), { replace: wide && Boolean(linked) })) left.current = wide ? { ...at, id: idOf(t) } : at;
  };
  const back = () => (left.current ? window.history.back() : navigate(listHref(`${base}/${page}`, query), { replace: true }));
  const before = useRef(linkedId);
  useLayoutEffect(() => {
    if (before.current === linkedId || !shown) return;
    const from = before.current;
    before.current = linkedId;
    if (linkedId) { if (!wide) window.scrollTo({ top: 0, behavior: "instant" }); return; }
    const at = left.current;
    left.current = null;
    if (!wide) window.scrollTo({ top: at?.scroll ?? 0, behavior: "instant" });
    (box.current?.querySelector(`[data-item="${at?.id ?? from}"]`) ?? box.current?.querySelector('[role="tab"][aria-selected="true"]'))?.focus({ preventScroll: true });
  }, [linkedId, shown, wide]);

  const [ring, setRing] = useState(byKeyboard);
  const go = (id) => { focusView = true; left.current = null; setText(""); setShow("open"); if (!navigate(viewHref(base, id, can))) focusView = false; };
  useEffect(() => {
    if (!shown) return undefined;
    const active = box.current?.querySelector('[role="tab"][aria-selected="true"]');
    if (!focusView) return undefined;
    // after the browser has finished the press itself, which would move focus to the choice that was just hidden
    const timer = setTimeout(() => { focusView = false; active?.focus({ preventScroll: true }); }, 0);
    return () => clearTimeout(timer);
  }, [view, shown]);
  // on a phone the open choice is brought into view, again once the counts have made the row wider
  const counted = `${todo.rows?.length}|${spam.data}`;
  useEffect(() => { if (shown) box.current?.querySelector('[role="tab"][aria-selected="true"]')?.scrollIntoView({ block: "nearest", inline: "center" }); }, [view, shown, counted]);

  const list = { businessId, tz, refreshKey: refresh, receptionist, hrefOf, isOpen, onOpen: open, onFirst };
  const calls = view === "all" || view === "missed", searchable = calls ? !basic : view === "todo" && show === "open";
  return (
    <div className="zv tw:flex tw:flex-col tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:lg:-mx-6 tw:lg:-mt-4 tw:lg:-mb-10 tw:lg:h-[max(36rem,calc(100dvh-6rem))] tw:lg:overflow-hidden">
      <Tabs ref={box} value={view} onPointerDownCapture={() => { byKeyboard = false; setRing(false); }} onKeyDownCapture={() => { byKeyboard = true; setRing(true); }} onValueChange={go} activationMode="manual" className="tw:min-h-0 tw:flex-1 tw:gap-0">
        {/* the title and its buttons, then the choices as plain words with a line under the open one, no box around them (owner, 23 Dec 2026) */}
        <div hidden={over} className={over ? undefined : "tw:flex tw:shrink-0 tw:flex-col tw:border-b tw:border-border tw:px-4 tw:pt-3"}>
          <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-4">
            <h1 className="tw:m-0 tw:text-xl tw:font-bold">Calls</h1>
            <div className="tw:flex tw:flex-wrap tw:justify-end tw:gap-2">
              {calls && !basic && <DateRangePicker all range={range} today={todayInput(tz)} onChange={setRange} wide={wide} />}
              {view === "all" && <Filters choices={filtersOn(basic)} value={filtersOn(basic).some(([k]) => k === filter) ? filter : "all"} onChange={setFilter} extra={can("transcripts") && { label: "With a transcript or recording", on: withTranscripts, set: setTranscripts }} />}
              {view === "todo" && <Filters choices={TODO_SHOW.filter(([k]) => k !== "handled" || can("calls"))} value={show} onChange={(v) => { setShow(v); left.current = null; if (linked) navigate(listHref(`${base}/${page}`, query), { replace: true }); }} />}
              {view === "todo" && !stopped && workspace.role !== "viewer" && <Button variant="outline" aria-label="Add callback" onClick={() => setAdding(true)}><Icon name="add_call" size="sm" /><span aria-hidden="true" className="tw:max-xl:hidden">Add callback</span></Button>}
              {calls && ["owner", "admin"].includes(workspace.role) && <Button variant="outline" aria-label="Export" onClick={() => navigate(`${base}/settings/crm/export`)}><Icon name="download" size="sm" /><span aria-hidden="true" className="tw:max-xl:hidden">Export</span></Button>}
            </div>
          </div>
          <div className="tw:-mx-4 tw:-mb-px tw:overflow-x-auto tw:px-4">
            <TabsList variant="line" aria-label="Calls to show" className="tw:h-auto! tw:gap-6 tw:border-0 tw:p-0">
              {views.map((v) => (
                <TabsTrigger key={v.id} value={v.id} className={`tw:min-h-[var(--zella-tap-min)] tw:flex-none tw:rounded-[var(--zella-radius-sm)] tw:border-0 tw:-mx-2 tw:px-2 tw:outline-none! tw:data-[state=active]:bg-transparent! tw:after:inset-x-2! tw:after:bottom-0! tw:after:bg-[var(--zella-live)] ${ring ? "tw:focus-visible:ring-2! tw:focus-visible:ring-inset" : "tw:focus-visible:ring-0!"}`}>
                  {v.label}{v.count > 0 && <Badge variant="secondary" className="tw:tabular-nums">{v.count}<span className="tw:sr-only"> {v.noun}</span></Badge>}
                </TabsTrigger>
              ))}
            </TabsList>
          </div>
        </div>
        <div className="tw:flex tw:min-h-0 tw:flex-1">
          <TabsContent value={view} hidden={over} tabIndex={-1} className={over ? undefined : "tw:flex tw:min-h-0 tw:w-full tw:min-w-0 tw:flex-col tw:gap-3 tw:p-3 tw:lg:w-80 tw:lg:flex-none tw:lg:overflow-y-auto tw:lg:border-e tw:lg:border-border tw:xl:w-96"}>
            {searchable && (
              <InputGroup className="tw:min-h-[var(--zella-tap-min)] tw:shrink-0">
                <InputGroupInput type="search" value={text} onChange={(e) => setText(e.target.value)} enterKeyHint="search" aria-label={view === "todo" ? "Search who is waiting" : "Search calls"} placeholder={view === "all" && withTranscripts ? "Search name or what was said" : "Search name or what they asked"} />
                <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
              </InputGroup>
            )}
            {view === "todo" && <TodoList {...list} show={show} todo={todo} search={text} onShowOpen={() => setShow("open")} />}
            {view === "all" && <CallSuggestions workspace={workspace} refreshKey={refresh} onNotice={onNotice} />}
            {calls && <CallList key={view} {...list} view={view} search={text} range={range} filter={filter} transcripts={withTranscripts} basic={basic} onBasic={onBasic} nameOf={roster.nameOf} onClear={() => { setText(""); setFilter("all"); setTranscripts(false); setRange(null); }} />}
            {view === "spam" && <SpamList {...list} />}
          </TabsContent>
          {target ? <CallView key={idOf(target)} target={target} wide={wide} auto={!linked} workspace={workspace} refreshKey={refresh} receptionist={receptionist} roster={roster} stop={todo.stop} spamHere={view === "spam"} canSpam={canSpam} canMark={canMark}
            hrefOf={hrefOf} onBack={back} onOpen={open} onChanged={changed} onNotice={onNotice} onOpenPerson={onOpenPerson} onBook={onBook} />
            : wide && <div className="tw:grid tw:flex-1 tw:place-items-center"><StateView state="empty" title="Nothing open" detail="Choose a call from the list to see it here." /></div>}
        </div>
      </Tabs>
      {adding && <NewCallbackModal workspace={workspace} onClose={() => setAdding(false)} onSaved={(m) => { setAdding(false); onNotice(m); changed(); }} />}
    </div>
  );
}
