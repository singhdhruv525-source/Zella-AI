// The admin Businesses list (/businesses). The database (zella_admin_businesses_page, one read) searches, filters,
// sorts and pages, and its totals are exact. A server without that function falls back to the edge action
// businesses_list, and an older one still to dashboard_data (businessList.js). Write
// buttons show only to roles with businesses.manage; the server checks the permission again on every save.
import { useCallback, useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Icon } from "@/Icon";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Notice } from "@/components/zv/Notice.jsx";
import { humanize } from "./copy/labels";
import { friendlyError, Select, num, rpc } from "./admin/adminOps";
import { isCount } from "./admin/loadStatus";
import IndustryBadge from "./admin/spaces/IndustryBadge.jsx";
import LiveLight from "./admin/spaces/LiveLight.jsx";
import { displayIdentity } from "./admin/spaces/identity.js";
import { useSettled } from "./crm/paging";
import {
  EMPTY_FILTERS, PAGE_SIZE, filterIndustries, planDetail, PLAN_OPTIONS, SORT_OPTIONS, STAGE_OPTIONS, functionMissing, hasFilters, isUnknownAction, lastCallLabel, legacyFilters,
  legacyIgnores, legacyList, listRequest, listSummary, ownerCell, planCell, problemSummary, readList, rowActions, stageCell, unavailableNote, withResume, markResume,
  cameFromWords,
} from "./businessList";
import { formatDate, setupDone } from "./ownerFormat.js";
// The page is styled with the kit's classes; this stylesheet keeps only the pager rule other admin pages still use.
import "./BusinessesPage.css";
import { formatInstant, viewerZone } from "./lib/time";
import { usePilotLocations } from "./business/locationsApi";
import { deskLocations } from "./business/locations.js";
import { RECEPTIONIST } from "./receptionistName.js";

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

// The list, drawn as the shadcn UI Kit's Users list (owner decision 13 Dec 2026, D-284; it replaces the desk with a
// preview from 1 Dec): one card with the summary, search and Filters, then a paged table with a column for each fact
// and an actions menu on each row. Choosing a row opens the business. Every filter (stage, industry, plan, problems,
// sort) sits inside Filters.

// A column the server can sort by (zella_admin_businesses_page sorts by name, newest, oldest or problems only).
// asc and desc are the server's sort names; a column with only asc goes back to the default (newest) when pressed again.
function SortHead({ label, sort, asc, desc, onSort, className }) {
  const dir = sort === asc ? "ascending" : desc && sort === desc ? "descending" : "none";
  const next = desc ? (sort === desc ? asc : desc) : sort === asc ? "newest" : asc;
  return (
    <TableHead aria-sort={dir} className={className}>
      <button type="button" onClick={() => onSort(next)}
        className="tw:inline-flex tw:items-center tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:font-medium tw:outline-none tw:hover:text-foreground tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:pointer-coarse:min-h-[var(--zella-tap-min)]">
        {label}
        <Icon name={dir === "ascending" ? "arrow_upward" : dir === "descending" ? "arrow_downward" : "unfold_more"} size="sm" />
      </button>
    </TableHead>
  );
}

// approvedId: a signup just approved (Businesses, Signups: /businesses?approved=<id>); a banner says it is a business now
export default function BusinessesPage({ state, search, onSearch, canManage, onCreate, onOpen, onSetup, after = null, approvedId = null, onOpenSignups = null }) {
  // a business with 2 or more locations (only the Locations pilot can have them, LO14) says so on its row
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
  // "Came from" (D-348): shown when the server says it (sql/zella_admin_businesses_signups.sql); an older list has none
  const showFrom = Boolean(list?.rows?.some((b) => cameFromWords(b)));
  const approvedRow = approvedId ? list?.rows?.find((b) => b.id === approvedId) : null;
  // how many filters are on, said on the Filters button
  const on = [filters.stage, filters.industryId, filters.plan, filters.problem, filters.sort && filters.sort !== "newest"].filter(Boolean).length;
  // every industry with businesses and the chosen one always; all of them when the older list sends no counts
  const industries = filterIndustries(list?.industries, filters.industryId)
    .map((i) => [i.id, isCount(i.businesses) ? `${i.name} (${num(i.businesses)})` : i.name]);
  const notices = stale || pilotLocs.unknown || legacy || (!legacy && missing.size > 0);
  // Up and Down move between the rows' names; Enter opens the one with focus
  const move = (e) => {
    if ((e.key !== "ArrowDown" && e.key !== "ArrowUp") || !list?.rows?.length) return;
    const at = list.rows.findIndex((b) => b.id === document.activeElement?.dataset?.id);
    if (at < 0) return;   // focus is on a row's menu, not its name
    e.preventDefault();
    const next = list.rows[Math.min(list.rows.length - 1, Math.max(0, at + (e.key === "ArrowDown" ? 1 : -1)))];
    listBox.current?.querySelector(`[data-id="${next.id}"]`)?.focus();
  };

  return (
    <section className="owner-page zv tw:flex tw:flex-col">
      <PageHeader title="Businesses" summary="Find a business, see how it's doing and open it." action={canManage ? { label: "Create business", icon: "add", onClick: onCreate, phoneBar: true } : null} />
      {approvedId ? (
        <div role="status" className="tw:mb-4 tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:px-4 tw:py-3">
          <Icon name="check_circle" size="sm" className="tw:text-[var(--zella-success)]" />
          <span className="tw:flex-[1_1_240px]">{approvedRow ? `${approvedRow.name} was approved and is now a business.` : "The signup was approved and is now a business."} Its number, {RECEPTIONIST} and go live checks are being set up.</span>
          <Button type="button" variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => onOpen(approvedId)}>{approvedRow ? `Open ${approvedRow.name}` : "Open the business"}</Button>
        </div>
      ) : null}

      <Card className="zv tw:gap-0 tw:overflow-clip tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
        <CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:px-5 tw:py-4">
          <div className="tw:flex tw:min-w-0 tw:flex-[1_1_200px] tw:flex-col tw:gap-1">
            <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">All businesses</h2></CardTitle>
            {showFrom ? (
              <span className="tw:text-sm tw:text-muted-foreground">Approved and created businesses only.{onOpenSignups ? <> People still signing up are under <Button type="button" variant="link" className="tw:h-auto tw:p-0 tw:align-baseline" onClick={onOpenSignups}>Signups</Button>.</> : " People still signing up are under Signups."}</span>
            ) : null}
            <CardDescription className="tw:min-h-5 tw:tabular-nums">
              <span aria-live="polite">{summary}</span>
              {loadedAt && <span data-load-updated>{summary ? " " : ""}{stale ? "Last updated" : "Updated"} {clock(loadedAt)}</span>}
            </CardDescription>
          </div>
          <CardAction className="tw:flex tw:min-w-0 tw:flex-[1_1_320px] tw:flex-wrap tw:items-center tw:justify-end tw:gap-2">
            <label className="tw:relative tw:min-w-0 tw:flex-[1_1_140px] tw:sm:max-w-72">
              <span className="tw:sr-only">Search</span>
              <Icon name="search" size="sm" className="tw:pointer-events-none tw:absolute tw:top-1/2 tw:left-3 tw:-translate-y-1/2 tw:text-muted-foreground" />
              <Input type="search" className="tw:ps-9" value={search} onChange={(e) => onSearch(e.target.value)} placeholder="Search name, email or phone" />
            </label>
            <Popover>
              <PopoverTrigger asChild>
                <Button variant="outline" type="button" data-filter="more">
                  <Icon name="filter_list" size="sm" /> Filters{on ? ` (${on})` : ""}
                </Button>
              </PopoverTrigger>
              <PopoverContent align="end" className="zv tw:grid tw:w-72 tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:shadow-[var(--zella-shadow-pop)]">
                <Select label="Stage" value={filters.stage} onChange={(v) => setFilters({ stage: v ?? "" })} any="All stages" options={STAGE_OPTIONS} />
                <Select label="Industry" value={filters.industryId} onChange={(v) => setFilters({ industryId: v ?? "" })} any="All industries" options={industries} />
                {!legacy && <Select label="Plan" value={filters.plan} onChange={(v) => setFilters({ plan: v ?? "" })} any="All plans" options={PLAN_OPTIONS} />}
                <Select label="Sort" value={filters.sort} onChange={(v) => setFilters({ sort: v ?? "newest" })} any={null}
                  options={legacy ? SORT_OPTIONS.filter(([v]) => v !== "problems") : SORT_OPTIONS} />
                {!legacy && (
                  <Button type="button" variant="outline" className="tw:justify-start tw:aria-pressed:border-[var(--zella-primary-border)] tw:aria-pressed:bg-[var(--zella-nav-active)]"
                    aria-pressed={Boolean(filters.problem)} data-filter="problem" onClick={() => setFilters({ problem: !filters.problem })}>
                    {filters.problem && <Icon name="check" size="sm" />} With a problem{isCount(stats?.withProblems) ? ` (${num(stats.withProblems)})` : ""}
                  </Button>
                )}
              </PopoverContent>
            </Popover>
            <Button variant="outline" size="icon" type="button" onClick={refresh} disabled={loading} aria-label={loading ? "Loading businesses" : "Refresh"} title="Refresh">
              <Icon name="refresh" size="sm" />
            </Button>
            {filtering && <Button type="button" variant="ghost" onClick={clearAll}>Clear filters</Button>}
          </CardAction>
        </CardHeader>

        {notices && (
          <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:border-t tw:px-5 tw:py-4">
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
        )}

        <section className="tw:flex tw:min-w-0 tw:flex-col tw:border-t tw:border-border" aria-label="Businesses">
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
              <TableHeader className="tw:[&_th]:h-11 tw:[&_th]:text-sm tw:[&_th]:font-medium tw:[&_th]:text-muted-foreground">
                <TableRow className="tw:hover:bg-transparent">
                  <SortHead label="Business" sort={filters.sort} asc="name" onSort={(s) => setFilters({ sort: s })} className="tw:ps-5" />
                  <TableHead className="tw:hidden tw:w-[140px] tw:md:table-cell">Industry</TableHead>
                  <TableHead className="tw:hidden tw:w-[110px] tw:md:table-cell">Plan</TableHead>
                  <TableHead className="tw:w-[92px] tw:md:w-[180px]">Stage</TableHead>
                  {showFrom && <TableHead className="tw:hidden tw:w-[160px] tw:lg:table-cell">Came from</TableHead>}
                  <TableHead className="tw:hidden tw:w-[130px] tw:xl:table-cell">Last call</TableHead>
                  <SortHead label="Added" sort={filters.sort} asc="oldest" desc="newest" onSort={(s) => setFilters({ sort: s })} className="tw:hidden tw:w-[140px] tw:xl:table-cell" />
                  <TableHead className="tw:w-12 tw:pe-1 tw:md:w-16 tw:md:pe-3"><span className="tw:sr-only">Actions</span></TableHead>
                </TableRow>
              </TableHeader>
              <TableBody ref={listBox} onKeyDown={move} inert={pageable ? undefined : true} aria-busy={!pageable} className={pageable ? undefined : "tw:opacity-60"}>
                {list.rows.map((b) => <BusinessRow key={b.id} b={b} loc={deskLocs(b.id)} canManage={canManage} onOpen={onOpen} onSetup={onSetup} showFrom={showFrom} fresh={b.id === approvedId} />)}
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
                <Button type="button" variant="outline" className="tw:mt-2" data-pn-page-action onClick={onCreate}><Icon name="add" size="sm" /> Create your first business</Button>
              )}
            </div>
          )}

          <div data-list-footer className="tw:mt-auto tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:px-5 tw:py-3">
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
      </Card>
      {/* Business onboarding (moved here from Settings, owner, 20 Dec 2026): drafts, retries and Delete draft */}
      {after}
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

// One business: its badge, name and owner's email (with its top problem), industry, plan, stage (with the next step
// for a draft), last call, when it was added, and its actions. Clicking the row opens the business; the name button
// is the row's focus stop (data-id, for Up and Down). On a phone the hidden columns are said under the name.
function BusinessRow({ b, loc, canManage, onOpen, onSetup, showFrom = false, fresh = false }) {
  const stage = stageCell(b, b.resume);
  const problems = problemSummary(b.problems);
  const top = problems.count ? (b.problems?.items?.[0]?.title ?? problems.label) : null;
  const owner = ownerCell(b.owner);
  const plan = planCell(b.plan, b.subscription);
  const planText = plan.label ?? "Not available";
  const call = lastCallLabel(b.lastCallAt);
  const industry = b.industry_name ?? "No industry";
  const actions = rowActions(b, canManage);
  const open = (e) => { e.stopPropagation(); onOpen(b.id); };
  const from = cameFromWords(b);
  return (
    <TableRow onClick={() => onOpen(b.id)} className={`tw:cursor-pointer${fresh ? " tw:bg-[var(--zella-success-bg)]" : ""}`}>
      <TableCell className="tw:py-3 tw:ps-5 tw:whitespace-normal">
        <button type="button" data-id={b.id} onClick={open}
          className="tw:flex tw:w-full tw:min-w-0 tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:py-1 tw:text-left tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&>.sp-badge]:size-9 tw:[&>.sp-badge]:shrink-0 tw:[&>.sp-badge]:text-xs">
          <IndustryBadge identity={displayIdentity(b)} name={b.name} />
          <span className="tw:flex tw:min-w-0 tw:flex-col">
            <span className="tw:truncate tw:font-semibold tw:text-foreground">{b.name}</span>
            <small className="tw:truncate tw:text-sm tw:text-muted-foreground">{b.owner?.email ?? owner.title}</small>
            <small className="tw:truncate tw:text-sm tw:text-muted-foreground tw:md:hidden">{industry}, {planText}</small>
            <small className="tw:truncate tw:text-sm tw:text-muted-foreground tw:xl:hidden">{call}, added {formatDate(b.created_at)}</small>
            {stage.note && <small className="tw:truncate tw:text-sm tw:text-muted-foreground tw:md:hidden">{stage.note}</small>}
            {showFrom && from && <small className="tw:truncate tw:text-sm tw:text-muted-foreground tw:lg:hidden">{from}</small>}
            {loc && <small className="tw:truncate tw:text-sm tw:text-muted-foreground">{loc.countText}</small>}
            {top && <small className="tw:truncate tw:text-sm tw:text-[var(--zella-danger)]">{top}</small>}
          </span>
        </button>
      </TableCell>
      <TableCell className="tw:hidden tw:md:table-cell">{industry}</TableCell>
      <TableCell className="tw:hidden tw:whitespace-normal tw:md:table-cell">
        {planText}
        {planDetail(plan) && <small className="tw:block tw:text-sm tw:text-muted-foreground">{planDetail(plan)}</small>}
      </TableCell>
      <TableCell className="tw:whitespace-normal">
        {b.stage === "live" && !b.cancelling && loc?.notLive ? <StatusBadge tone="warning" className="tw:max-w-full tw:whitespace-normal">{humanize(loc.statusText)}</StatusBadge>
          : b.stage === "live" && !b.cancelling ? <LiveLight live label={stage.label} /> : <StatusBadge tone={stage.tone} className="tw:max-w-full tw:whitespace-normal">{humanize(stage.label)}</StatusBadge>}
        {stage.note && <small className="tw:mt-1 tw:hidden tw:text-sm tw:text-muted-foreground tw:md:block">{stage.note}</small>}
      </TableCell>
      {showFrom && <TableCell className="tw:hidden tw:text-sm tw:whitespace-normal tw:lg:table-cell">{from ?? "Not available"}</TableCell>}
      <TableCell className="tw:hidden tw:text-muted-foreground tw:xl:table-cell">{call}</TableCell>
      <TableCell className="tw:hidden tw:xl:table-cell">{formatDate(b.created_at)}</TableCell>
      <TableCell className="tw:ps-0 tw:pe-1 tw:text-end tw:md:ps-2 tw:md:pe-3" onClick={(e) => e.stopPropagation()}>
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button type="button" variant="ghost" size="icon" aria-label={`Actions for ${b.name}`}><Icon name="more_horiz" size="sm" /></Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuItem onSelect={() => onOpen(b.id)}>Open</DropdownMenuItem>
            {actions.setup && <DropdownMenuItem onSelect={() => onSetup(b.id)}>{actions.setup}</DropdownMenuItem>}
          </DropdownMenuContent>
        </DropdownMenu>
      </TableCell>
    </TableRow>
  );
}
