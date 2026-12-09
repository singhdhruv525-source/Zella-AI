import { useEffect, useState } from "react";
import { payableBillListed, paymentStopBanner } from "./paymentStop";

// One banner, in the shell's banner pattern (ba-banner alert): words first, one primary action for owners (UX-7).
// A failed read is a neutral notice, or the last answer marked out of date, each with Try again (CodeAnt on #683).
// An owner's fresh unpaid renewal reads the invoices (the existing zella_owner_invoices read, loadInvoices) to offer Pay
// now only with a payable plan bill listed (coordinator's option A on #691); a failed read is not known.
export function PaymentStopBanner({ role, stop, onGo, onRetry, loadInvoices }) {
  const wants = role === "owner" && stop?.paused === true && stop?.reason === "renewal_unpaid" && !stop?.stale && !stop?.unknown;
  // { since, value }: the answer for this stop only (an older stop's answer is never used)
  const [bill, setBill] = useState({ since: undefined, value: null });
  // read again with each read of the stop (the shell polls it), so a bill listed later is found; the last answer stays
  // shown meanwhile, and a failed read is not known
  useEffect(() => {
    if (!wants || !loadInvoices) return undefined;
    let live = true;
    const since = stop?.since;
    Promise.resolve().then(loadInvoices).then((rows) => { if (live) setBill({ since, value: payableBillListed(rows) }); },
      () => { if (live) setBill({ since, value: null }); });
    return () => { live = false; };
  }, [wants, stop]); // eslint-disable-line react-hooks/exhaustive-deps
  const billPayable = bill.since === stop?.since ? bill.value : null;
  const b = paymentStopBanner(role, stop, { billPayable: wants ? billPayable : null });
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
