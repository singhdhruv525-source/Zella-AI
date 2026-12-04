// The platform admin's home (admin redesign "industry spaces", docs/superpowers/specs/2026-12-01-admin-redesign-design.md):
// a greeting with the day's real counts, the five key numbers, what needs a person, each industry's space, then the
// lists to act on and what is happening now. Every read has its own state, so one failing read never blanks the page.
import { useEffect, useState } from "react";
import "./OwnerPages.css";
import "./admin/spaces/spaces.css";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { setupDone, stageLabel, timeAgo, formatDate } from "./ownerFormat";
import { nextStepNote, resumeFor } from "./businessList";
import { attentionAnswer, needsYouRows, needsYouTotal } from "./admin/needsYou";
import { humanize } from "./copy/labels";
import { LoadNotice, UpdatedAt, useRefreshable } from "./admin/loadState";
import { emptyText, metric } from "./admin/loadStatus";
// The one KPI card shared by every admin page (docs/DESIGN_SYSTEM.md).
import { Metric, rpc } from "./admin/adminOps";
import { Icon } from "./BusinessUI";
import GreetingBand from "./admin/spaces/GreetingBand.jsx";
import NeedsChips from "./admin/spaces/NeedsChips.jsx";
import IndustrySpaceCard from "./admin/spaces/IndustrySpaceCard.jsx";
import HappeningNow from "./admin/spaces/HappeningNow.jsx";
import LocationsOverview from "./business/LocationsOverview.jsx";
import { usePilotLocations } from "./business/locationsApi";

const ATTENTION_LABELS = {
  invitation_failed: "Invitation failed",
  invitation_expired: "Invitation expired",
  integration_error: "Integration problem",
  setup_failed: "Setup failed",
};

function Panel({ id, title, description, action, children }) {
  return (
    <section className="owner-panel" id={id}>
      <div className="owner-panel-heading">
        <div>
          <h2>{title}</h2>
          {description && <p>{description}</p>}
        </div>
        {action}
      </div>
      {children}
    </section>
  );
}

export function Pill({ tone = "neutral", children }) {
  // Sentence case for plain status words ("past_due" -> "Past due"); anything else is shown as given.
  const text = typeof children === "string" ? humanize(children) : children;
  return <span className={`op-pill op-pill-${tone}`}>{text}</span>;
}

const loadOverview = () => callOwnerFunction("overview_data");
// decided by the database: what is waiting for a person (sql/zella_admin_attention.sql), each industry's numbers and
// the newest events (sql/zella_admin_industry_reads.sql)
const loadAttention = async () => attentionAnswer(await rpc("zella_admin_attention"));
const loadIndustries = () => rpc("zella_admin_industry_summary");
// an answer that isn't a list is a failed read, never "Nothing has happened yet" (UX-1)
const loadHappening = async () => {
  const rows = await rpc("zella_admin_happening_now", { p_limit: 8 });
  if (!Array.isArray(rows)) throw new Error("Happening now could not be read.");
  return rows;
};

// needs: the section's own words with their verb ("Happening now needs"), so the sentence reads right.
// What a section says instead of its content while it loads or when its read failed (null once there is data).
// An older server without the function says so in words, never as an empty list.
function readState(r, needs) {
  if (r.status === "loading") return "Loading…";
  if (r.status !== "failed") return null;
  return /latest Zella Voice update/i.test(r.error) ? `${needs} the latest Zella Voice update.` : `Not available: ${r.error}`;
}

// After a failed refresh the last good answer stays on screen; this says so in that panel (null otherwise).
function staleNote(r) {
  if (r.status !== "stale") return null;
  const at = r.lastOk ? r.lastOk.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" }) : "earlier";
  return `The latest refresh failed. Showing what loaded at ${at}.`;
}

const timeZone = (() => { try { return Intl.DateTimeFormat().resolvedOptions().timeZone; } catch { return "UTC"; } })();

// onCreateBusiness and onContinueSetup are null for a role without businesses.manage: those buttons are not shown
// (the server refuses the writes anyway).
// onOpenIndustry: opens the Businesses list filtered to one industry, or null when this admin may not open that page.
// refreshRef: given the page's refresh (a promise that settles when the reads have finished), for pull to refresh
// links: where each number leads ({ businesses, drafts, receptionists, calls, support }), each with an href and
// an optional same-tab action, or null when this admin may not open that page.
export default function OwnerOverview({ onCreateBusiness, onOpenBusiness, onContinueSetup, onOpenIndustry, onNavigate, refreshRef, links = {} }) {
  // the last good answer stays on screen when a refresh fails, marked as possibly out of date (admin/loadState.jsx)
  const r = useRefreshable(loadOverview);
  const { data, loading } = r;
  const att = useRefreshable(loadAttention);
  const ind = useRefreshable(loadIndustries);
  const now = useRefreshable(loadHappening);
  // the moment the greeting describes, moved on with every refresh (kept in state so rendering stays pure)
  const [shownAt, setShownAt] = useState(() => new Date());
  // the Locations pilot's card (LO14), reloaded with the rest of the page
  const pilotLocs = usePilotLocations();
  const reloadAttention = att.reload, reloadIndustries = ind.reload, reloadHappening = now.reload, reloadOverview = r.reload, reloadLocations = pilotLocs.reload;
  useEffect(() => {
    const all = () => { setShownAt(new Date()); return Promise.all([reloadOverview(), reloadAttention(), reloadIndustries(), reloadHappening(), reloadLocations()]); };
    refreshRef?.(all);
    return () => refreshRef?.(undefined);
  }, [refreshRef, reloadOverview, reloadAttention, reloadIndustries, reloadHappening, reloadLocations]);
  const load = () => { setShownAt(new Date()); reloadAttention(); reloadIndustries(); reloadHappening(); reloadLocations(); return reloadOverview(); };
  const anyLoading = loading || att.loading || ind.loading || now.loading;

  // the next step of each setup in progress: the same read and words as the Setups page (zella_admin_setup_resume,
  // savedResume; owner decision 4 Dec 2026). Checking until it answers; a failed read says so (UX-1)
  const ids = Array.isArray(data?.inProgress) ? data.inProgress.map((b) => b.id) : [];
  const idsKey = ids.join(",");
  const [resume, setResume] = useState(null);
  useEffect(() => {
    if (!idsKey) return undefined;
    let on = true;
    const ids = idsKey.split(",");
    rpc("zella_admin_setup_resume", { p_ids: ids }).then(
      (answers) => on && setResume({ key: idsKey, byId: Object.fromEntries((Array.isArray(answers) ? answers : []).map((a) => [a.id, a])), failed: false }),
      (e) => { console.error("Setup steps didn't load:", e); if (on) setResume({ key: idsKey, byId: {}, failed: true }); });
    return () => { on = false; };
  }, [idsKey]);

  const s = data?.stats;
  // a missing or unloaded number shows "Not available", never a made-up 0; counts get the locale's separator (3,182)
  const count = (value) => (typeof value === "number" ? value.toLocaleString() : value);
  const show = (value) => count(metric(value, r));
  const list = (key) => (Array.isArray(data?.[key]) ? data[key] : null);
  // "Needs you": the database's list plus the businesses blocked from going live (one meaning: waiting for a person)
  const attItems = Array.isArray(att.data) ? att.data : null;
  const blocked = list("attention")?.length ?? null;
  const needsYou = needsYouRows(attItems, blocked);
  const needsYouCount = needsYouTotal(attItems, blocked);
  // the whole list, both reads current: only then may a total (zero included) be said
  const needsComplete = att.status === "ok" && r.status === "ok" && blocked !== null;
  const needsStatus = r.status === "loading" || att.status === "loading" ? "Loading…"
    : needsYouCount === null ? "Not available: this list couldn't be loaded."
    : att.status === "failed" ? `Only part of this list could be loaded: ${att.error}`
    : blocked === null ? "Only part of this list could be loaded: businesses blocked from going live couldn't be counted."
    : staleNote(att) ?? staleNote(r);
  // the share of calls the AI receptionists handled, from the same two server counts
  const calls = s?.callsLast30Days, aiCalls = s?.aiCallsLast30Days;
  const aiShare = typeof calls === "number" && typeof aiCalls === "number"
    ? `${count(aiCalls)} handled by AI receptionists${calls > 0 ? ` (${Math.round((100 * aiCalls) / calls)}%)` : ""}` : `${show(aiCalls)} handled by AI receptionists`;

  const industries = Array.isArray(ind.data?.industries) ? ind.data.industries : null;
  const others = Number.isInteger(ind.data?.others) ? ind.data.others : 0;
  // calls answered today across every industry, each in its business's own day; unknown until the summary has loaded
  const callsToday = industries ? industries.reduce((sum, i) => sum + (Number.isInteger(i.calls_today) ? i.calls_today : 0), 0) : null;
  const events = Array.isArray(now.data) ? now.data : null;
  const industriesState = readState(ind, "Industry spaces need");
  const happeningState = readState(now, "Happening now needs");

  return (
    <section className="owner-page sp-overview">
      <div className="owner-page-heading sp-overview-heading">
        <h1>Overview</h1>
        <div className="op-heading-actions">
          <UpdatedAt r={r} />
          <button type="button" className="owner-secondary-button" onClick={load} disabled={anyLoading}>
            {anyLoading ? "Loading…" : <><Icon name="refresh" size="sm" />Refresh</>}
          </button>
          {onCreateBusiness && (
            <button type="button" className="owner-primary-button" onClick={onCreateBusiness}>
              <Icon name="add" size="sm" />Create business
            </button>
          )}
        </div>
      </div>

      <LoadNotice r={r} what="the overview" />

      <GreetingBand date={shownAt} timeZone={timeZone} live={s?.live ?? null} callsToday={ind.status === "ok" ? callsToday : null} waiting={needsComplete ? needsYouCount : null} events={events ?? []} />

      <div className="owner-stat-grid owner-stat-grid--five sp-kpis">
        <Metric label="Live businesses" value={show(s?.live)} note={`of ${show(s?.totalBusinesses)} businesses`} {...links.businesses} />
        <Metric label="Setups in progress" value={show(s?.setupsInProgress)} note={`${show(s?.setupComplete)} setup complete`} {...links.drafts} />
        <Metric label="Calls, last 30 days" value={show(s?.callsLast30Days)} note={aiShare} {...links.calls} />
        {/* the one server definition (docs/PRODUCT.md §9.1): live and answering are separate states */}
        <Metric label="AI receptionists live" value={show(s?.receptionistsLive)} note={typeof s?.receptionistsAnswering === "number" ? `${count(s.receptionistsAnswering)} answered a call in 7 days` : "Answering not available"} {...links.receptionists} />
        <Metric label="Open support tickets" value={show(s?.openTickets)} note="Open or in progress" {...links.support} />
      </div>

      <NeedsChips rows={needsYou} status={needsStatus} />
      <LocationsOverview s={pilotLocs} onOpenBusiness={onOpenBusiness} />

      <section className="sp-spaces" aria-labelledby="sp-spaces-title">
        <div className="sp-spaces-head">
          <h2 id="sp-spaces-title">Your industries</h2>
          {industries && industries.length > 0 && <span>Busiest first. Select one to see its businesses.</span>}
        </div>
        {staleNote(ind) && <p className="op-muted op-gap" role="status">{staleNote(ind)}</p>}
        {industriesState ? <p className="op-empty" role="status">{industriesState}</p>
          : !industries.length && !others ? <p className="op-empty">No industries yet. Add one in Industry configuration.</p>
          : (
            <div className="sp-spaces-grid">
              {industries.map((i) => (
                <IndustrySpaceCard key={i.industry_id} industry={i} onOpenIndustry={onOpenIndustry} onOpenBusiness={onOpenBusiness} />
              ))}
              {others > 0 && (
                <div className="sp-more"><span><b>+{others.toLocaleString()}</b>{others === 1 ? "more industry" : "more industries"} with no businesses yet</span></div>
              )}
            </div>
          )}
      </section>

      <div className="op-grid">
        <Panel id="blocked-from-going-live" title="Blocked from going live" description="Businesses that can't go live until this is fixed">
          {data?.attention?.length ? (
            <ul className="op-list">
              {data.attention.map((item, index) => (
                <li key={`${item.kind}-${item.businessId}-${index}`}>
                  <div>
                    <Pill tone="danger">{ATTENTION_LABELS[item.kind] ?? item.kind}</Pill>
                    <strong>{item.businessName}</strong>
                    <span>{item.detail}</span>
                  </div>
                  <button type="button" className="op-link" onClick={() => onOpenBusiness(item.businessId)}>Open</button>
                </li>
              ))}
            </ul>
          ) : (
            <div className="op-empty">{emptyText(r, list("attention") ? "No business is blocked from going live." : "Not reported.", "the overview")}</div>
          )}
        </Panel>

        <Panel
          title="Setups in progress"
          description="Drafts that still need steps completed"
          action={<button type="button" className="owner-secondary-button" onClick={() => onNavigate("Businesses")}>All businesses</button>}
        >
          {data?.inProgress?.length ? (
            <ul className="op-list">
              {data.inProgress.map((b) => (
                <li key={b.id}>
                  <div>
                    <button type="button" className="op-name" onClick={() => onOpenBusiness(b.id)}>{b.name}</button>
                    <span>{b.industry}, {setupDone(b.status) ? stageLabel(b.status) : "Draft"}, updated {timeAgo(b.updatedAt)}</span>
                    <span className="op-next">{nextStepNote(b.status, resumeFor(resume, idsKey, b.id))}</span>
                  </div>
                  {onContinueSetup ? (
                    <button type="button" className="owner-secondary-button op-small" onClick={() => onContinueSetup(b.id)}>Continue setup</button>
                  ) : (
                    <button type="button" className="op-link" onClick={() => onOpenBusiness(b.id)}>View</button>
                  )}
                </li>
              ))}
            </ul>
          ) : (
            <div className="op-empty">
              {emptyText(r, list("inProgress") ? "No setups in progress." : "Not reported.", "the overview")}
              {/* only after an answer that really counts no businesses at all */}
              {onCreateBusiness && s?.totalBusinesses === 0 && (
                <button type="button" className="owner-primary-button op-gap-top" onClick={onCreateBusiness}>
                  <Icon name="add" size="sm" />Create your first business
                </button>
              )}
            </div>
          )}
          {s && <p className="op-panel-foot">Owner invitations: {show(s.pendingInvitations)} pending, {show(s.acceptedInvitations)} accepted.</p>}
        </Panel>
      </div>

      <div className="op-grid">
        <Panel title="Upcoming cancellations" description="Memberships that end when the business's current month is over">
          {data?.upcomingCancellations?.length ? (
            <ul className="op-list">
              {data.upcomingCancellations.map((b) => (
                <li key={b.id}>
                  <div>
                    <button type="button" className="op-name" onClick={() => onOpenBusiness(b.id)}>{b.name}</button>
                    <span>Stops on {formatDate(b.cancelAt)}</span>
                  </div>
                  <button type="button" className="op-link" onClick={() => onOpenBusiness(b.id)}>Manage</button>
                </li>
              ))}
            </ul>
          ) : (
            <div className="op-empty">{emptyText(r, list("upcomingCancellations") ? "No business is canceling." : "Not reported.", "the overview")}</div>
          )}
        </Panel>

        <div>
          {staleNote(now) && <p className="op-muted op-gap" role="status">{staleNote(now)}</p>}
          <HappeningNow events={events ?? []} status={happeningState} onOpenBusiness={onOpenBusiness} />
        </div>
      </div>
    </section>
  );
}
