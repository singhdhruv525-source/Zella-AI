import { paymentStopBanner } from "./paymentStop";

// One banner, in the shell's banner pattern (ba-banner alert): words first, one primary action for owners (UX-7).
// A failed read is a neutral notice, or the last answer marked out of date, each with Try again (CodeAnt on #683).
export function PaymentStopBanner({ role, stop, onGo, onRetry }) {
  const b = paymentStopBanner(role, stop);
  if (!b) return null;
  return (
    <div className={b.tone === "neutral" ? "ba-banner" : "ba-banner alert"} role={b.tone === "neutral" ? "status" : "alert"}
      data-payment-stop={b.tone === "neutral" ? "unknown" : role === "owner" || role === "admin" ? "manage" : "notice"}>
      <span>
        {b.kicker && <><span className="ba-kicker">{b.kicker}</span>{" "}</>}
        <strong>{b.title}</strong>{b.body && <> {b.body}</>}
        {b.stale && <span className="ba-stale"> {b.stale}</span>}
      </span>
      {b.action && <button type="button" className="ba-btn primary sm" onClick={() => onGo(b.page)}>{b.action}</button>}
      {b.retry && <button type="button" className="ba-btn sm" onClick={onRetry}>Try again</button>}
    </div>
  );
}
