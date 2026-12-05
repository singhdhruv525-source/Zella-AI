import { paymentStopBanner } from "./paymentStop";

// One banner, in the shell's banner pattern (ba-banner alert): words first, one primary action for owners (UX-7).
export function PaymentStopBanner({ role, stop, onGo }) {
  const b = paymentStopBanner(role, stop);
  if (!b) return null;
  return (
    <div className="ba-banner alert" role="alert" data-payment-stop={role === "owner" || role === "admin" ? "manage" : "notice"}>
      <span>
        <span className="ba-kicker">{b.kicker}</span>{" "}
        <strong>{b.title}</strong> {b.body}
      </span>
      {b.action && <button type="button" className="ba-btn primary sm" onClick={() => onGo(b.page)}>{b.action}</button>}
    </div>
  );
}
