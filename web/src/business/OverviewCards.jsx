// One business's Overview: the server's readiness ladder, the go live checklist, plan, usage, numbers and alerts
// (BIZ-11, BIZ-12 phase 1). Each card reads one part of business_detail (detail.ts) and is left out when an older
// server doesn't send it, or says "not available" when the server couldn't read it.
import { useState } from "react";
import { Pill } from "../OwnerOverview";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { navigate } from "../router";
import { formatDate, formatDateTime } from "../ownerFormat";
import { humanize } from "../copy/labels";
import { Card, Check, Empty } from "./shared";
import { RUNG_LABELS } from "./readiness";
import { GROUPS, goLiveRows, goLiveSummary } from "./goLiveReadiness";
import { assignBlockedReason, numbersSummary, requestsLine } from "./limits";
import { ActionConfirm } from "../ui/ConfirmPopup";

const NOT_AVAILABLE = "This didn't load. Reload the page to try again. If it keeps happening, check Platform operations.";

// The one "Go live readiness" panel (admin dashboard review, 30 Nov 2026): the readiness ladder and the go live
// checklist as one list in three groups, with progress. Every row is the server's answer (goLiveReadiness.js).
export function GoLiveReadinessCard({ readiness, activation }) {
  const ladder = readiness?.available ? readiness.report : null;
  const list = activation?.available && !activation.notAllowed ? activation.report : null;
  const g = goLiveRows(ladder, list);
  if (!g) {
    if (!readiness && (!activation || activation.notAllowed)) return null;
    return <section className="owner-panel op-card op-wide"><div className="owner-panel-heading"><div><h2>Go live readiness</h2></div></div><div className="op-card-body"><Empty>{NOT_AVAILABLE}</Empty></div></section>;
  }
  const pct = g.total ? Math.round((100 * g.done) / g.total) : 0;
  return (
    <section className="owner-panel op-card op-wide bd-golive" aria-labelledby="bd-golive-title">
      <div className="owner-panel-heading">
        <div>
          <h2 id="bd-golive-title">Go live readiness</h2>
          <p>{goLiveSummary(g)}{g.state ? ` Setup stage: ${RUNG_LABELS[g.state] ?? humanize(g.state)}.` : ""}</p>
        </div>
        <div className="bd-golive-progress">
          <strong>{g.done} of {g.total} done</strong>
          <div className="bd-progress" role="progressbar" aria-label="Go live checks done" aria-valuemin={0} aria-valuemax={g.total} aria-valuenow={g.done}>
            <div style={{ width: `${pct}%` }} />
          </div>
        </div>
      </div>
      <div className="op-card-body bd-golive-groups">
        {GROUPS.map(([key, label]) => {
          const rows = g.rows.filter((r) => r.group === key);
          if (!rows.length) return null;
          return (
            <div key={key} className="bd-golive-group">
              <h3>{label} <span>{rows.filter((r) => r.ok).length} of {rows.length}</span></h3>
              <ul className="op-checks">
                {rows.map((r) => <Check key={r.key} ok={r.ok} notNeeded={r.notNeeded} pending title={r.title} detail={r.detail} />)}
              </ul>
            </div>
          );
        })}
      </div>
      <p className="op-muted bd-hint bd-golive-foot">
        Last test call: {activation?.lastTest ? `${activation.lastTest.ok ? "passed" : "failed"} ${formatDateTime(activation.lastTest.created_at)}` : "none yet"}.
        {" "}The voice connection is ticked once the first call connection is recorded.
      </p>
    </section>
  );
}

const money = (cents) => (typeof cents === "number" ? `$${(cents / 100).toFixed(2)}` : null);

// action: Change plan on the Billing tab (the setup wizard's Plan & pricing step), when this admin may edit setup.
export function PlanCard({ plan, action }) {
  if (!plan) return null;
  if (!plan.available) return <Card title="Plan"><Empty>{NOT_AVAILABLE}</Empty></Card>;
  const p = plan.plan;
  return (
    <Card title="Plan" description="This business's own plan, saved in Plan & pricing." action={action}>
      {p ? (
        <dl className="op-facts">
          <div><dt>Plan</dt><dd>{humanize(p.tier)}, {humanize(p.billing_interval)}, version {p.version}</dd></div>
          {plan.pricesShown && <div><dt>Price</dt><dd>{money(p.price_cents) ?? "Not set"}</dd></div>}
          <div><dt>Included each month</dt><dd>{p.minutes} minutes, {p.texts} texts, {p.emails} emails</dd></div>
          <div><dt>Seats and numbers</dt><dd>{p.team_seats} seats, {p.phone_numbers} numbers</dd></div>
          {!plan.pricesShown && <div><dt>Price</dt><dd className="op-muted">Shown to admins who can see billing</dd></div>}
        </dl>
      ) : <Empty>No plan saved yet. A billing admin saves one in Plan & pricing.</Empty>}
    </Card>
  );
}

export function UsageCard({ usage, action }) {
  if (!usage) return null;
  if (!usage.available) return <Card title="Usage this period"><Empty>{NOT_AVAILABLE}</Empty></Card>;
  const rows = Object.entries(usage.totals ?? {});
  return (
    <Card title="Usage this period" action={action} description={usage.period ? `${formatDate(usage.period.from)} to ${formatDate(usage.period.to)}${usage.period.trial ? " (trial)" : ""}.` : "No current billing period."}>
      {rows.length ? (
        <dl className="op-facts">
          {rows.map(([resource, t]) => (
            <div key={resource}>
              <dt>{humanize(resource)}</dt>
              <dd>{t.used} used of {t.granted}, {t.remaining} left{t.reserve ? `, reserve ${t.reserveRemaining} of ${t.reserve}` : ""}</dd>
            </div>
          ))}
        </dl>
      ) : <Empty>No balances yet. They start with the first billing period or trial.</Empty>}
    </Card>
  );
}

// #169 rebuild R5: the limits the database enforces, one row each (label, "1 of 2", why). The value is always a word or
// a count from the server; a failed read says "Not known" (limits.js). Patterned on a label with its count beside it
// and the reason under it (UXKIN: 1Password "Create an account", the field with its count; D-82).
export function LimitFacts({ rows }) {
  return (
    <dl className="op-facts bd-limits">
      {rows.filter(Boolean).map(([term, s]) => (
        <div key={term}>
          <dt>{term}</dt>
          <dd>
            <strong>{s.value}</strong>{s.full && <> <Pill tone="warning">Full</Pill></>}
            {s.detail && <span className="bd-limit-detail">{s.detail}</span>}
          </dd>
        </div>
      ))}
    </dl>
  );
}

// fallback: on the Phone & integrations tab, the fallback number ("Not set" when empty) is the card's last row.
// limits (Phone tab only, R5): the plan's number limit and open number requests; onRequest opens "Ask to buy a number"
// with this business filled in (telephony.manage).
export function NumbersCard({ numbers, title = "Phone numbers", canAssign, businessId, fallback, limits, onRequest }) {
  if (!numbers) return null;
  const req = limits === undefined ? null : requestsLine(limits);
  const blocked = limits === undefined ? null : assignBlockedReason(limits);   // the plan is full: say why, don't offer it
  const limitRows = limits !== undefined && (
    <LimitFacts rows={[["Numbers on the plan", numbersSummary(limits)], req && ["Number requests", req]]} />
  );
  const fallbackRow = fallback !== undefined && (
    <li className="op-fallback-row"><div><strong>Fallback number: {fallback || "Not set"}</strong><span>Where calls go when the AI receptionist can't take them</span></div></li>
  );
  const actions = (onRequest || canAssign) && (<>
    <div className="bd-row-actions po-actions">
      {onRequest && <button type="button" className="owner-secondary-button op-small" onClick={onRequest}>Ask to buy a number</button>}
      {canAssign && <button type="button" className="owner-secondary-button op-small" onClick={() => navigate(`/ai-phone/numbers?assign=${businessId}`)}
        disabled={Boolean(blocked)} aria-describedby={blocked ? `bd-assign-why-${businessId}` : undefined}>Assign a number</button>}
    </div>
    {canAssign && blocked && <p id={`bd-assign-why-${businessId}`} className="bd-limit-detail">{blocked}</p>}
  </>);
  if (!numbers.available) {
    return <Card title={title} action={actions}>{limitRows}<Empty>{NOT_AVAILABLE}</Empty>{fallbackRow && <ul className="op-list">{fallbackRow}</ul>}</Card>;
  }
  return (
    <Card title={title} description="Numbers Zella Voice assigned to this business." action={actions}>
      {limitRows}
      {numbers.rows.length ? (
        <ul className="op-list">
          {numbers.rows.map((n) => (
            <li key={n.id}><div><strong>{n.e164}</strong><span>{n.label || "No label"}, {humanize(n.status)}</span></div></li>
          ))}
          {fallbackRow}
        </ul>
      ) : (
        <>
          <Empty>No number assigned yet.</Empty>
          {fallbackRow && <ul className="op-list">{fallbackRow}</ul>}
        </>
      )}
    </Card>
  );
}

export function AlertsCard({ alerts }) {
  if (!alerts) return null;
  if (!alerts.available) return <Card title="Open alerts"><Empty>{NOT_AVAILABLE}</Empty></Card>;
  return (
    <Card title="Open alerts" description={alerts.count ? `${alerts.count} not resolved.` : "Nothing needs attention."}
      action={<button type="button" className="owner-secondary-button op-small" onClick={() => navigate("/operations")}>Platform operations</button>}>
      {alerts.rows.length ? (
        <ul className="op-list">
          {alerts.rows.map((a) => (
            <li key={a.id}>
              <div>
                <strong>{a.title}</strong>
                <span><Pill tone={a.severity === "urgent" ? "danger" : "warning"}>{humanize(a.severity)}</Pill>, {formatDateTime(a.last_seen_at)}{a.occurrences > 1 ? `, ${a.occurrences} times` : ""}</span>
              </div>
            </li>
          ))}
        </ul>
      ) : <Empty>No open alerts for this business.</Empty>}
    </Card>
  );
}

// CFG-22: grant one add on pack with a reason (billing.manage). The grant runs as the admin; one key per dialog means a
// double click grants once. Not charged.
export function GrantPack({ businessId, onGranted }) {
  const [open, setOpen] = useState(false);
  const [packs, setPacks] = useState(null);
  const [packsError, setPacksError] = useState("");
  const [code, setCode] = useState("");
  const [key, setKey] = useState("");
  const [done, setDone] = useState("");
  async function start() {
    setKey(crypto.randomUUID());
    setOpen(true);
    if (!packs) await loadPacks();
  }
  // a failed or malformed answer is an error to retry, never an empty catalog
  async function loadPacks() {
    setPacksError("");
    try {
      const r = await callOwnerFunction("business_pack_catalog");
      if (!Array.isArray(r?.packs)) throw new Error("bad answer");
      setPacks(r.packs);
    } catch {
      setPacksError("The packs couldn't be loaded.");
    }
  }
  return (
    <>
      {done && <span className="op-muted" role="status">{done}</span>}
      <button type="button" className="owner-secondary-button op-small" onClick={start}>Grant a pack</button>
      {open && (
        <ActionConfirm title="Grant a pack?" body="The pack's allowance is added to this period's balances. It isn't charged." button="Grant pack"
          reason={{ min: 5, max: 500 }} ready={Boolean(code)}
          onRun={(reason) => callOwnerFunction("business_pack_grant", { businessId, packCode: code, reason, idempotencyKey: key })}
          onDone={(r) => { setOpen(false); setDone(r?.result === "duplicate" ? "That pack was already granted." : "Pack granted."); onGranted?.(); }}
          onClose={() => setOpen(false)}>
          <label className="owner-field">
            <span>Pack</span>
            <select value={code} onChange={(e) => setCode(e.target.value)}>
              <option value="">{packs ? (packs.length ? "Choose a pack" : "No packs are on sale") : packsError ? "Packs not loaded" : "Loading packs…"}</option>
              {(packs ?? []).map((p) => <option key={p.code} value={p.code}>{p.quantity.toLocaleString()} {humanize(p.resource).toLowerCase()} (list price {money(p.price_cents)})</option>)}
            </select>
          </label>
          {packsError && <div className="owner-form-error" role="alert">{packsError} <button type="button" className="owner-link-button" onClick={loadPacks}>Try again</button></div>}
        </ActionConfirm>
      )}
    </>
  );
}
