import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { Icon } from "@/Icon";
import { stateKind } from "./states.js";

const DEFAULTS = {
  empty: { icon: "inbox", title: "Nothing here yet", detail: "" },
  error: { icon: "error", title: "We couldn't load this", detail: "Nothing was changed. Check your connection and try again." },
  stale: { icon: "history", title: "Showing the last data we loaded", detail: "We couldn't refresh it. Try again in a moment." },
  denied: { icon: "lock", title: "You don't have access to this", detail: "Ask the business owner or an admin if you need it." },
};

// The states a screen shows instead of its content (UX-1): loading, empty, error, stale and denied each look different,
// and a failed load is never shown as empty.
// retrying: a retry is on its way, so Try again is off until it answers (UX-4).
export function StateView({ state: asked, title, detail, onRetry, retrying = false, rows = 3 }) {
  const state = stateKind(asked);
  if (state !== asked && import.meta.env?.DEV) console.warn(`StateView: unknown state "${asked}", shown as an error`);
  if (state === "loading") {
    return (
      <div role="status" aria-live="polite" className="zv tw:flex tw:flex-col tw:gap-3 tw:py-4">
        <span className="tw:sr-only">Loading</span>
        {Array.from({ length: rows }, (_, i) => (
          <Skeleton key={i} className="tw:h-[var(--zella-tap-min)] tw:w-full" />
        ))}
      </div>
    );
  }
  const d = DEFAULTS[state];
  const alert = state === "error" || state === "stale";
  return (
    <div
      role={alert ? "alert" : "status"}
      data-state={state}
      className="zv tw:flex tw:flex-col tw:items-center tw:gap-2 tw:px-4 tw:py-10 tw:text-center"
    >
      <Icon name={d.icon} size="lg" className={state === "error" ? "tw:text-destructive" : "tw:text-muted-foreground"} />
      <p className="tw:m-0 tw:text-lg tw:font-semibold tw:text-foreground">{title ?? d.title}</p>
      {(detail ?? d.detail) ? <p className="tw:m-0 tw:max-w-prose tw:text-base tw:text-muted-foreground">{detail ?? d.detail}</p> : null}
      {alert && onRetry ? (
        <Button variant="outline" className="tw:mt-2" onClick={onRetry} disabled={retrying}>
          <Icon name="refresh" size="sm" />
          Try again
        </Button>
      ) : null}
    </div>
  );
}
