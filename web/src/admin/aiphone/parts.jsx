// Small pieces every AI and phone view uses, in the UI Kit (owner, 20 Dec 2026): a status badge with its word, a big
// number tile, chips, facts, a step line, the "Not built yet" block and one place that shows a read's loading, failed,
// refused, not installed and stale states (UX-1, UX-10, UX-14).
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { clock } from "./useRead";
import { K, toneOf } from "./kit.js";

export function St({ tone = "ok", children }) {
  return <StatusBadge tone={toneOf(tone)}>{children}</StatusBadge>;
}

const TILE = "tw:flex tw:flex-col tw:items-start tw:gap-1 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-4 tw:text-left tw:shadow-sm tw:[&>span]:text-sm tw:[&>span]:text-muted-foreground tw:[&>b]:text-2xl tw:[&>b]:font-semibold tw:[&>small]:text-xs tw:[&>small]:text-muted-foreground";
export function Tile({ label, value, grey, lines = [], warn = false, need = false, bar = null, onOpen, openLabel }) {
  const body = (
    <>
      <span>{label}</span>
      {value != null ? <b>{value}</b> : <b className="tw:!text-muted-foreground">{grey ?? "Not available"}</b>}
      {bar != null && <div className="tw:h-2 tw:w-full tw:overflow-hidden tw:rounded-full tw:bg-muted" aria-hidden="true"><i className="tw:block tw:h-full tw:bg-[var(--zella-live)]" style={{ width: `${Math.round(bar * 100)}%` }} /></div>}
      {lines.map((l, i) => <small key={i} className={warn && i === 1 ? "tw:!text-[var(--zella-warning)]" : ""}>{l}</small>)}
    </>
  );
  const cls = `${TILE} ${need ? "tw:border-[var(--zella-warning-border)]" : "tw:border-border"}`;
  return onOpen
    ? <button type="button" className={`${cls} tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:hover:bg-muted/50`} onClick={onOpen} aria-label={openLabel ? `${label}: ${value ?? grey}. ${openLabel}` : undefined}>{body}</button>
    : <div className={cls}>{body}</div>;
}

export function Chips({ label, items, value, onChange, scroll = true }) {
  return (
    <div className={`tw:flex tw:gap-2 ${scroll ? "tw:overflow-x-auto" : "tw:flex-wrap"}`} role="group" aria-label={label}>
      {items.map((c) => (
        <Button key={c.key} type="button" size="sm" variant={value === c.key ? "secondary" : "ghost"} className={K.tap} aria-pressed={value === c.key} onClick={() => onChange(c.key)}>
          {c.label}{c.count != null && <span className="tw:text-xs tw:text-muted-foreground">{typeof c.count === "number" ? c.count.toLocaleString("en-US") : c.count}</span>}
        </Button>
      ))}
    </div>
  );
}

export function KV({ rows }) {
  return (
    <dl className={K.kv}>
      {rows.filter(Boolean).map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
    </dl>
  );
}

export function Steps({ steps, label }) {
  return (
    <ol className={K.steps} aria-label={label}>
      {steps.map((s) => <li key={s.label} className={s.state === "todo" ? "" : s.state}>{s.label}{s.state === "now" ? <span className="tw:sr-only"> (now)</span> : s.state === "bad" ? <span className="tw:sr-only"> (held)</span> : null}</li>)}
    </ol>
  );
}

// Something the design shows that the server doesn't have yet: said plainly, with what it needs. Never a fake number.
export function NotBuilt({ title, children }) {
  return (
    <div className={K.nb} data-state="not-built">
      <St tone="grey">Not built yet</St>
      <b>{title}</b>
      {children && <span className="tw:text-muted-foreground">{children}</span>}
    </div>
  );
}

// The states of one read. `children(data)` draws it once loaded; while loading, `skeleton` keeps the real layout.
export function ReadState({ r, what, skeleton = null, children }) {
  if (r.status === "loading") return skeleton ?? <Skel h={120} label={`Loading ${what}`} />;
  if (r.status === "refused") return <div className={K.nb} data-state="refused"><St tone="grey">Not for your role</St><span className="tw:text-muted-foreground">{r.error || `Your admin role doesn't include ${what}.`}</span></div>;
  if (r.status === "not_installed") return <div className={K.nb} data-state="not-installed"><St tone="grey">Not available yet</St><span className="tw:text-muted-foreground">The database update behind {what} isn't applied yet, so nothing is shown. Nothing was changed.</span></div>;
  if (r.status === "failed") {
    return (
      <div className={K.err} role="alert" data-state="error">
        <p><b>Couldn&apos;t load {what}.</b> Nothing was changed.</p>
        {r.error && <p className="tw:text-muted-foreground">{r.error}</p>}
        <button type="button" className={K.ghost} onClick={r.reload}>Try again</button>
      </div>
    );
  }
  return (
    <>
      {r.status === "stale" && (
        <div className={K.stale} role="status" data-state="stale">
          <span>The latest refresh of {what} failed. Showing what loaded at {clock(r.okAt)}; it may be out of date.</span>
          <button type="button" className={K.ghost} onClick={r.reload}>Try again</button>
        </div>
      )}
      {children(r.data)}
    </>
  );
}

export function Skel({ h = 80, label }) {
  return <Skeleton className="tw:w-full tw:rounded-[var(--zella-radius-lg)]" style={{ height: h }} role="status" aria-label={label ?? "Loading"} />;
}
