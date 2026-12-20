// Shared parts of the Security and abuse and Audit logs pages in the owner's shadcn UI Kit (owner approved mock-ups,
// 20 Dec 2026; web/src/dev/KitSecurityAudit.jsx): the page heading, one row of tabs, number cards, labelled fields,
// fact rows and the empty value.
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { Icon } from "@/Icon";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";

// An empty value shows a small en dash alone (owner, 20 Dec 2026). A value that failed to load says so in words.
// TODO: swap to the shared empty value helper once claude/empty-value-dash merges.
export const EMPTY = "\u2013";
export const Empty = () => <span className="tw:text-muted-foreground" aria-label="Not set" title="Not set">{EMPTY}</span>;
const orEmpty = (v) => (v === null || v === undefined || v === "" ? <Empty /> : v);

export function Heading({ title, text, actions }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
      <div className="tw:min-w-0">
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">{title}</h1>
        {text && <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">{text}</p>}
      </div>
      {actions && <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">{actions}</div>}
    </div>
  );
}

// One row of tabs across the top (WAI-ARIA tabs: Left, Right, Home and End move between them).
export function TabRow({ label, tabs, current, onSelect, idPrefix }) {
  const keys = tabs.map(([k]) => k);
  const move = (e) => {
    const i = keys.indexOf(current);
    const next = { ArrowRight: keys[(i + 1) % keys.length], ArrowLeft: keys[(i - 1 + keys.length) % keys.length], Home: keys[0], End: keys[keys.length - 1] }[e.key];
    if (!next) return;
    e.preventDefault();
    onSelect(next);
    requestAnimationFrame(() => document.getElementById(`${idPrefix}-tab-${next}`)?.focus());
  };
  return (
    <div role="tablist" aria-label={label} onKeyDown={move}
      className="tw:-mb-px tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
      {tabs.map(([key, text]) => {
        const on = current === key;
        return (
          <button key={key} id={`${idPrefix}-tab-${key}`} type="button" role="tab" aria-selected={on} tabIndex={on ? 0 : -1}
            onClick={() => onSelect(key)}
            className={`tw:inline-flex ${TAP} tw:shrink-0 tw:items-center tw:gap-2 tw:whitespace-nowrap tw:border-0 tw:border-b-2 tw:border-solid tw:bg-transparent tw:px-3 tw:text-sm ${on ? "tw:border-[var(--zella-live)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground tw:hover:text-foreground"}`}>
            {text}
          </button>
        );
      })}
    </div>
  );
}

const TINT = {
  warning: "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]", danger: "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]",
  success: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]", neutral: "tw:bg-[var(--zella-subtle)] tw:text-foreground",
};
export function Stat({ label, value, icon, tone = "neutral" }) {
  return (
    <Card className="tw:gap-2 tw:py-4">
      <CardContent className="tw:flex tw:items-center tw:gap-3 tw:px-4">
        <span aria-hidden="true" className={`tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-control)] ${TINT[tone] ?? TINT.neutral}`}><Icon name={icon} size="sm" /></span>
        <div className="tw:min-w-0">
          <div className="tw:text-2xl tw:font-semibold tw:leading-tight">{value}</div>
          <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
        </div>
      </CardContent>
    </Card>
  );
}

export function Field({ label, hint, children, id }) {
  return (
    <div className="tw:grid tw:min-w-0 tw:content-start tw:gap-1.5 tw:[&>[data-slot=native-select-wrapper]]:w-full">
      <Label htmlFor={id}>{label}</Label>
      {children}
      {hint && <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{hint}</p>}
    </div>
  );
}

export function Facts({ rows }) {
  return (
    <dl className="tw:m-0 tw:divide-y tw:divide-border">
      {rows.map(([k, v]) => (
        <div key={k} className="tw:grid tw:grid-cols-[8rem_minmax(0,1fr)] tw:gap-3 tw:py-2.5 tw:text-sm">
          <dt className="tw:text-muted-foreground">{k}</dt>
          <dd className="tw:m-0 tw:min-w-0 tw:break-words">{orEmpty(v)}</dd>
        </div>
      ))}
    </dl>
  );
}

// A read that failed: said in words, with Try again (never a dash).
export function LoadError({ title, error, onRetry, children }) {
  return (
    <Alert variant="destructive" role="alert">
      <Icon name="error" size="sm" />
      <AlertTitle>{title}</AlertTitle>
      <AlertDescription>
        <p className="tw:m-0">{error}{children ? <> {children}</> : null}</p>
        {onRetry && <Button type="button" variant="outline" className={`${TAP} tw:mt-2`} onClick={onRetry}><Icon name="refresh" size="sm" /> Try again</Button>}
      </AlertDescription>
    </Alert>
  );
}

export function Notice({ children, tone = "success" }) {
  if (!children) return null;
  const cls = tone === "success" ? "tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)]" : "tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)]";
  return (
    <Alert className={cls} role="status">
      <Icon name={tone === "success" ? "check_circle" : "info"} size="sm" />
      <AlertDescription>{children}</AlertDescription>
    </Alert>
  );
}
