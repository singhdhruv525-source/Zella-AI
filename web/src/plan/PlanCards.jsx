// Choose a plan: Billing (a two option radio group) before Plan (a radio group of cards), then Compare plans. Every
// price and limit is the price list's (options); nothing here is typed by hand. Keyboard: each group is one tab stop;
// arrows, Home and End move and select (roving tabindex). On a narrow screen the cards are a scroll snap track with
// Previous and Next. Shared pieces: .bp-seg (billing.css), Badge, the owner buttons, .owner-table, .zs-vc-dot.
import { useEffect, useId, useRef, useState } from "react";
import { Icon } from "../Icon";
import { Badge } from "../wizard/fields";
import { PLAN_KEYS, billingNote, cardView, compareRows, minimumText, priceListLabel } from "./planModel.js";
import { tierLabel, webCrmLine } from "../lib/tiers.js";
import "../billing.css";
import "../settings/settings.css";

// arrow keys for a radio group: the index to select, or null
function moveKey(key, i, n) {
  if (key === "ArrowRight" || key === "ArrowDown") return (i + 1) % n;
  if (key === "ArrowLeft" || key === "ArrowUp") return (i - 1 + n) % n;
  if (key === "Home") return 0;
  if (key === "End") return n - 1;
  return null;
}

function useRadios(values, value, onPick, disabled) {
  const refs = useRef([]);
  const at = Math.max(0, values.indexOf(value));
  const props = (v, i) => ({
    role: "radio", "aria-checked": v === value, tabIndex: i === at ? 0 : -1, "aria-disabled": disabled || undefined,
    ref: (el) => { refs.current[i] = el; },
    onClick: () => { if (!disabled) onPick(v); },
    onKeyDown: (e) => {
      if (disabled) return;
      if (e.key === " " || e.key === "Enter") { e.preventDefault(); onPick(v); return; }
      const j = moveKey(e.key, i, values.length);
      if (j === null) return;
      e.preventDefault();
      onPick(values[j]);
      refs.current[j]?.focus();
    },
  });
  return { props, refs };
}

export function BillingChoice({ value, onPick, disabled, note = "" }) {
  const id = useId();
  const { props } = useRadios(["monthly", "yearly"], value, onPick, disabled);
  return (
    <>
      <span className="ps-label" id={`${id}-l`}>Billing</span>
      <div className="bp-seg" role="radiogroup" aria-labelledby={`${id}-l`}>
        <button type="button" {...props("monthly", 0)}>Monthly</button>
        <button type="button" {...props("yearly", 1)}>Yearly{note && <Badge tone="success">{note}</Badge>}</button>
      </div>
      {value === "yearly" && <p className="ps-hint">Billed annually. Minutes, texts and emails reset monthly.</p>}
    </>
  );
}

// the card's rows: the price list's limits, then which plans get the web CRM as the last row, in the same row style
function Limits({ lines, tier }) {
  return (
    <ul className="ps-limits">
      {lines.map((parts, i) => <li key={i}>{parts.map(([k, t], j) => (k === "b" ? <b key={j}>{t}</b> : <span key={j}>{t}</span>))}</li>)}
      <WebCrm tier={tier} />
    </ul>
  );
}

// "Web CRM and app" with a tick, or "App only" with a cross (D-278); the words carry it, the icon repeats it
function WebCrm({ tier }) {
  const l = webCrmLine(tier);
  return <li className={`ps-access is-${l.tone}`}><Icon name={l.icon} /><span>{l.text}</span></li>;
}

function SkeletonCard() {
  return (
    <div className="ps-plan is-skel" aria-hidden="true">
      <div className="ps-sk h-lg w-half" />
      <div className="ps-sk h-xl w-60" />
      <div className="ps-sk w-70" />
      {[0, 1, 2, 3, 4].map((i) => <div key={i} className="ps-sk" />)}
    </div>
  );
}

export function PlanCards({ options, tier, interval, onTier, onInterval, disabled, phase, onRetry, changedAt }) {
  const id = useId();
  const [compare, setCompare] = useState(false);
  const { props, refs } = useRadios(PLAN_KEYS, tier, onTier, disabled);
  const track = useRef(null);
  const first = useRef(true);
  const at = PLAN_KEYS.indexOf(tier);
  const minimum = minimumText(options?.custom?.eligibility);

  // the selected card is centred in the track on load and on every change (the track scrolls, never the page)
  useEffect(() => {
    const t = track.current, el = refs.current[at];
    if (!t || !el || t.scrollWidth <= t.clientWidth) return;
    const reduce = typeof window !== "undefined" && window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    t.scrollTo({ left: el.offsetLeft - (t.clientWidth - el.clientWidth) / 2, behavior: reduce || first.current ? "auto" : "smooth" });
    first.current = false;
  }, [at, refs, phase]);

  const step = (d) => onTier(PLAN_KEYS[Math.min(PLAN_KEYS.length - 1, Math.max(0, (at < 0 ? 0 : at) + d))]);
  const label = priceListLabel(options?.catalogVersion);

  return (
    <section className="ps-card" aria-labelledby={`${id}-h`}>
      <div className="ps-card-head">
        <h2 id={`${id}-h`}>Choose a plan</h2>
        {label && <span className="ps-admin-note">{label}{changedAt ? `, updated ${changedAt}` : ""}</span>}
      </div>
      <p className="ps-incl"><Icon name="check" />Every plan includes the AI receptionist and the Zella Voice app with its CRM.</p>

      {phase === "nolist" ? (
        <div className="banner-warning is-band" role="alert">
          <Icon name="warning" />
          <div><strong>No price list is published yet. Tell the Zella Voice owner.</strong><p>Plans can't be chosen until there is one. Nothing was saved.</p></div>
          {onRetry && <button type="button" className="owner-secondary-button" onClick={onRetry}>Check again</button>}
        </div>
      ) : phase === "error" ? (
        <div className="zs-banner error is-band" role="alert">
          <Icon name="warning" />
          <div><strong>The price list didn't load.</strong><p>Nothing was saved. Check your connection, then try again.</p></div>
          {onRetry && <button type="button" className="owner-secondary-button" onClick={onRetry}>Try again</button>}
        </div>
      ) : (
        <>
          <BillingChoice value={interval} onPick={onInterval} disabled={disabled || phase === "loading"} note={options ? billingNote(options) : ""} />
          <span className="ps-label" id={`${id}-p`}>Plan</span>
          {phase === "loading" ? (
            <>
              <p className="ps-hint" role="status">Loading the price list…</p>
              <div className="ps-plans" aria-busy="true">{PLAN_KEYS.map((k) => <SkeletonCard key={k} />)}</div>
            </>
          ) : (
            <>
              <div className="ps-plans" role="radiogroup" aria-labelledby={`${id}-p`} ref={track}>
                {PLAN_KEYS.map((k, i) => {
                  const sel = k === tier;
                  const head = (
                    <span className="ps-plan-nm"><span className="ps-radio" aria-hidden="true" />{tierLabel(k)}{sel && <Badge>Selected</Badge>}</span>
                  );
                  if (k === "custom") {
                    return (
                      <div key={k} className="ps-plan" {...props(k, i)} aria-describedby={minimum ? `${id}-min` : undefined}>
                        {head}
                        <div className="ps-blurb">For larger businesses<span>Custom pricing</span></div>
                        {minimum && <div className="ps-min" id={`${id}-min`}>{minimum}</div>}
                        <Limits lines={[]} tier={k} />
                      </div>
                    );
                  }
                  const c = cardView(options, k, interval);
                  return (
                    <div key={k} className="ps-plan" {...props(k, i)}>
                      {head}
                      <div className="ps-price">{c.price}<span className="ps-unit">{c.per}</span></div>
                      <div className="ps-setup">{c.setup}</div>
                      <Limits lines={c.limits} tier={k} />
                    </div>
                  );
                })}
              </div>
              <div className="ps-track-nav">
                <button type="button" className="owner-secondary-button ps-arrow" aria-label="Previous plan" disabled={disabled || at <= 0} onClick={() => step(-1)}><Icon name="chevron_left" /></button>
                <span className="ps-dots">
                  {PLAN_KEYS.map((k) => <span key={k} className={`zs-vc-dot${k === tier ? " on" : ""}`} aria-hidden="true" />)}
                  <span>{at >= 0 ? `${at + 1} of ${PLAN_KEYS.length}` : `${PLAN_KEYS.length} plans`}</span>
                </span>
                <button type="button" className="owner-secondary-button ps-arrow" aria-label="Next plan" disabled={disabled || at >= PLAN_KEYS.length - 1} onClick={() => step(1)}><Icon name="chevron_right" /></button>
              </div>
              <ComparePlans options={options} interval={interval} open={compare} onToggle={() => setCompare((o) => !o)} />
            </>
          )}
        </>
      )}
    </section>
  );
}

function ComparePlans({ options, interval, open, onToggle }) {
  const id = useId();
  const { cols, rows } = compareRows(options, interval);
  return (
    <>
      <div className="ps-disclose">
        <button type="button" className="owner-secondary-button" aria-expanded={open} aria-controls={`${id}-t`} onClick={onToggle}>Compare plans <Icon name="expand_more" /></button>
      </div>
      {open && (
        <div id={`${id}-t`}>
          {rows.length === 0 ? <p className="ps-hint">The price list doesn't set any other limits.</p> : (
            <div className="owner-table-wrap" role="region" aria-label="Compare plans" tabIndex={0}>
              <table className="owner-table">
                <caption className="ps-sr">Compare plans: limits that aren't on the plan cards</caption>
                <thead><tr><th scope="col">Limit</th>{cols.map((c) => <th key={c} scope="col">{c}</th>)}</tr></thead>
                <tbody>
                  {rows.map((r) => (
                    <tr key={r.label}><th scope="row">{r.label}</th>{r.cells.map((v, i) => <td key={i}>{v || <span className="ps-sr">Not in the price list</span>}</td>)}</tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          <p className="ps-hint">A blank cell means the price list doesn't set that limit. Custom values are the ones agreed for the business.</p>
        </div>
      )}
    </>
  );
}
