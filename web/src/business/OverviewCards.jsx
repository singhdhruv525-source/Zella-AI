// One business's Overview: the server's readiness ladder, the go live checklist, plan, usage, numbers and alerts
// (BIZ-11, BIZ-12 phase 1). Each card reads one part of business_detail (detail.ts) and is left out when an older
// server doesn't send it, or says "not available" when the server couldn't read it.
import { useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { navigate } from "../router";
import { formatDate, formatDateTime } from "../ownerFormat";
import { humanize } from "../copy/labels";
import { Btn, Card, Check, Empty } from "./shared";
import { RUNG_LABELS } from "./readiness";
import { GROUPS, goLiveRows, goLiveSummary } from "./goLiveReadiness";
import { ActionConfirm } from "../ui/ConfirmPopup";
import { Button } from "@/components/ui/button";
import { Card as KitCard, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

// a kit card's title as the section's heading (the Overview's kit cards)
export const H2 = ({ children, id }) => <CardTitle><h2 id={id} className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;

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
  // no checklist (no businesses.manage, or an older server): the ladder alone is only part of the list (CodeAnt on #804)
  const partial = !list;
  // an activation read that failed (not withheld): said as not loaded, never as checks hidden from this admin
  const activationFailed = Boolean(activation) && activation.available === false && activation.notAllowed !== true;
  const failed = activationFailed || (Boolean(readiness) && readiness.available === false);
  return (
    <section className="owner-panel op-card op-wide bd-golive" aria-labelledby="bd-golive-title">
      <div className="owner-panel-heading">
        <div>
          <h2 id="bd-golive-title">Go live readiness</h2>
          <p>{failed ? "The rest of the go live checks didn't load. Refresh to try again." : partial ? "Some go live checks aren't shown to you, so this isn't the full list." : goLiveSummary(g)}{g.state ? ` Setup stage: ${RUNG_LABELS[g.state] ?? humanize(g.state)}.` : ""}</p>
        </div>
        <div className="bd-golive-progress">
          <strong>{partial || failed ? `${g.done} of the ${g.total} shown done` : `${g.done} of ${g.total} done`}</strong>
          {!(partial || failed) && (
            <div className="bd-progress" role="progressbar" aria-label="Go live checks done" aria-valuemin={0} aria-valuemax={g.total} aria-valuenow={g.done}>
              <div style={{ width: `${pct}%` }} />
            </div>
          )}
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
        Last test call: {activationFailed ? "not available" : partial ? "not shown to you" : activation?.lastTestAvailable === false ? "not available" : activation?.lastTest ? `${activation.lastTest.ok ? "passed" : "failed"} ${formatDateTime(activation.lastTest.created_at)}` : "none yet"}.
        {" "}The voice connection is ticked once the first call connection is recorded.
      </p>
    </section>
  );
}

const money = (cents) => (typeof cents === "number" ? `$${(cents / 100).toFixed(2)}` : null);

// action: Change plan on the Billing tab (the setup wizard's Plan and pricing step), when this admin may edit setup.
export function PlanCard({ plan, action }) {
  if (!plan) return null;
  if (!plan.available) return <Card title="Plan"><Empty>{NOT_AVAILABLE}</Empty></Card>;
  const p = plan.plan;
  return (
    <Card title="Plan" description="This business's own plan, saved in Plan and pricing." action={action}>
      {p ? (
        <dl className="op-facts">
          <div><dt>Plan</dt><dd>{humanize(p.tier)}, {humanize(p.billing_interval)}, version {p.version}</dd></div>
          {plan.pricesShown && <div><dt>Price</dt><dd>{money(p.price_cents) ?? "Not set"}</dd></div>}
          <div><dt>Included each month</dt><dd>{p.minutes} minutes, {p.texts} texts, {p.emails} emails</dd></div>
          <div><dt>Seats and numbers</dt><dd>{p.team_seats} seats, {p.phone_numbers} numbers</dd></div>
          {!plan.pricesShown && <div><dt>Price</dt><dd className="op-muted">Shown to admins who can see billing</dd></div>}
        </dl>
      ) : <Empty>No plan saved yet. A billing admin saves one in Plan and pricing.</Empty>}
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

// fallback: on the Phone and integrations tab, the fallback number ("Not set" when empty) is the card's last row.
// In the owner's UI Kit (20 Dec 2026): rows with dividers and a touch size Assign button.
const NLIST = "tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0";
const NROW = ({ title, detail }) => (
  <li className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-col tw:justify-center tw:py-2">
    <strong className="tw:font-medium">{title}</strong><span className="tw:text-sm tw:text-muted-foreground">{detail}</span>
  </li>
);
export function NumbersCard({ numbers, title = "Phone numbers", canAssign, businessId, fallback }) {
  if (!numbers) return null;
  const fallbackRow = fallback !== undefined && (
    <NROW title={`Fallback number: ${fallback || "Not set"}`} detail="Where calls go when the AI receptionist can't take them" />
  );
  if (!numbers.available) {
    return <Card title={title}><Empty>{NOT_AVAILABLE}</Empty>{fallbackRow && <ul className={NLIST}>{fallbackRow}</ul>}</Card>;
  }
  return (
    <Card title={title} description="Numbers Zella Voice assigned to this business."
      action={canAssign && <Btn onClick={() => navigate(`/ai-phone/numbers?assign=${businessId}`)}>Assign a number</Btn>}>
      {numbers.rows.length ? (
        <ul className={NLIST}>
          {numbers.rows.map((n) => <NROW key={n.id} title={n.e164} detail={`${n.label || "No label"}, ${humanize(n.status)}`} />)}
          {fallbackRow}
        </ul>
      ) : (
        <>
          <Empty icon="call">No number assigned yet. Calls can't reach the AI receptionist until one is assigned.</Empty>
          {fallbackRow && <ul className={NLIST}>{fallbackRow}</ul>}
        </>
      )}
    </Card>
  );
}

// a saved alert severity as its badge tone: info is never shown as a warning (CodeAnt on #804)
const ALERT_TONE = { urgent: "danger", warning: "warning", info: "neutral" };

// Open alerts on the Overview, in the kit's card (owner-approved mock-up): the same rows and words as before.
export function AlertsCard({ alerts }) {
  if (!alerts) return null;
  return (
    <KitCard>
      <CardHeader>
        <H2>Open alerts</H2>
        <CardDescription>{!alerts.available ? "Not available" : alerts.count ? `${alerts.count} not resolved.` : "Nothing needs attention."}</CardDescription>
        <CardAction><Button type="button" variant="outline" size="sm" onClick={() => navigate("/operations")}>Platform operations</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:text-sm">
        {!alerts.available ? <p role="alert" className="tw:m-0 tw:text-muted-foreground">{NOT_AVAILABLE}</p>
          : alerts.rows.length ? (
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
              {alerts.rows.map((a) => (
                <li key={a.id} className="tw:flex tw:flex-col tw:gap-1">
                  <strong className="tw:font-medium tw:text-foreground">{a.title}</strong>
                  <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-muted-foreground">
                    <StatusBadge tone={ALERT_TONE[a.severity] ?? "neutral"}>{humanize(a.severity)}</StatusBadge>
                    {formatDateTime(a.last_seen_at)}{a.occurrences > 1 ? `, ${a.occurrences} times` : ""}
                  </span>
                </li>
              ))}
            </ul>
          ) : <p className="tw:m-0 tw:text-muted-foreground">No open alerts for this business.</p>}
      </CardContent>
    </KitCard>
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
