// The slim head of a view, used by the price list draft (PriceDraft.jsx). The old Plans home that lived here was
// replaced by the Plans and offers page in the UI Kit (admin/plansKit, owner, 20 Dec 2026).
import "./plansOffers.css";

export function AreaTop({ title, sub, children, headingRef }) {
  return (
    <div className="po-top">
      <h2 ref={headingRef} tabIndex={headingRef ? -1 : undefined}>{title}</h2>
      <span className="po-sub po-muted">{sub}</span>
      {children}
    </div>
  );
}
