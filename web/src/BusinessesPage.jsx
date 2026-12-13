// The admin Businesses list (/businesses). The database (zella_admin_businesses_page, one read) searches, filters,
// sorts and pages, and its totals are exact. A server without that function falls back to the edge action
// businesses_list, and an older one still to dashboard_data (businessList.js). Write
// buttons show only to roles with businesses.manage; the server checks the permission again on every save.
import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Icon } from "./BusinessUI";
import { Pill } from "./OwnerOverview";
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

// The desk (owner decision 1 Dec 2026, "Desk with preview"): stage chips and a compact list on the left; on a wide
// screen the chosen business comes alive on the right (BusinessPreview), on a narrower one choosing it opens its page.
const WIDE = "(min-width: 1100px)";   // the split; the stylesheet uses the same width
const wideNow = () => (typeof window !== "undefined" && typeof window.matchMedia === "function" ? window.matchMedia(WIDE).matches : false);
const onWideChange = (cb) => {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function") return () => {};
  const m = window.matchMedia(WIDE);
  m.addEventListener("change", cb);
  return () => m.removeEventListener("change", cb);
};
const useWide = () => useSyncExternalStore(onWideChange, wideNow, () => false);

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
    <section className="owner-page bl-page sp-desk-page">
      <div className="owner-page-heading">
        <div>
          <h1>Businesses</h1>
          <p className="sp-page-summary" aria-live="polite">{summary || "Find a business, see how it's doing and open it."}</p>
        </div>
        <div className="op-heading-actions bl-heading-actions">
          {loadedAt && <span className="op-muted op-updated" data-load-updated>{stale ? "Last updated" : "Updated"} {clock(loadedAt)}</span>}
          <button className="owner-secondary-button sm bl-btn-sm" type="button" onClick={refresh} disabled={loading}>
            <Icon name="refresh" size="sm" /> {loading ? "Loading…" : "Refresh"}
          </button>
          {canManage && (
            <button className="owner-primary-button" type="button" onClick={onCreate}>
              <Icon name="add" size="sm" /> Create business
            </button>
          )}
        </div>
      </div>

      {stale && (
        <div className="ic-warning op-gap" role="status" data-load="stale">
          <span>The latest refresh failed ({error}). Showing businesses from {clock(loadedAt)}; they may be out of date.</span>
          <div><button type="button" className="owner-secondary-button op-small" onClick={refresh} disabled={loading}>{loading ? "Trying again…" : "Try again"}</button></div>
        </div>
      )}

      {pilotLocs.unknown && (
        <div className="ic-warning op-gap" role="status" data-load="locations-unknown">
          <span>Couldn't check which business has more than one location, so location counts aren't shown.</span>
          <div><button type="button" className="owner-secondary-button op-small" onClick={() => pilotLocs.reload()}>Try again</button></div>
        </div>
      )}

      {!legacy && (
        <div className="sp-stages" role="radiogroup" aria-label="Stage" onKeyDown={stageKey}>
          {stageChips(stats).map((c) => {
            const on = c.key === stageNow;
            return (
              <button key={c.key} type="button" role="radio" aria-checked={on} tabIndex={on || (stageNow === null && c.key === "all") ? 0 : -1} data-stage={c.key}
                className={`sp-stage${on ? " is-on" : ""}${c.key === "need" && c.count ? " is-need" : ""}`} onClick={() => setFilters(c.filter)}>
                <span>{c.label}</span>{c.count !== null && <b>{num(c.count)}</b>}
              </button>
            );
          })}
          {countsNote && <span className="op-muted sp-stages-note" role="status">{countsNote}</span>}
        </div>
      )}

      <IndustryFilterChips industries={list?.industries} value={filters.industryId} onChange={(v) => setFilters({ industryId: v ?? "" })}
        total={isCount(stats?.totalBusinesses) ? stats.totalBusinesses : undefined} />

      <div className="sp-desk" data-wide={wide ? "true" : "false"}>
        <section className="sp-desk-list" aria-label="Businesses">
          <div className="sp-desk-tools">
            <label className="sp-desk-search">
              <span className="bl-sr">Search</span>
              <input type="search" value={search} onChange={(e) => onSearch(e.target.value)} placeholder="Search name, owner, email or phone" />
            </label>
            <details className="sp-more-filters">
              <summary>More filters{more ? ` (${more})` : ""}</summary>
              <div className="sp-more-body">
                <Select label="Stage" value={filters.stage} onChange={(v) => setFilters({ stage: v ?? "" })} any="All stages" options={STAGE_OPTIONS} />
                {!legacy && <Select label="Plan" value={filters.plan} onChange={(v) => setFilters({ plan: v ?? "" })} any="All plans" options={PLAN_OPTIONS} />}
                <Select label="Sort" value={filters.sort} onChange={(v) => setFilters({ sort: v ?? "newest" })} any={null}
                  options={legacy ? SORT_OPTIONS.filter(([v]) => v !== "problems") : SORT_OPTIONS} />
                {!legacy && (
                  <button type="button" className="bl-chip" aria-pressed={Boolean(filters.problem)} data-filter="problem" onClick={() => setFilters({ problem: !filters.problem })}>
                    {filters.problem && <Icon name="check" size="sm" />} With a problem
                  </button>
                )}
              </div>
            </details>
            {filtering && <button type="button" className="bl-text-button bl-clear" onClick={clearAll}>Clear filters</button>}
          </div>
          {legacy && (
            <div className="ao-unavailable" role="status" data-list-mode="legacy">
              <Icon name="info" />
              <div>
                <strong>Showing the older list</strong>
                <p>Plans, problems and last calls aren't switched on for this list yet, and it holds at most 1,000 businesses. Search and filters work on what was loaded.</p>
              </div>
            </div>
          )}
          {!legacy && missing.size > 0 && (
            <div className="ao-unavailable" role="status">
              <Icon name="info" />
              <div><strong>Some details couldn't be loaded</strong><p>{unavailableNote(missing)}</p></div>
            </div>
          )}

          {error && !loadedAt ? (
            <div className="owner-empty-state" role="alert">
              <strong>Businesses didn't load</strong>
              <p>{error}</p>
              <button type="button" className="owner-primary-button" onClick={refresh} disabled={loading}>Try again</button>
            </div>
          ) : !loadedAt ? (
            <div className="owner-empty-state" role="status" aria-busy="true"><strong>Loading businesses…</strong><p>This takes a moment.</p></div>
          ) : list.rows.length ? (
            <ul className="sp-blist" role="list" ref={listBox} onKeyDown={move}>
              {list.rows.map((b) => <DeskRow key={b.id} b={b} loc={deskLocs(b.id)} chosen={wide && b.id === shownId} onChoose={() => choose(b)} />)}
            </ul>
          ) : (
            <div className="owner-empty-state">
              <div className="owner-empty-icon"><Icon name="storefront" /></div>
              <strong>{filtered ? "No matching businesses found" : "No businesses yet"}</strong>
              <p>{filtered ? "Try a different search or filter." : canManage ? "Each business you create shows here with its stage, plan and last call." : "Businesses appear here once a Zella Voice admin creates one."}</p>
              {filtered ? (
                <button type="button" className="owner-secondary-button" onClick={clearAll}>Clear filters</button>
              ) : canManage && (
                <button type="button" className="owner-primary-button" onClick={onCreate}><Icon name="add" size="sm" /> Create your first business</button>
              )}
            </div>
          )}

          <div className="sp-desk-foot">
            <span className="bl-foot-text">{footerText({ list, loading, loadedAt, filtered, stats, stale })}</span>
            {loadedAt && list.total > PAGE_SIZE && (
              <div className="bl-pager">
                <button type="button" className="owner-secondary-button sm bl-btn-sm" disabled={!pageable || list.page === 0} onClick={() => setPage(list.page - 1)} aria-label="Previous page">
                  <Icon name="chevron_left" size="sm" /><span className="bl-pager-word">Previous</span>
                </button>
                <button type="button" className="owner-secondary-button sm bl-btn-sm" disabled={!pageable || (list.page + 1) * PAGE_SIZE >= list.total} onClick={() => setPage(list.page + 1)} aria-label="Next page">
                  <span className="bl-pager-word">Next</span><Icon name="chevron_right" size="sm" />
                </button>
              </div>
            )}
          </div>
        </section>

        {wide && (shown ? (
          <BusinessPreview businessId={shown.id} key={shown.id} name={shown.name} canManage={canManage} onOpen={onOpen} onSetup={onSetup}
            locations={previewLocations(locsOf(shown.id)).list} locationsState={previewLocations(locsOf(shown.id)).state}
            locationsError={previewLocations(locsOf(shown.id)).state ? pilotLocs.reload : null} onOpenLocations={(id) => navigate(`/businesses/${id}/locations`)} />
        ) : loadedAt && list.rows.length > 0 && (
          <section className="sp-preview sp-preview-empty" aria-label="Business preview">
            <p className="sp-preview-msg">Choose a business to see its journey, next step and latest activity.</p>
          </section>
        ))}
        <p className="bl-sr" role="status" aria-live="polite">{announce}</p>
      </div>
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

// One business in the desk's list: its industry badge, name, industry, its top problem, and its stage. chosen: shown in
// the preview (aria-current); on a narrower screen choosing it opens the business.
function DeskRow({ b, loc, chosen, onChoose }) {
  const stage = stageCell(b, b.resume);
  const problems = problemSummary(b.problems);
  const top = problems.count ? (b.problems?.items?.[0]?.title ?? problems.label) : null;
  return (
    <li>
      <button type="button" className="sp-brow" data-id={b.id} aria-current={chosen ? "true" : undefined} onClick={onChoose}>
        <IndustryBadge identity={displayIdentity(b)} name={b.name} />
        <span className="sp-brow-text">
          <b>{b.name}</b>
          <small>{b.industry_name ?? "No industry"}{loc ? `, ${loc.countText}` : ""}{b.lastCallAt !== undefined ? `, ${lastCallLabel(b.lastCallAt)}` : ""}</small>
          {stage.note && <small className="sp-brow-next">{stage.note}</small>}
          {top && <small className="sp-brow-problem">{top}</small>}
        </span>
        {b.stage === "live" && !b.cancelling && loc?.notLive ? <Pill tone="warning">{loc.statusText}</Pill>
          : b.stage === "live" && !b.cancelling ? <LiveLight live label={stage.label} /> : <Pill tone={stage.tone}>{stage.label}</Pill>}
      </button>
    </li>
  );
}
