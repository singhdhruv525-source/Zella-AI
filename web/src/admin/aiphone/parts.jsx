// Small pieces every AI and phone view uses: a status dot with its word, a big number tile, chips, facts, a step line,
// the "Not built yet" block and one place that shows a read's loading, failed, refused, not installed and stale states
// (UX-1, UX-10, UX-14).
import { clock } from "./useRead";

export function St({ tone = "ok", children }) {
  return <span className={`ap-st ${tone}`}>{children}</span>;
}

export function Tile({ label, value, grey, lines = [], warn = false, need = false, bar = null, onOpen, openLabel }) {
  const body = (
    <>
      <span>{label}</span>
      {value !== null ? <b>{value}</b> : <b className="grey">{grey ?? "Not available"}</b>}
      {bar !== null && <div className="ap-bullet" aria-hidden="true"><i style={{ width: `${Math.round(bar * 100)}%` }} /><u /></div>}
      {lines.map((l, i) => <small key={i} className={warn && i === 1 ? "w" : ""}>{l}</small>)}
    </>
  );
  return onOpen
    ? <button type="button" className={`ap-tile${need ? " need" : ""}`} onClick={onOpen} aria-label={openLabel ? `${label}: ${value ?? grey}. ${openLabel}` : undefined}>{body}</button>
    : <div className={`ap-tile${need ? " need" : ""}`}>{body}</div>;
}

export function Chips({ label, items, value, onChange, scroll = true }) {
  return (
    <div className={`ap-chips${scroll ? " scroll" : ""}`} role="group" aria-label={label}>
      {items.map((c) => (
        <button key={c.key} type="button" className="ap-chip" aria-pressed={value === c.key} onClick={() => onChange(c.key)}>
          {c.label}{c.count !== null && <b>{typeof c.count === "number" ? c.count.toLocaleString("en-US") : c.count}</b>}
        </button>
      ))}
    </div>
  );
}

export function KV({ rows }) {
  return (
    <dl className="ap-kv">
      {rows.filter(Boolean).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
    </dl>
  );
}

export function Steps({ steps, label }) {
  return (
    <ol className="ap-steps" aria-label={label}>
      {steps.map((s) => <li key={s.label} className={s.state === "todo" ? "" : s.state}>{s.label}{s.state === "now" ? <span className="ap-sr"> (now)</span> : null}</li>)}
    </ol>
  );
}

// Something the design shows that the server doesn't have yet: said plainly, with what it needs. Never a fake number.
export function NotBuilt({ title, children }) {
  return (
    <div className="ap-nb" data-state="not-built">
      <St tone="grey">Not built yet</St>
      <b>{title}</b>
      {children && <span className="ap-muted">{children}</span>}
    </div>
  );
}

// The states of one read. `children(data)` draws it once loaded; while loading, `skeleton` keeps the real layout.
export function ReadState({ r, what, skeleton = null, children }) {
  if (r.status === "loading") return skeleton ?? <Skel h={120} label={`Loading ${what}`} />;
  if (r.status === "refused") return <div className="ap-nb" data-state="refused"><St tone="grey">Not for your role</St><span className="ap-muted">{r.error || `Your admin role doesn't include ${what}.`}</span></div>;
  if (r.status === "not_installed") return <div className="ap-nb" data-state="not-installed"><St tone="grey">Not available yet</St><span className="ap-muted">The database update behind {what} isn't applied yet, so nothing is shown. Nothing was changed.</span></div>;
  if (r.status === "failed") {
    return (
      <div className="ap-err" role="alert" data-state="error">
        <p><b>Couldn&apos;t load {what}.</b> Nothing was changed.</p>
        {r.error && <p className="ap-muted">{r.error}</p>}
        <button type="button" className="ap-btn ghost" onClick={r.reload}>Try again</button>
      </div>
    );
  }
  return (
    <>
      {r.status === "stale" && (
        <div className="ap-stale" role="status" data-state="stale">
          <span>The latest refresh of {what} failed. Showing what loaded at {clock(r.okAt)}; it may be out of date.</span>
          <button type="button" className="ap-btn ghost" onClick={r.reload}>Try again</button>
        </div>
      )}
      {children(r.data)}
    </>
  );
}

export function Skel({ h = 80, label }) {
  return <div className="ap-skel" style={{ height: h }} role="status" aria-label={label ?? "Loading"} />;
}
