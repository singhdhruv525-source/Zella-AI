import { useEffect } from "react";
import "./OwnerPages.css";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { stageLabel, stageTone, timeAgo, formatDate } from "./ownerFormat";
// the shared audit words (catalog.json): system records name the table they changed
import { actionLabel } from "./copy/auditActions";
import { navigate } from "./router";
import { URGENT, needsYouRows, needsYouTotal } from "./admin/needsYou";
import { humanize } from "./copy/labels";
import { LoadNotice, UpdatedAt, useRefreshable } from "./admin/loadState";
import { emptyText, metric } from "./admin/loadStatus";
// The one KPI card shared by every admin page (docs/DESIGN_SYSTEM.md).
import { Metric, rpc } from "./admin/adminOps";
import { Icon } from "./BusinessUI";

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
// what is waiting for a person, decided by the database (sql/zella_admin_attention.sql)
const loadAttention = () => rpc("zella_admin_attention");

// onCreateBusiness and onContinueSetup are null for a role without businesses.manage: those buttons are not shown
// (the server refuses the writes anyway).
// refreshRef: given the page's refresh (a promise that settles when the read has finished), for pull to refresh
// links: where each number leads ({ businesses, drafts, receptionists, calls, support }), each with an href and
// an optional same-tab action, or null when this admin may not open that page.
export default function OwnerOverview({ onCreateBusiness, onOpenBusiness, onContinueSetup, onNavigate, refreshRef, links = {} }) {
  // the last good answer stays on screen when a refresh fails, marked as possibly out of date (admin/loadState.jsx)
  const r = useRefreshable(loadOverview);
  const { data, loading } = r;
  const att = useRefreshable(loadAttention);
  const reloadAttention = att.reload;
  const load = () => { reloadAttention(); return r.reload(); };
  useEffect(() => { refreshRef?.(() => Promise.all([r.reload(), reloadAttention()])); return () => refreshRef?.(undefined); }, [refreshRef, r.reload, reloadAttention]);

  const s = data?.stats;
  // a missing or unloaded number shows "—", never a made-up 0; counts get the locale's thousands separator (3,182)
  const count = (value) => (typeof value === "number" ? value.toLocaleString() : value);
  const show = (value) => count(metric(value, r));
  const list = (key) => (Array.isArray(data?.[key]) ? data[key] : null);
  const maxFunnel = Math.max(1, ...(data?.funnel ?? []).map((f) => f.count));
  // "Needs you": the database's list plus the businesses blocked from going live (one meaning: waiting for a person)
  const attItems = Array.isArray(att.data) ? att.data : null;
  const blocked = list("attention")?.length ?? null;
  const needsYou = needsYouRows(attItems, blocked);
  const needsYouCount = needsYouTotal(attItems, blocked);
  const needsYouBusy = r.status === "loading" || att.status === "loading";
  // the share of calls the AI receptionists handled, from the same two server counts
  const calls = s?.callsLast30Days, aiCalls = s?.aiCallsLast30Days;
  const aiShare = typeof calls === "number" && typeof aiCalls === "number"
    ? `${count(aiCalls)} handled by AI receptionists${calls > 0 ? ` (${Math.round((100 * aiCalls) / calls)}%)` : ""}` : `${show(aiCalls)} handled by AI receptionists`;

  return (
    <section className="owner-page">
      <div className="owner-page-heading">
        <div>
          <div className="owner-eyebrow">Platform control center</div>
          <h1>Overview</h1>
          <p>What needs you now, how the service is running and where businesses are in setup.</p>
        </div>
        <div className="op-heading-actions">
          <UpdatedAt r={r} />
          <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>
            {loading ? "Loading…" : <><Icon name="refresh" size="sm" />Refresh</>}
          </button>
          {onCreateBusiness && (
            <button type="button" className="owner-primary-button" onClick={onCreateBusiness}>
              <Icon name="add" size="sm" />Create business
            </button>
          )}
        </div>
      </div>

      <LoadNotice r={r} what="the overview" />

      <Panel title={<>Needs you{needsYouCount > 0 && <span className="op-heading-count">{count(needsYouCount)}</span>}</>} description="Decisions and problems waiting for a person, most urgent first">
        {att.status === "failed" && (
          <p className="op-muted op-gap" role="status">Only part of this list could be loaded: {att.error}</p>
        )}
        {needsYou.length ? (
          <ul className="op-list op-needs">
            {needsYou.map((row) => (
              <li key={row.kind}>
                <div>
                  <strong>{URGENT.has(row.kind) && <Pill tone="danger">Urgent</Pill>}{row.label}</strong>
                  <span>{row.oldestAt ? `Oldest waiting since ${timeAgo(row.oldestAt)}` : row.kind === "blocked" ? "Listed below" : "Waiting"}</span>
                </div>
                <span className="op-needs-end">
                <span className="op-needs-count" aria-label={`${count(row.count)} waiting`}>{count(row.count)}</span>
                {row.path ? (
                  <a className="op-link" href={row.path} onClick={(event) => {
                    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
                    event.preventDefault();
                    navigate(row.path);
                  }} aria-label={`Open: ${row.label}`}>Open</a>
                ) : row.kind === "blocked" ? (
                  <a className="op-link" href="#blocked-from-going-live" aria-label="Show the businesses blocked from going live">Show</a>
                ) : null}
                </span>
              </li>
            ))}
          </ul>
        ) : (
          <div className="op-empty">{needsYouBusy ? "Loading…" : needsYouCount === null ? "Not available: this list couldn't be loaded." : "Nothing is waiting for you right now."}</div>
        )}
      </Panel>

      <div className="owner-stat-grid owner-stat-grid--five">
        <Metric label="Live businesses" value={show(s?.live)} note={`of ${show(s?.totalBusinesses)} businesses`} {...links.businesses} />
        <Metric label="Setups in progress" value={show(s?.setupsInProgress)} note={`${show(s?.setupComplete)} setup complete`} {...links.drafts} />
        <Metric label="Calls, last 30 days" value={show(s?.callsLast30Days)} note={aiShare} {...links.calls} />
        {/* the one server definition (docs/PRODUCT.md §9.1): live and answering are separate states */}
        <Metric label="AI receptionists live" value={show(s?.receptionistsLive)} note={typeof s?.receptionistsAnswering === "number" ? `${count(s.receptionistsAnswering)} answered a call in 7 days` : "Answering not available"} {...links.receptionists} />
        <Metric label="Open support tickets" value={show(s?.openTickets)} note="Open or in progress" {...links.support} />
      </div>

      <div className="op-grid">
        <Panel
          id="blocked-from-going-live"
          title="Blocked from going live"
          description="Businesses that can't go live until this is fixed"
        >
          {data?.attention?.length ? (
            <ul className="op-list">
              {data.attention.map((item, index) => (
                <li key={`${item.kind}-${item.businessId}-${index}`}>
                  <div>
                    <Pill tone="danger">{ATTENTION_LABELS[item.kind] ?? item.kind}</Pill>
                    <strong>{item.businessName}</strong>
                    <span>{item.detail}</span>
                  </div>
                  <button type="button" className="op-link" onClick={() => onOpenBusiness(item.businessId)}>
                    Open
                  </button>
                </li>
              ))}
            </ul>
          ) : (
            <div className="op-empty">{emptyText(r, list("attention") ? "No business is blocked from going live." : "Not reported.", "the overview")}</div>
          )}
        </Panel>

        <Panel title="Setup pipeline" description="Where businesses are in setup">
          <div className="op-funnel">
            {(data?.funnel ?? []).map((stage) => (
              // data-stage lets the stylesheet mark the Live row in the theme's accent; the other stages stay neutral
              <div key={stage.label} className="op-funnel-row" data-stage={stage.label}>
                <span>{stage.label}</span>
                <div className="op-funnel-bar">
                  <div style={{ width: `${(stage.count / maxFunnel) * 100}%` }} />
                </div>
                <strong>{count(stage.count)}</strong>
              </div>
            ))}
            {!list("funnel") && <div className="op-empty">{emptyText(r, "Not reported.", "the overview")}</div>}
          </div>
          {/* the onboarding numbers that used to be cards: invitations and businesses leaving at the end of their month */}
          {s && (
            <p className="op-panel-foot">
              Owner invitations: {show(s.pendingInvitations)} pending, {show(s.acceptedInvitations)} accepted.
              {" "}Canceling at the end of their month: {show(s.cancelling)}.
            </p>
          )}
        </Panel>
      </div>

      <div className="op-grid">
        <Panel
          title="Setups in progress"
          description="Drafts that still need steps completed"
          action={
            <button type="button" className="owner-secondary-button" onClick={() => onNavigate("Businesses")}>
              All businesses
            </button>
          }
        >
          {data?.inProgress?.length ? (
            <ul className="op-list">
              {data.inProgress.map((b) => (
                <li key={b.id}>
                  <div>
                    <button type="button" className="op-name" onClick={() => onOpenBusiness(b.id)}>{b.name}</button>
                    <span>{b.industry}, {stageLabel(b.status)}, updated {timeAgo(b.updatedAt)}</span>
                  </div>
                  {onContinueSetup ? (
                    <button type="button" className="owner-secondary-button op-small" onClick={() => onContinueSetup(b.id)}>
                      Continue setup
                    </button>
                  ) : (
                    <button type="button" className="op-link" onClick={() => onOpenBusiness(b.id)}>View</button>
                  )}
                </li>
              ))}
            </ul>
          ) : (
            <div className="op-empty">{emptyText(r, list("inProgress") ? "No setups in progress." : "Not reported.", "the overview")}</div>
          )}
        </Panel>

        <Panel
          title="Recent activity"
          description="Latest admin actions"
          action={
            <button type="button" className="owner-secondary-button" onClick={() => onNavigate("Audit logs")}>
              Audit logs
            </button>
          }
        >
          {data?.activity?.length ? (
            <ul className="op-list op-activity">
              {data.activity.map((log) => (
                <li key={log.id}>
                  <div>
                    <strong>{actionLabel(log.action, log.entity_type)}</strong>
                    <span>
                      {log.business_name ? `${log.business_name}, ` : ""}
                      {log.actor ?? (log.user_id ? "Someone not shown here" : "Zella Voice system")}, {timeAgo(log.created_at)}
                    </span>
                  </div>
                </li>
              ))}
            </ul>
          ) : (
            <div className="op-empty">{emptyText(r, list("activity") ? "No activity recorded yet." : "Not reported.", "the overview")}</div>
          )}
        </Panel>
      </div>

      {data?.upcomingCancellations?.length > 0 && (
        <Panel title="Upcoming cancellations" description="Memberships that end when the business's current month is over">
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
        </Panel>
      )}

      <Panel title="Recently added businesses">
        {data?.recentBusinesses?.length ? (
          <div className="owner-table-wrap" tabIndex={0}>
            <table className="owner-table">
              <thead>
                <tr><th>Business</th><th>Industry</th><th>Stage</th><th>Created</th><th /></tr>
              </thead>
              <tbody>
                {data.recentBusinesses.map((b) => (
                  <tr key={b.id}>
                    <td><button type="button" className="op-name" onClick={() => onOpenBusiness(b.id)}>{b.name}</button></td>
                    <td>{b.industry}</td>
                    <td><Pill tone={stageTone(b.status)}>{stageLabel(b.status)}</Pill></td>
                    <td>{formatDate(b.createdAt)}</td>
                    <td><button type="button" className="op-link" onClick={() => onOpenBusiness(b.id)}>View</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <div className="op-empty">
            {emptyText(r, list("recentBusinesses") ? "No businesses yet." : "Not reported.", "the overview")}
            {/* only after an answer that really lists no businesses */}
            {onCreateBusiness && list("recentBusinesses") && !list("recentBusinesses").length && (
              <button type="button" className="owner-primary-button op-gap-top" onClick={onCreateBusiness}>
                <Icon name="add" size="sm" />Create your first business
              </button>
            )}
          </div>
        )}
      </Panel>
    </section>
  );
}
