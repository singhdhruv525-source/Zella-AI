// One summary, four parts: what the owner pays, the profit check (the owner and the partner only), where the save
// stands, and the one primary action. On a narrow screen the action moves to a bar pinned to the bottom. Amounts are
// worked out from the server's prices in integer cents (planModel.summaryView); nothing is shown as saved until the
// server says so (UX-2).
import { useId } from "react";
import { Icon } from "../Icon";
import { formatInstant, viewerZone } from "../lib/time";
import { moneyText } from "../lib/money.js";
import { tierLabel } from "../lib/tiers.js";

function Pay({ phase, s }) {
  if (phase === "loading") {
    return (
      <div aria-hidden="true">
        <div className="ps-sk" style={{ width: "60%", marginTop: 14 }} /><div className="ps-sk" style={{ marginTop: 10 }} />
        <div className="ps-sk" style={{ marginTop: 10 }} /><div className="ps-sk" style={{ width: "40%", height: 26, marginTop: 16 }} />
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
      <p className="ps-small" style={{ marginTop: 2 }}>Only approvers see this.</p>
      <div className="ps-profit">
        <span className={`ps-chip ${m.tone}`}>{m.word}</span>
        {Number.isFinite(m.pct) ? <span>Estimated margin <strong>{m.pct}%</strong></span> : <span className="ps-small" style={{ margin: 0 }}>{m.note}</span>}
      </div>
      {Number.isFinite(m.pct) && m.note && <p className="ps-small">{m.note}</p>}
      {Number.isFinite(m.pct) && Number.isFinite(m.target) && <p className="ps-small">Target {m.target}%.</p>}
    </div>
  );
}

function SaveState({ plan, versions, dirty, custom, said }) {
  let body;
  const zone = viewerZone();
  if (plan) {
    body = (
      <><Icon name="check" /><div><p>Version {plan.version} saved{plan.saved_at ? ` on ${formatInstant(plan.saved_at, zone)}` : ""}.</p>
        {dirty && <p className="is-warn">You have changes that aren't saved.</p>}
        {versions?.length > 0 && (
          <details className="ps-versions"><summary>Version history</summary>
            <ul>{versions.map((v) => <li key={v.id ?? v.version}>Version {v.version}, {tierLabel(v.tier)}, {moneyText(v.price_cents, "USD")} {v.billing_interval === "yearly" ? "a year" : "a month"}, {formatInstant(v.saved_at, zone, { style: "date" })}</li>)}</ul>
          </details>
        )}</div></>
    );
  } else if (custom?.status === "waiting") body = <><Icon name="schedule" /><p>{custom.sent ? `Request sent ${custom.sent}. ` : ""}No plan is saved until it is approved.</p></>;
  else if (custom?.status === "declined") body = <><Icon name="cancel" /><p>Request declined. No plan is saved.</p></>;
  else if (custom?.status === "draft") body = <><Icon name="info" /><p>No plan is saved. Sending creates a request; the plan is saved once it is approved.</p></>;
  else body = <span className="ps-chip">Not saved yet</span>;
  return (
    <div className="ps-sec">
      <div className="ps-state" role="status">{body}</div>
      {said?.text && said.kind === "done" && <p className="ps-said" role="status">{said.text}</p>}
    </div>
  );
}

export function Said({ said, onReload }) {
  if (!said?.text || said.kind === "done") return null;
  return (
    <div className="ps-said is-bad" role="alert">
      <p style={{ margin: 0 }}>{said.text}</p>
      {(said.kind === "lost" || said.reload) && onReload && <button type="button" className="ps-btn sm" onClick={onReload}>Reload</button>}
    </div>
  );
}

export function PlanSummary({ phase, s, margin, costsVisible, plan, versions, dirty, custom, action, busy, onAction, said, onReload }) {
  const id = useId();
  return (
    <aside className="ps-card ps-summary" aria-label="Summary">
      <div className="ps-sec"><h2>What the owner pays</h2><Pay phase={phase} s={s} /></div>
      {costsVisible && phase === "ready" && <Profit m={margin} />}
      {phase === "ready" && <SaveState plan={plan} versions={versions} dirty={dirty} custom={custom} said={said} />}
      <div className="ps-act">
        <button type="button" className="ps-btn pri wide" aria-disabled={action.disabled || busy || undefined} aria-describedby={action.why ? `${id}-why` : undefined}
          onClick={() => { if (!action.disabled && !busy) onAction(); }}>{busy ? "Saving…" : action.label}</button>
        {action.why && <p className="ps-why" id={`${id}-why`}>{action.disabled && <Icon name="info" />}{action.why}</p>}
        <Said said={said} onReload={onReload} />
      </div>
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
      <button type="button" className="ps-btn pri" aria-disabled={action.disabled || busy || undefined} title={action.why || undefined}
        onClick={() => { if (!action.disabled && !busy) onAction(); }}>{busy ? "Saving…" : action.phone}</button>
    </div>
    </>
  );
}
