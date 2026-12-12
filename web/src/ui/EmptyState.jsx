import { Icon } from "../BusinessUI";

// The one empty state (owner, 13 Dec 2026; UX-11): what is missing, why it matters in one line, and the action that
// fixes it. Never "Not available" or a blank box. compact: inside a card or a table cell.
export function EmptyState({ icon = "inbox", title, children, action, secondary, compact = false }) {
  return (
    <div className={`zv-empty${compact ? " compact" : ""}`} role="status">
      {icon && <span className="zv-empty-icon" aria-hidden="true"><Icon name={icon} /></span>}
      <div className="zv-empty-body">
        {title && <strong className="zv-empty-title">{title}</strong>}
        {children && <div className="zv-empty-text">{children}</div>}
        {(action || secondary) && <div className="zv-empty-actions">{action}{secondary}</div>}
      </div>
    </div>
  );
}
