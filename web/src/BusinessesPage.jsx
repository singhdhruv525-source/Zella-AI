// The admin Businesses list (/businesses). The database (zella_admin_businesses_page, one read) searches, filters,
// sorts and pages, and its totals are exact. A server without that function falls back to the edge action
// businesses_list, and an older one still to dashboard_data (businessList.js). Write
// buttons show only to roles with businesses.manage; the server checks the permission again on every save.
import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Icon } from "@/Icon";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";
import { humanize } from "./copy/labels";
import { friendlyError, Select, num, rpc } from "./admin/adminOps";
import { isCount } from "./admin/loadStatus";
import BusinessPreview from "./admin/spaces/BusinessPreview.jsx";
import IndustryFilterChips from "./admin/spaces/IndustryFilterChips.jsx";
import IndustryBadge from "./admin/spaces/IndustryBadge.jsx";
import LiveLight from "./admin/spaces/LiveLight.jsx";
import { displayIdentity } from "./admin/spaces/identity.js";
import { useSettled } from "./crm/paging";
import {
  EMPTY_FILTERS, PAGE_SIZE, PLAN_OPTIONS, SORT_OPTIONS, STAGE_OPTIONS, chosenStage, functionMissing, hasFilters, isUnknownAction, lastCallLabel, legacyFilters,
  legacyIgnores, legacyList, listRequest, listSummary, problemSummary, readList, stageChips, stageChipsNote, stageCell, unavailableNote, withResume, markResume,
} from "./businessList";
import { setupDone } from "./ownerFormat.js";
// The page is styled with the kit's classes; this stylesheet keeps only the pager rule other admin pages still use.
import "./BusinessesPage.css";
import { formatInstant, viewerZone } from "./lib/time";
import { usePilotLocations } from "./business/locationsApi";
import { previewLocations } from "./business/locations.js";
import { deskLocations } from "./business/locations.js";
import { navigate } from "./router";

const clock = (d) => formatInstant(d, viewerZone(), { style: "time", label: true });

// The list's state lives in OwnerDashboard (through this hook), so going to another page and back shows the last list
// straight away while it refreshes. `active`: the Businesses page is open and the admin may view businesses.
// `authorized`: someone is signed in with admin access; when that ends everything loaded is dropped.
export function useBusinessList({ active, authorized, search }) {
  const [filters, setFiltersState] = useState(EMPTY_FILTERS);
  const settled = useSettled(String(search ?? "").trim(), 350);
  // The page belongs to one search and set of filters: changing either starts again at the first page.
  const key = JSON.stringify([settled, filters]);
  const [pageAt, setPageAt] = useState({ key, page: 0 });
  const page = pageAt.key === key ? pageAt.page : 0;
  const [list, setList] = useState(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [loadedAt, setLoadedAt] = useState(null);
  const epoch = useRef(0);
  const request = useRef(0);
  const legacy = useRef(null);   // the older server's unpaged answer, once businesses_list turned out not to exist
  const noFunction = useRef(false);   // this server has no zella_admin_businesses_page: use businesses_list
  const query = useRef({ settled, filters, page });
  useEffect(() => { query.current = { settled, filters, page }; });   // before the load below, which reads it

  const load = useCallback(async ({ fresh = true } = {}) => {
    const mine = epoch.current;
    const req = ++request.current;
    const { settled: q, page: p } = query.current;
    let f = query.current.filters;
    const key = JSON.stringify([q, f]);   // the same key the hook pages by
    setLoading(true);
    try {
      let next;
      if (!legacy.current && !noFunction.current) {
        // opening the page: due cancellations take effect first (BIZ-03); the list never waits on a failure of it
        if (fresh) await callOwnerFunction("businesses_open").catch((e) => console.error("Cancellation check failed:", e));
        try {
          next = readList(await rpc("zella_admin_businesses_page", { p: listRequest(q, f, p) }));
        } catch (err) {
          if (!functionMissing(err)) throw err;
          noFunction.current = true;   // not applied on this server yet: the edge action below, from now on
        }
      }
      if (!next && !legacy.current) {
        try {
          next = readList(await callOwnerFunction("businesses_list", listRequest(q, f, p)));
        } catch (err) {
          if (!isUnknownAction(err)) throw err;
          legacy.current = { data: null };   // an older server: use dashboard_data from now on
          // The older list can't filter by plan or problem or sort by problems: drop them, so the list isn't labelled
          // as filtered by something it ignores (the load this triggers shares the request below).
          if (legacyIgnores(f)) { f = legacyFilters(f); setFiltersState(legacyFilters); }
        }
      }
      if (legacy.current) {
        if (fresh || !legacy.current.data) {
          const pending = callOwnerFunction("dashboard_data");   // shared by loads that start while it is on its way
          legacy.current = { data: pending };
          pending.catch(() => { if (legacy.current?.data === pending) legacy.current = { data: null }; });
        }
        next = legacyList(await legacy.current.data, q, f, p);
      }
      if (mine !== epoch.current || req !== request.current) return;
      // what this answer was asked for (not what is typed now), and the search and filters it is a page of
      const drafts = next.rows.filter((r) => !setupDone(r.onboarding_status) && !r.cancelled_at).map((r) => r.id);
      // the drafts' next steps say they are being checked until the resume read answers (markResume)
      setList({ ...next, rows: markResume(next.rows, drafts, "loading"), filtered: hasFilters(q, f), key });
      setError("");
      setLoadedAt(new Date());
      // each draft's card names the step the wizard opens (owner decision, 4 Dec 2026): what the server saved, for this
      // page's drafts in one read. Until it answers, or if it can't (an older server), the status ladder's guess stays.
      if (drafts.length) {
        rpc("zella_admin_setup_resume", { p_ids: drafts })
          .then((answers) => {
            if (mine !== epoch.current || req !== request.current) return;
            setList((l) => (l && l.key === key ? { ...l, rows: withResume(l.rows, answers) } : l));
          })
          .catch((e) => {
            console.error("Setup steps didn't load:", e);
            // said on each card, never the status ladder's guess shown as the answer (UX-1)
            if (mine !== epoch.current || req !== request.current) return;
            setList((l) => (l && l.key === key ? { ...l, rows: markResume(l.rows, drafts, "failed") } : l));
          });
      }
    } catch (err) {
      if (mine !== epoch.current || req !== request.current) return;
      console.error("Businesses loading failed:", err);
      setError(friendlyError(err) || "Businesses didn't load. Try again.");
    } finally {
      if (mine === epoch.current && req === request.current) setLoading(false);
    }
  }, []);

  // Signed out, switching account or re-checking access: drop every business loaded for the earlier session.
  useEffect(() => {
    if (authorized) return;
    epoch.current++;
    legacy.current = legacy.current ? { data: null } : null;
    noFunction.current = false;
    setList(null); setError(""); setLoadedAt(null); setLoading(false);
  }, [authorized]);

  // Opening the page loads fresh data; a new search, filter or page asks the server again (the older server's list is
  // filtered again here, without another request).
  const opened = useRef(false);
  useEffect(() => {
    if (!active) { opened.current = false; return; }
    const fresh = !opened.current;
    opened.current = true;
    load({ fresh });
  }, [active, key, page, load]);

  const setFilters = useCallback((patch) => setFiltersState((f) => ({ ...f, ...patch })), []);
  const clearFilters = useCallback(() => setFiltersState(EMPTY_FILTERS), []);
  const setPage = useCallback((n) => setPageAt({ key, page: n }), [key]);
  // The pager moves through the result on screen only while it belongs to the current search and filters; while a
  // new search is loading (or failed), Previous and Next are off, so a page number never carries over to it.
  const pageable = Boolean(list) && list.key === key;
  return { list, loading, error, loadedAt, filters, setFilters, clearFilters, page: list?.page ?? page, setPage, pageable, reload: load };
}

// The desk (owner decision 1 Dec 2026, "Desk with preview"), drawn as the shadcn UI Kit's Users list (D-283): one card
// with the summary and actions, search and filters, stage tabs and a paged table; on a wide screen the chosen business
// comes alive beside the table (BusinessPreview), on a narrower one choosing it opens its page.
const WIDE = "(min-width: 1100px)";   // the split
const wideNow = () => (typeof window !== "undefined" && typeof window.matchMedia === "function" ? window.matchMedia(WIDE).matches : false);
const onWideChange = (cb) => {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function") return () => {};
  const m = window.matchMedia(WIDE);
  m.addEventListener("change", cb);
  return () => m.removeEventListener("change", cb);
};
const useWide = () => useSyncExternalStore(onWideChange, wideNow, () => false);

// a kit-styled notice inside the card: stale data, locations that couldn't be checked, the older list, missing details
const NOTICE_TONES = {
  warning: "tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]",
  info: "tw:border-border tw:bg-[var(--zella-alt)]",
};
function Notice({ tone = "info", icon, title, children, action, ...rest }) {
  return (
    <div role="status" {...rest} className={cn("zv tw:flex tw:flex-wrap tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-4 tw:py-3 tw:text-sm", NOTICE_TONES[tone])}>
      <Icon name={icon} size="sm" className={tone === "warning" ? "tw:text-[var(--zella-warning)]" : "tw:text-muted-foreground"} />
      <div className="tw:min-w-0 tw:flex-1 tw:basis-48">
        {title && <strong className="tw:block tw:font-semibold tw:text-foreground">{title}</strong>}
        {children}
      </div>
      {action}
    </div>
  );
}

export default function BusinessesPage({ state, search, onSearch, canManage, onCreate, onOpen, onSetup }) {
  // a business with 2 or more locations (only the Locations pilot can have them, LO14) says so on its row and preview
  const pilotLocs = usePilotLocations();
  const locsOf = (id) => (pilotLocs.pilot?.business_id === id ? pilotLocs : null);
  // the pilot's list couldn't be read: its row says so instead of hiding its locations (UX-1)
  // a refresh that failed keeps the last list, said to be possibly out of date
  const deskLocs = (id) => {
    const s = locsOf(id), d = deskLocations(s?.list);
    if (d) return s.error ? { ...d, countText: `${d.countText} (may be out of date)` } : d;
    return s?.error ? { count: null, notLive: 0, countText: "locations not available" } : null;
  };
  const { list, loading, error, loadedAt, filters, setFilters, clearFilters, setPage, pageable, reload } = state;
  const wide = useWide();
  const [chosenId, setChosenId] = useState(null);
  const listBox = useRef(null);
  const stale = Boolean(error && loadedAt);
  const legacy = list?.mode === "legacy";
  const missing = new Set(list?.unavailable ?? []);
  const stats = list?.stats;
  const filtering = hasFilters(search, filters);   // what is typed or chosen now
  const filtered = list ? list.filtered : filtering;   // what the rows on screen were asked for
  const refresh = () => { reload({ fresh: true }); pilotLocs.reload(); };
  const clearAll = () => { clearFilters(); onSearch(""); };
  const summary = listSummary(stats);
  // nothing is chosen until the admin chooses: the preview's read records a view of the business (BIZ-22), so it never
  // loads one by itself. A choice that leaves the list (a new search, filter or page) is dropped, never moved on.
  const shownId = list?.rows?.some((b) => b.id === chosenId) ? chosenId : null;
  const shown = list?.rows?.find((b) => b.id === shownId) ?? null;
  const stageNow = chosenStage(filters);
  const more = [filters.plan, filters.problem && stageNow !== "need", stageNow === null && filters.stage, filters.sort && filters.sort !== "newest"].filter(Boolean).length;
  const countsNote = !legacy && loadedAt ? stageChipsNote(stats) : null;
  // one status that changes, outside the preview (which remounts for each business): read out by screen readers
  const announce = wide && shown ? `${shown.name} chosen` : "";
  const choose = (b) => (wide ? setChosenId(b.id) : onOpen(b.id));
  // the preview column shows on a wide screen once there is a business to choose (never beside a load or an error)
  const previewing = wide && Boolean(shown || (loadedAt && list.rows.length > 0));
  // Up and Down move the choice through the list (on a wide screen), and focus follows it
  const move = (e) => {
    if (!wide || (e.key !== "ArrowDown" && e.key !== "ArrowUp") || !list?.rows?.length) return;
    e.preventDefault();
    // from the row that has focus (Tab may have moved it), else the chosen one
    const from = document.activeElement?.dataset?.id ?? shownId;
    const at = list.rows.findIndex((b) => b.id === from);
    const next = list.rows[Math.min(list.rows.length - 1, Math.max(0, at + (e.key === "ArrowDown" ? 1 : -1)))];
    setChosenId(next.id);
    listBox.current?.querySelector(`[data-id="${next.id}"]`)?.focus();
  };
  const stageKey = (e) => {
    if (!["ArrowRight", "ArrowLeft", "ArrowDown", "ArrowUp"].includes(e.key)) return;
    e.preventDefault();
    const chips = stageChips(stats);
    const at = Math.max(0, chips.findIndex((c) => c.key === stageNow));
    const next = chips[(at + (e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : chips.length - 1)) % chips.length];
    setFilters(next.filter);
    e.currentTarget.querySelector(`[data-stage="${next.key}"]`)?.focus();
  };

  return (
    <section className="owner-page zv tw:flex tw:flex-col">
      <PageHeader title="Businesses" summary="Find a business, see how it's doing and open it." />

      <Card className="zv tw:gap-0 tw:overflow-clip tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
        <CardHeader className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3 tw:px-5 tw:pt-5 tw:pb-4">
          <div className="tw:flex tw:min-w-0 tw:flex-[1_1_220px] tw:flex-col tw:gap-1">
            <CardTitle>
              <h2 className="tw:m-0 tw:text-lg tw:font-semibold tw:tabular-nums" aria-live="polite">{summary || "All businesses"}</h2>
            </CardTitle>
            <CardDescription className="tw:min-h-5">
              {loadedAt && <span data-load-updated>{stale ? "Last updated" : "Updated"} {clock(loadedAt)}</span>}
            </CardDescription>
          </div>
          <CardAction className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
            <Button variant="outline" type="button" onClick={refresh} disabled={loading}>
              <Icon name="refresh" size="sm" /> {loading ? "Loading…" : "Refresh"}
            </Button>
            {canManage && (
              <Button type="button" data-pn-page-action onClick={onCreate}>
                <Icon name="add" size="sm" /> Create business
              </Button>
            )}
          </CardAction>
        </CardHeader>

        <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:border-t tw:px-5 tw:py-4">
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
            <label className="tw:relative tw:min-w-0 tw:flex-[1_1_240px] tw:sm:max-w-sm">
              <span className="tw:sr-only">Search</span>
              <Icon name="search" size="sm" className="tw:pointer-events-none tw:absolute tw:top-1/2 tw:left-3 tw:-translate-y-1/2 tw:text-muted-foreground" />
              <Input type="search" className="tw:ps-9" value={search} onChange={(e) => onSearch(e.target.value)} placeholder="Search name, owner, email or phone" />
            </label>
            <Popover>
              <PopoverTrigger asChild>
                <Button variant="outline" type="button" data-filter="more">
                  <Icon name="filter_list" size="sm" /> More filters{more ? ` (${more})` : ""}
                </Button>
              </PopoverTrigger>
              <PopoverContent align="start" className="zv tw:grid tw:w-72 tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:shadow-[var(--zella-shadow-pop)]">
                <Select label="Stage" value={filters.stage} onChange={(v) => setFilters({ stage: v ?? "" })} any="All stages" options={STAGE_OPTIONS} />
                {!legacy && <Select label="Plan" value={filters.plan} onChange={(v) => setFilters({ plan: v ?? "" })} any="All plans" options={PLAN_OPTIONS} />}
                <Select label="Sort" value={filters.sort} onChange={(v) => setFilters({ sort: v ?? "newest" })} any={null}
                  options={legacy ? SORT_OPTIONS.filter(([v]) => v !== "problems") : SORT_OPTIONS} />
                {!legacy && (
                  <Button type="button" variant="outline" className="tw:justify-start tw:aria-pressed:border-[var(--zella-primary-border)] tw:aria-pressed:bg-[var(--zella-nav-active)]"
                    aria-pressed={Boolean(filters.problem)} data-filter="problem" onClick={() => setFilters({ problem: !filters.problem })}>
                    {filters.problem && <Icon name="check" size="sm" />} With a problem
                  </Button>
                )}
              </PopoverContent>
            </Popover>
            {filtering && <Button type="button" variant="ghost" onClick={clearAll}>Clear filters</Button>}
          </div>

          {!legacy && (
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-3 tw:gap-y-2">
              <div className="tw:max-w-full tw:overflow-x-auto">
                <div className="tw:inline-flex tw:w-max tw:items-center tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-card tw:p-1"
                  role="radiogroup" aria-label="Stage" onKeyDown={stageKey}>
                  {stageChips(stats).map((c) => {
                    const on = c.key === stageNow;
                    return (
                      <button key={c.key} type="button" role="radio" aria-checked={on} tabIndex={on || (stageNow === null && c.key === "all") ? 0 : -1} data-stage={c.key}
                        className="tw:inline-flex tw:h-9 tw:items-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-transparent tw:px-3 tw:text-sm tw:font-medium tw:whitespace-nowrap tw:text-foreground/70 tw:outline-none tw:motion-safe:transition-colors tw:hover:text-foreground tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:aria-checked:bg-[var(--zella-nav-active)] tw:aria-checked:font-semibold tw:aria-checked:text-foreground"
                        onClick={() => setFilters(c.filter)}>
                        <span>{c.label}</span>
                        {c.count !== null && (
                          <span className={cn("tw:rounded-full tw:bg-muted tw:px-1.5 tw:text-xs tw:font-semibold tw:tabular-nums",
                            c.key === "need" && c.count && !on ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground", on && "tw:bg-card tw:text-foreground")}>{num(c.count)}</span>
                        )}
                      </button>
                    );
                  })}
                </div>
              </div>
              {countsNote && <span className="tw:text-sm tw:text-muted-foreground" role="status">{countsNote}</span>}
            </div>
          )}

          <IndustryFilterChips industries={list?.industries} value={filters.industryId} onChange={(v) => setFilters({ industryId: v ?? "" })}
            total={isCount(stats?.totalBusinesses) ? stats.totalBusinesses : undefined} />

          {stale && (
            <Notice tone="warning" icon="history" data-load="stale"
              action={<Button type="button" variant="outline" size="sm" onClick={refresh} disabled={loading}>{loading ? "Trying again…" : "Try again"}</Button>}>
              <span>The latest refresh failed ({error}). Showing businesses from {clock(loadedAt)}; they may be out of date.</span>
            </Notice>
          )}
          {pilotLocs.unknown && (
            <Notice tone="warning" icon="info" data-load="locations-unknown"
              action={<Button type="button" variant="outline" size="sm" onClick={() => pilotLocs.reload()}>Try again</Button>}>
              <span>Couldn't check which business has more than one location, so location counts aren't shown.</span>
            </Notice>
          )}
          {legacy && (
            <Notice icon="info" title="Showing the older list" data-list-mode="legacy">
              <p className="tw:m-0 tw:text-muted-foreground">Plans, problems and last calls aren't switched on for this list yet, and it holds at most 1,000 businesses. Search and filters work on what was loaded.</p>
            </Notice>
          )}
          {!legacy && missing.size > 0 && (
            <Notice icon="info" title="Some details couldn't be loaded">
              <p className="tw:m-0 tw:text-muted-foreground">{unavailableNote(missing)}</p>
            </Notice>
          )}
        </CardContent>

        <div className={cn("tw:grid tw:border-t tw:border-border", previewing && "tw:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]")} data-wide={wide ? "true" : "false"}>
          <section className="tw:flex tw:min-w-0 tw:flex-col" aria-label="Businesses">
            {error && !loadedAt ? (
              <StateView state="error" title="Businesses didn't load" detail={error} onRetry={refresh} retrying={loading} />
            ) : !loadedAt ? (
              <div className="tw:flex tw:flex-col tw:gap-3 tw:px-5 tw:py-6" role="status" aria-busy="true">
                <div>
                  <strong className="tw:block tw:font-semibold">Loading businesses…</strong>
                  <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">This takes a moment.</p>
                </div>
                {[0, 1, 2, 3, 4].map((i) => <Skeleton key={i} className="tw:h-[var(--zella-tap-min)] tw:w-full" aria-hidden="true" />)}
              </div>
            ) : list.rows.length ? (
              <Table className="tw:table-fixed tw:text-base">
                <TableHeader className="tw:bg-[var(--zella-alt)] tw:[&_th]:h-9 tw:[&_th]:text-xs tw:[&_th]:font-medium tw:[&_th]:text-muted-foreground">
                  <TableRow className="tw:hover:bg-transparent">
                    <TableHead className="tw:ps-5">Business</TableHead>
                    <TableHead className="tw:w-[104px] tw:sm:w-[132px]">Stage</TableHead>
                    <TableHead className="tw:hidden tw:w-14 tw:pe-5 tw:sm:table-cell"><span className="tw:sr-only">Open</span></TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody ref={listBox} onKeyDown={move}>
                  {list.rows.map((b) => <DeskRow key={b.id} b={b} loc={deskLocs(b.id)} chosen={wide && b.id === shownId} onChoose={() => choose(b)} onOpen={() => onOpen(b.id)} />)}
                </TableBody>
              </Table>
            ) : (
              <div className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:px-5 tw:py-10 tw:text-center" role="status">
                <span className="tw:grid tw:size-12 tw:place-items-center tw:rounded-full tw:bg-muted tw:text-muted-foreground"><Icon name="storefront" /></span>
                <strong className="tw:text-lg tw:font-semibold">{filtered ? "No matching businesses found" : "No businesses yet"}</strong>
                <p className="tw:m-0 tw:max-w-prose tw:text-muted-foreground">{filtered ? "Try a different search or filter." : canManage ? "Each business you create shows here with its stage, plan and last call." : "Businesses appear here once a Zella Voice admin creates one."}</p>
                {filtered ? (
                  <Button type="button" variant="outline" className="tw:mt-2" onClick={clearAll}>Clear filters</Button>
                ) : canManage && (
                  <Button type="button" className="tw:mt-2" onClick={onCreate}><Icon name="add" size="sm" /> Create your first business</Button>
                )}
              </div>
            )}

            <div className="tw:mt-auto tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:px-5 tw:py-3">
              <span className="tw:text-sm tw:text-muted-foreground tw:tabular-nums">{footerText({ list, loading, loadedAt, filtered, stats, stale })}</span>
              {loadedAt && list.total > PAGE_SIZE && (
                <div className="tw:flex tw:items-center tw:gap-1">
                  <Button type="button" variant="outline" size="icon" disabled={!pageable || list.page === 0} onClick={() => setPage(list.page - 1)} aria-label="Previous page">
                    <Icon name="chevron_left" size="sm" />
                  </Button>
                  <Button type="button" variant="outline" size="icon" disabled={!pageable || (list.page + 1) * PAGE_SIZE >= list.total} onClick={() => setPage(list.page + 1)} aria-label="Next page">
                    <Icon name="chevron_right" size="sm" />
                  </Button>
                </div>
              )}
            </div>
          </section>

          {previewing && (
            <div className="tw:min-w-0 tw:border-l tw:border-border tw:bg-[var(--zella-alt)] tw:p-4">
              {shown ? (
                <BusinessPreview businessId={shown.id} key={shown.id} name={shown.name} canManage={canManage} onOpen={onOpen} onSetup={onSetup}
                  locations={previewLocations(locsOf(shown.id)).list} locationsState={previewLocations(locsOf(shown.id)).state}
                  locationsError={previewLocations(locsOf(shown.id)).state ? pilotLocs.reload : null} onOpenLocations={(id) => navigate(`/businesses/${id}/locations`)} />
              ) : (
                <section className="tw:grid tw:min-h-48 tw:place-items-center tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:bg-card tw:p-6" aria-label="Business preview">
                  <p className="tw:m-0 tw:max-w-xs tw:text-center tw:text-muted-foreground">Choose a business to see its journey, next step and latest activity.</p>
                </section>
              )}
            </div>
          )}
        </div>
      </Card>
      <p className="tw:sr-only" role="status" aria-live="polite">{announce}</p>
    </section>
  );
}

// "Showing 1 to 25 of 96" and "3 shown"; filtered: "2 businesses match, of 96", "Showing 1 to 25 of 40 matches, of 96".
function footerText({ list, loading, loadedAt, filtered, stats, stale }) {
  if (loading && !loadedAt) return "Loading businesses…";
  if (!loadedAt) return "Not loaded yet";
  const total = list.total;
  const all = filtered && isCount(stats?.totalBusinesses) ? `, of ${num(stats.totalBusinesses)}` : "";
  const earlier = stale ? " (earlier result)" : "";
  if (total <= PAGE_SIZE) {
    if (!filtered) return `${num(total)} shown${earlier}`;
    const n = total === 0 ? "No businesses" : `${num(total)} ${total === 1 ? "business" : "businesses"}`;
    return `${n} ${total === 1 ? "matches" : "match"}${all}${earlier}`;
  }
  const first = list.page * PAGE_SIZE + 1;
  const last = Math.min(total, first + PAGE_SIZE - 1);
  return `Showing ${num(first)} to ${num(last)} of ${num(total)}${filtered ? " matches" : ""}${all}${earlier}`;
}

// One business in the table: its initials on a mist circle, name, industry, next step and top problem, its stage, and
// Open. chosen: shown in the preview (aria-current); on a narrower screen choosing it opens the business. The name
// button is the row's focus stop (data-id, for Up and Down); a click anywhere else on the row chooses it too.
function DeskRow({ b, loc, chosen, onChoose, onOpen }) {
  const stage = stageCell(b, b.resume);
  const problems = problemSummary(b.problems);
  const top = problems.count ? (b.problems?.items?.[0]?.title ?? problems.label) : null;
  const own = (fn) => (e) => { e.stopPropagation(); fn(); };
  return (
    <TableRow data-state={chosen ? "selected" : undefined} onClick={onChoose}
      className="tw:cursor-pointer tw:data-[state=selected]:bg-[var(--zella-nav-active)] tw:[&[data-state=selected]>td:first-child]:shadow-[inset_3px_0_0_var(--zella-nav-marker)]">
      <TableCell className="tw:py-2 tw:ps-5 tw:whitespace-normal">
        <button type="button" data-id={b.id} aria-current={chosen ? "true" : undefined} onClick={own(onChoose)}
          className="tw:flex tw:w-full tw:min-w-0 tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:py-1 tw:text-left tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&>.sp-badge]:size-8 tw:[&>.sp-badge]:text-xs">
          <IndustryBadge identity={displayIdentity(b)} name={b.name} />
          <span className="tw:flex tw:min-w-0 tw:flex-col">
            <span className="tw:truncate tw:font-semibold tw:text-foreground">{b.name}</span>
            <small className="tw:truncate tw:text-sm tw:text-muted-foreground">{b.industry_name ?? "No industry"}{loc ? `, ${loc.countText}` : ""}{b.lastCallAt !== undefined ? `, ${lastCallLabel(b.lastCallAt)}` : ""}</small>
            {stage.note && <small className="tw:truncate tw:text-sm tw:text-muted-foreground">{stage.note}</small>}
            {top && <small className="tw:truncate tw:text-sm tw:text-[var(--zella-danger)]">{top}</small>}
          </span>
        </button>
      </TableCell>
      <TableCell className="tw:py-2">
        {b.stage === "live" && !b.cancelling && loc?.notLive ? <StatusBadge tone="warning">{humanize(loc.statusText)}</StatusBadge>
          : b.stage === "live" && !b.cancelling ? <LiveLight live label={stage.label} /> : <StatusBadge tone={stage.tone}>{humanize(stage.label)}</StatusBadge>}
      </TableCell>
      <TableCell className="tw:hidden tw:py-2 tw:pe-5 tw:text-end tw:sm:table-cell">
        <Button type="button" variant="ghost" size="icon-sm" aria-label={`Open ${b.name}`} onClick={own(onOpen)}>
          <Icon name="chevron_right" size="sm" />
        </Button>
      </TableCell>
    </TableRow>
  );
}
