import { Icon } from "../BusinessUI";
import { ZellaLoader } from "./ZellaLoader";

// The one empty state (owner, 13 Dec 2026; UX-11): what is missing, why it matters in one line, and the action that
// fixes it. Never "Not available" or a blank box. compact: inside a card or a table cell. alert: a failed load, announced
// at once to screen readers instead of politely after what they are reading.
export function EmptyState({ icon = "inbox", title, children, action, secondary, compact = false, alert = false }) {
  // a "Loading…" title is a wait, not an empty state, wherever it comes from
  if (typeof title === "string" && /^loading\b/i.test(title)) return <ZellaLoader label={title.replace(/[.…]+$/, "")} />;
  return (
    <div className={`zv-empty${compact ? " compact" : ""}`} role={alert ? "alert" : "status"}>
      {icon && <span className="zv-empty-icon" aria-hidden="true"><Icon name={icon} /></span>}
      <div className="zv-empty-body">
        {title && <strong className="zv-empty-title">{title}</strong>}
        {children && <div className="zv-empty-text">{children}</div>}
        {(action || secondary) && <div className="zv-empty-actions">{action}{secondary}</div>}
      </div>
    </div>
  );
}
