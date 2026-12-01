// Billing tab, top: the business's billing state (billing_state: plan, status, period, renewal, grace end and what
// happens next) and Change plan (plan_change_start, one key per dialog). While payments are off the answer is a dry
// run and nothing changes (ARC-8). Reading needs billing.view, changing billing.manage; each has its own words.
// docs/admin/MANAGE_BACKEND.md §3. Prices are the owner's (BIL-1): this only picks a version already saved.
import { useEffect, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Pill } from "../OwnerOverview";
import { loadPlanInfo } from "../PlanStep";
import { money, tierName } from "../businessPlans";
import { formatDate, formatDateTime } from "../ownerFormat";
import ActionDialog from "./ActionDialog";
import { Choices, ManageState, Outcome, StaleNote } from "./ManageParts";
import { shows, useManageRead } from "./useManageRead";
import { billingAccess, changeWords, newKey, nextSteps, planChangeOutcome, readOnlyFact, statusTone, statusWord } from "./manage";
import { Card, Facts } from "./shared";

const PER = { monthly: "a month", yearly: "a year", annual: "a year" };
const planText = (p) => `${tierName(p.tier)}, version ${p.version}, ${money(p.price_cents, p.currency)} ${PER[p.billing_interval] ?? p.billing_interval}`;

function PlanChangeDialog({ businessId, current, paymentsLive, onClose, onDone }) {
  const [key] = useState(newKey);   // one per dialog, reused if this dialog retries (BE-4)
  const [versions, setVersions] = useState({ kind: "loading", rows: [] });
  const [planId, setPlanId] = useState("");
  useEffect(() => {
    let live = true;
    loadPlanInfo(businessId).then(
      (info) => { if (live) setVersions(info?.denied ? { kind: "refused", rows: [] } : { kind: "ready", rows: info?.versions ?? [] }); },
      (err) => { if (live) setVersions({ kind: "error", rows: [], text: err?.message ?? "" }); },
    );
    return () => { live = false; };
  }, [businessId]);
  const others = versions.rows.filter((v) => v.version !== current?.version);
  const choosable = others.filter((v) => v.id);
  return (
    <ActionDialog title="Change plan" button="Ask to change the plan"
      body={paymentsLive
        ? "Choose a version already saved for this business. An upgrade then waits for a Zella Voice owner to confirm the amount; a downgrade starts at the end of the billing period."
        : "Choose a version already saved for this business. Payments are off, so this is only recorded as a test: nothing is charged and the plan stays the same."}
      reason={{ min: 5, max: 500, label: "The business's request" }} ready={Boolean(planId)} sayError={changeWords}
      onRun={(reason) => callOwnerFunction("plan_change_start", { businessId, planId, reason, key })}
      onDone={(r) => onDone({ tone: r?.status === "dry_run" ? "warning" : "ok", text: planChangeOutcome(r) })}
      onClose={onClose}>
      {versions.kind === "loading" && <p className="op-muted" role="status">Loading saved versions…</p>}
      {versions.kind === "refused" && <p className="op-muted">Saved versions are shown to admins who can see billing.</p>}
      {versions.kind === "error" && <p className="owner-form-error" role="alert">Saved versions didn't load. {versions.text} Close this and try again.</p>}
      {versions.kind === "ready" && !others.length && (
        <p className="op-empty">No other version is saved. Save a new one in setup, Plan and pricing, then come back here.</p>
      )}
      {versions.kind === "ready" && others.length > 0 && !choosable.length && (
        <p className="op-empty">This server lists the saved versions without their ids, so one can't be chosen here yet. Nothing was sent.</p>
      )}
      {choosable.length > 0 && (
        <Choices label="Change to" name="plan-version" value={planId} onChange={setPlanId}
          options={choosable.map((v) => ({ value: v.id, label: `Version ${v.version}`, help: `${tierName(v.tier)}, ${money(v.price_cents)} ${PER[v.billing_interval] ?? v.billing_interval}${v.saved_at ? `, saved ${formatDate(v.saved_at)}` : ""}` }))} />
      )}
    </ActionDialog>
  );
}

export default function BillingStateCard({ businessId, can, isCancelled }) {
  const access = billingAccess(can);
  const read = useManageRead("billing_state", businessId, { enabled: access.view });
  const [dialog, setDialog] = useState(false);
  const [outcome, setOutcome] = useState(null);
  if (!access.view) {
    return <Card title="Billing state"><div className="op-empty">{access.viewText}</div></Card>;
  }
  const s = shows(read) ? read.data : null;
  const sub = s?.subscription;
  const steps = s ? nextSteps(s) : [];
  const action = access.manage
    ? !isCancelled && <button type="button" className="owner-primary-button op-small bd-act" disabled={!s} onClick={() => { setOutcome(null); setDialog(true); }}>Change plan</button>
    : <span className="op-muted bd-perm">{access.manageText}</span>;
  return (
    <Card title="Billing state" description="The plan in effect, the subscription and what the billing rules do next." action={action}>
      <Outcome outcome={outcome} />
      <ManageState read={read} what="Billing state" />
      {s && (
        <>
          <StaleNote read={read} />
          <Facts items={[
            ["Plan", s.plan ? planText(s.plan) : "No plan saved"],
            ...(s.plan && s.latest_saved_version > s.plan.version ? [["Saved for later", `Version ${s.latest_saved_version} starts at the next billing date`]] : []),
            ["Status", sub ? <Pill key="s" tone={statusTone(sub.status)}>{statusWord(sub.status)}</Pill> : <Pill key="s" tone="neutral">No subscription yet</Pill>],
            ["Period", sub?.current_period_start && sub?.current_period_end ? `${formatDate(sub.current_period_start)} to ${formatDate(sub.current_period_end)}` : "No current period"],
            ["Renewal", !sub?.current_period_end ? "None" : sub.cancel_at_period_end ? `Ends ${formatDate(sub.current_period_end)}, won't renew` : ["active", "renewal_due"].includes(sub.status) ? `Renews ${formatDate(sub.current_period_end)}` : "None"],
            ["Grace ends", s.grace_ends_at ? `${formatDateTime(s.grace_ends_at)}${s.grace_end_source === "computed" ? ", worked out from the billing rules" : ""}` : "Not in a grace period"],
            ["Payments", s.payments_live ? "Live" : "Off. Nothing is charged"],
            ...(readOnlyFact(s) ? [["Read only", readOnlyFact(s)]] : []),
          ]} />
          {s.plan_change && (
            <p className="bd-hint"><Pill tone="neutral">Open</Pill> A plan change from version {s.plan_change.from_version ?? "none"} to {s.plan_change.to_version}, {statusWord(s.plan_change.status).toLowerCase()} since {formatDate(s.plan_change.created_at)}.</p>
          )}
          <h3 className="bd-subhead">What happens next</h3>
          {steps.length ? (
            <ol className="bd-steps">
              {steps.map((st, i) => (
                <li key={i}>
                  <strong>{st.text}</strong>
                  <span>{st.at ? formatDateTime(st.at) : "No date set"}. {st.how}.</span>
                </li>
              ))}
            </ol>
          ) : (
            <div className="op-empty">
              Nothing is scheduled. {!sub ? "Steps show here once a subscription starts."
                : ["cancelled", "canceled", "expired"].includes(sub.status) ? "This subscription has ended." : "The billing rules have no next step for this status."}
            </div>
          )}
        </>
      )}
      {dialog && s && (
        <PlanChangeDialog businessId={businessId} current={s.plan} paymentsLive={s.payments_live === true} onClose={() => setDialog(false)}
          onDone={(o) => { setDialog(false); setOutcome(o); read.reload(); }} />
      )}
    </Card>
  );
}
