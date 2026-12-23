import { paymentStopBanner } from "./paymentStop";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Icon } from "./BusinessUI";

// The failed payment stop banner (R12e), in the owner's shadcn UI Kit: Alert and Button, tokens only, 44px targets on
// touch. Words first, one primary action for owners (UX-7). A failed read is a neutral notice, or the last answer marked
// out of date, each with Try again (CodeAnt on #683). The words come from paymentStopBanner (paymentStop.js).
const TONE = {
  alert: "tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]",
  notice: "tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]",
  neutral: "",
};
export function PaymentStopBanner({ role, stop, onGo, onRetry }) {
  const b = paymentStopBanner(role, stop);
  if (!b) return null;
  const kind = b.tone === "neutral" ? "neutral" : role === "owner" || role === "admin" ? "alert" : "notice";
  return (
    <Alert className={`tw:mb-4 ${TONE[kind]}`} role={b.tone === "neutral" ? "status" : "alert"}
      data-payment-stop={b.tone === "neutral" ? "unknown" : kind === "alert" ? "manage" : "notice"}>
      <Icon name={b.tone === "neutral" ? "info" : "error"} size="sm" />
      <AlertTitle className="tw:line-clamp-none tw:whitespace-normal">
        {b.kicker && <span className="tw:mr-1 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wide">{b.kicker}</span>}
        {b.title}
      </AlertTitle>
      {(b.body || b.stale || b.action || b.retry) && (
        <AlertDescription className="tw:text-[var(--zella-text)]">
          {b.body && <p>{b.body}</p>}
          {b.stale && <p className="ba-stale">{b.stale}</p>}
          {(b.action || b.retry) && (
            <div className="tw:mt-1 tw:flex tw:flex-wrap tw:gap-2">
              {b.action && <Button type="button" className="tw:h-[var(--zella-tap-min)]" onClick={() => onGo(b.page)}>{b.action}</Button>}
              {b.retry && <Button type="button" variant="outline" className="tw:h-[var(--zella-tap-min)]" onClick={onRetry}>Try again</Button>}
            </div>
          )}
        </AlertDescription>
      )}
    </Alert>
  );
}
