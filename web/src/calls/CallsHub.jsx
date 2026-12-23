// Calls: one page with one title and tabs (owner approved 22 Dec 2026; D-353, ARCHITECTURE 18.4b). All, Missed, Needs
// attention, Callbacks and Transcripts keep the addresses they always had; an open call is in the address (?call=), so
// the browser's Back returns to the list where it was left.
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Icon } from "@/Icon";
import { CallbacksPage } from "../BusinessCallbacks";
import { useRoster } from "../BusinessLeads";
import { orThrow, useLoad } from "../BusinessShared";
import { todayInput } from "../businessTime";
import { DateRangePicker } from "../home/HomeCards";
import { useMatchMedia } from "../navigation/usePhoneLayout.js";
import { navigate, usePlace } from "../router";
import { supabase } from "../supabase";
import { AttentionList } from "./AttentionList";
import { CallList } from "./CallList";
import { CallSuggestions } from "./CallSuggestions";
import { CallView } from "./CallView";
import { LIST_TABS, callHref, callIn, tabHref, tabIn, tabsFor } from "./callsHub";
import { receptionistOf } from "./callWords";

// remembered for the visit, so the list doesn't ask for a missing function each time it opens
let searchMissing = false;
// On a phone the Calls page and the other tabs are drawn in different places: focus follows the tab that was chosen.
let focusTab = false;

export function CallsSection({ page, workspace, base, can, attention, lateCallbacks, refreshKey, onNotice, onOpenPerson, onChanged, onBook }) {
  const { path, search } = usePlace();
  const tab = tabIn(path, page, search, base), callId = callIn(path, page, search, base), shown = path.replace(/\/+$/, "") === `${base}/${page}`;
  const [bump, setBump] = useState(0);
  const [range, setRange] = useState(null);   // null: all dates
  const [basic, setBasic] = useState(searchMissing);
  const onBasic = useCallback(() => { searchMissing = true; setBasic(true); }, []);
  const wide = useMatchMedia("(min-width: 1024px)");
  const roster = useRoster(workspace);
  const receptionist = receptionistOf(workspace);
  const refresh = refreshKey + bump;
  const changed = () => { setBump((n) => n + 1); onChanged?.(); };
  const canCalls = can("calls");
  // counted by the server over every missed call; a failed count shows no number rather than a wrong one
  const missed = useLoad(async () => (canCalls ? Number(orThrow(await supabase.rpc("zella_calls_page", { p_business_id: workspace.id, p_filter: "missed", p_transcripts_only: false, p_limit: 1, p_after: null })).missed_open) || 0 : 0), [workspace.id, canCalls, refresh]);
  const tabs = tabsFor(can, { missed: missed.data, attention, callbacks: lateCallbacks });

  const list = useRef(null);
  const left = useRef(null);   // the call opened from the list, and where the list was
  const openCall = (id) => { const at = { id, scroll: window.scrollY }; if (navigate(callHref(base, tab, id))) left.current = at; };
  const back = () => (left.current ? window.history.back() : navigate(tabHref(base, tab), { replace: true }));
  const before = useRef(callId);
  useLayoutEffect(() => {
    if (before.current === callId || !shown) return;
    const from = before.current;
    before.current = callId;
    if (callId) { window.scrollTo({ top: 0, behavior: "instant" }); return; }
    const at = left.current;
    left.current = null;
    window.scrollTo({ top: at?.scroll ?? 0, behavior: "instant" });
    (list.current?.querySelector(`[data-call="${at?.id ?? from}"]`) ?? list.current?.querySelector('[role="tab"][aria-selected="true"]'))?.focus({ preventScroll: true });
  }, [callId, shown]);
  const go = (id) => { focusTab = true; if (!navigate(tabHref(base, id))) focusTab = false; };
  useEffect(() => {
    if (!shown) return undefined;
    const active = list.current?.querySelector('[role="tab"][aria-selected="true"]');
    if (!focusTab) return undefined;
    // after the browser has finished the press itself, which would move focus to the tab that was just hidden
    const timer = setTimeout(() => { focusTab = false; active?.focus({ preventScroll: true }); }, 0);
    return () => clearTimeout(timer);
  }, [tab, shown]);

  // on a phone the open tab is brought into view, again once the counts have made the row wider
  const counted = `${missed.loading}|${attention}|${lateCallbacks}`;
  useEffect(() => { if (shown) list.current?.querySelector('[role="tab"][aria-selected="true"]')?.scrollIntoView({ block: "nearest", inline: "center" }); }, [tab, shown, counted]);

  const shared = { workspace, refreshKey: refresh, onNotice, onOpenPerson };
  const onList = LIST_TABS.includes(tab);
  return (
    <>
      <div ref={list} hidden={Boolean(callId)}>
        <Tabs value={tab} onValueChange={go} activationMode="manual" className="zv tw:gap-6">
          <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
            <div>
              <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Calls</h1>
              <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Every call {receptionist} and your team handled</p>
            </div>
            {onList && (
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                {!basic && <DateRangePicker all range={range} today={todayInput(workspace.timezone)} onChange={setRange} wide={wide} />}
                {["owner", "admin"].includes(workspace.role) && <Button onClick={() => navigate(`${base}/settings/crm/export`)}><Icon name="download" size="sm" />Export</Button>}
              </div>
            )}
          </div>
          <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
            <div className="tw:overflow-x-auto tw:p-4">
              <TabsList aria-label="Calls" className="tw:h-auto!">
                {tabs.map((t) => (
                  <TabsTrigger key={t.id} value={t.id} className="tw:min-h-9 tw:pointer-coarse:min-h-[var(--zella-tap-min)]">
                    {t.label}{t.count > 0 && <Badge variant="secondary" className="tw:tabular-nums">{t.count}<span className="tw:sr-only"> {t.noun}</span></Badge>}
                  </TabsTrigger>
                ))}
              </TabsList>
            </div>
            <TabsContent value={tab} className="tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset">
              {onList && <CallList {...shared} tab={tab} range={range} basic={basic} onBasic={onBasic} receptionist={receptionist} roster={roster} onOpen={openCall} hrefOf={(id) => callHref(base, tab, id)} />}
              {tab === "attention" && <AttentionList {...shared} waiting={attention} receptionist={receptionist} onOpen={openCall} onChanged={changed} />}
              {tab === "callbacks" && <CallbacksPage {...shared} onChanged={onChanged} />}
            </TabsContent>
          </Card>
          {tab === "all" && <CallSuggestions workspace={workspace} refreshKey={refresh} onNotice={onNotice} />}
        </Tabs>
      </div>
      {callId && <CallView key={callId} {...shared} id={callId} receptionist={receptionist} roster={roster} onBack={back} onChanged={changed} onBook={onBook} />}
    </>
  );
}
