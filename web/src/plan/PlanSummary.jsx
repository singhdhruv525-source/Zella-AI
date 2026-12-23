// One summary, four parts: what the owner pays, the profit check (the Zella Voice owner and the partner only, D-72),
// where the save stands, and the one primary action. On a narrow screen the action moves to a bar pinned to the bottom. Amounts are worked out from the
// price list's prices in integer cents (planModel.summaryView); nothing is shown as saved until the database says so
// (UX-2). Built from the owner's shadcn UI Kit (owner approved mock-up create-plan, 15 Dec 2026): Card, Button and the
// status badge.
import { useId } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { StatusBadge as Badge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "../Icon";
import { formatInstant, viewerZone } from "../lib/time";
import { moneyText } from "../lib/money.js";
import { tierLabel } from "../lib/tiers.js";

const BADGE = { good: "success", bad: "danger" };

function Pay({ phase, s }) {
  if (phase === "loading") {
    return (
      <div className="ps-skel" aria-hidden="true">
        <div className="ps-sk w-60" /><div className="ps-sk" /><div className="ps-sk" /><div className="ps-sk h-xl w-40" />
      </div>
    );
  }
  if (phase === "error") return <div className="ps-nothing"><b>Prices aren't loaded.</b><p>Totals show once the price list loads.</p></div>;
  if (phase === "nolist") return <div className="ps-nothing"><b>No price list yet.</b><p>Totals show once the Zella Voice owner publishes one.</p></div>;
  if (!s.amounts) {
    if (!s.nothing) return null;
    return (
      <>
        {s.title && <div className="ps-sum-plan"><span>{s.title}</span></div>}
        <div className="ps-nothing"><b>{s.nothing.title}</b><p>{s.nothing.text}</p></div>
      </>
    );
  }
  return (
    <>
      <div className="ps-sum-plan"><span>{s.title}</span></div>
      <dl className="ps-rows">
        {s.rows.map((r) => (
          <div key={r.label} className={`ps-r${r.sub ? " sub" : ""}${r.minus ? " minus" : ""}`}><dt>{r.label}</dt><dd>{r.value}</dd></div>
        ))}
      </dl>
      <div className="ps-total">
        <div className="ps-big"><span>{s.total.label}</span><strong>{s.total.amount}</strong></div>
        {s.total.lines.map((l) => <p key={l}>{l}</p>)}
        <p className="ps-tax">{s.total.tax}</p>
      </div>
    </>
  );
}

function Profit({ m }) {
  return (
    <div className="ps-sec" aria-live="polite">
      <div className="ps-profit-head"><h3>Profit check</h3><Icon name="lock" /></div>
      <p className="ps-small is-tight">Visible only to the two owners.</p>
      <div className="ps-profit">
        <Badge tone={BADGE[m.tone] ?? "neutral"}>{m.word}</Badge>
        {Number.isFinite(m.pct) ? <span>Estimated margin <strong>{m.pct}%</strong></span> : <span className="ps-small is-flush">{m.note}</span>}
      </div>
      {Number.isFinite(m.pct) && m.note && <p className="ps-small">{m.note}</p>}
      {/* the server's own monthly figures (REQ-BIL-55), only when it sent them */}
      {Number.isFinite(m.pct) && (m.cost || m.revenue) && (
        <dl className="ps-rows">
          {m.revenue && <div className="ps-r"><dt>Estimated monthly revenue</dt><dd>{m.revenue}</dd></div>}
          {m.cost && <div className="ps-r"><dt>Estimated monthly cost</dt><dd>{m.cost}</dd></div>}
        </dl>
      )}
      {/* only a target the database sent; never a number of our own */}
      {Number.isFinite(m.pct) && Number.isFinite(m.target) && <p className="ps-small">{`Target margin: ${m.target}%`}</p>}
    </div>
  );
}

function SaveState({ plan, versions, dirty, custom, said, justSaved }) {
  const zone = viewerZone();
  let body;
  // right after a save, before the saved plan has loaded: only what happened, never "Not saved yet"
  if (justSaved) body = <><Icon name="check" /><p>{justSaved}</p></>;
  else if (plan) {
    body = (
      <><Icon name="check" /><div><p>Version {plan.version} saved{plan.saved_at ? ` on ${formatInstant(plan.saved_at, zone)}` : ""}.</p>
        {dirty && <p className="is-warn">You have changes that aren't saved.</p>}
        {versions?.length > 0 && (
          <details className="ps-versions"><summary>Version history</summary>
            <ul>{versions.map((v) => <li key={v.id ?? v.version}>Version {v.version}, {tierLabel(v.tier)}, {moneyText(v.price_cents, "USD")}{v.billing_interval === "yearly" ? "/year" : "/month"}, {formatInstant(v.saved_at, zone, { style: "date" })}</li>)}</ul>
          </details>
        )}</div></>
    );
  } else if (custom?.status === "waiting") body = <><Icon name="schedule" /><p>{custom.sent ? `Request sent ${custom.sent}. ` : ""}No plan is saved until it is approved.</p></>;
  else if (custom?.status === "declined") body = <><Icon name="cancel" /><p>Request declined. No plan is saved.</p></>;
  else if (custom?.status === "draft") body = <><Icon name="info" /><p>Nothing saved yet. The plan is saved once the request is approved.</p></>;
  else body = <Badge>Not saved yet</Badge>;
  return (
    <div className="ps-sec">
      <div className="ps-state" role="status">{body}</div>
      {said?.text && said.kind === "done" && !justSaved && <p className="ps-said" role="status">{said.text}</p>}
    </div>
  );
}

export function Said({ said, onReload }) {
  if (!said?.text || said.kind === "done") return null;
  return (
    <div className="ps-said is-bad" role="alert">
      <p>{said.text}</p>
      {(said.kind === "lost" || said.reload) && onReload && <Button type="button" variant="outline" size="sm" onClick={onReload}>Reload</Button>}
    </div>
  );
}

export function PlanSummary({ phase, s, margin, costsVisible, plan, versions, dirty, custom, action, busy, onAction, said, onReload, justSaved = "" }) {
  const id = useId();
  return (
    <aside className="ps-summary" aria-label="Summary">
     <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
      <div className="ps-sec"><h2 className="tw:text-base">What the owner pays</h2><Pay phase={phase} s={s} /></div>
      {costsVisible && phase === "ready" && margin && <Profit m={margin} />}
      {phase === "ready" && <SaveState plan={plan} versions={versions} dirty={dirty} custom={custom} said={said} justSaved={justSaved} />}
      <div className="ps-act">
        <Button type="button" className="tw:w-full" aria-disabled={action.disabled || busy || undefined} aria-describedby={action.why ? `${id}-why` : undefined}
          onClick={() => { if (!action.disabled && !busy) onAction(); }}>{busy ? "Saving…" : action.label}</Button>
        {action.why && <p className="ps-why" id={`${id}-why`}>{action.disabled && <Icon name="info" />}{action.why}</p>}
        <Said said={said} onReload={onReload} />
      </div>
     </Card>
    </aside>
  );
}

export function PhoneBar({ bar, action, busy, onAction, said, onReload }) {
  return (
    <>
      <div className="ps-phone-note">
        {action.why && <p className="ps-why">{action.disabled && <Icon name="info" />}{action.why}</p>}
        <Said said={said} onReload={onReload} />
      </div>
      <div className="ps-bar" role="region" aria-label="Plan total">
        <div className="ps-bar-what"><span>{bar.what}</span><strong>{bar.amount}</strong></div>
        <Button type="button" aria-disabled={action.disabled || busy || undefined} title={action.why || undefined}
          onClick={() => { if (!action.disabled && !busy) onAction(); }}>{busy ? "Saving…" : action.phone}</Button>
      </div>
    </>
  );
}
