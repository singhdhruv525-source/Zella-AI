// The approved CRM empty state (Empty, BusinessShared.jsx): what will appear here and how to get it (UX-11), with the
// page's own add button.
import { Empty } from "../BusinessShared";

export function EmptyState({ icon = "inbox", title, body, action }) {
  return (
    <Empty icon={icon} title={title}>
      {body && <p>{body}</p>}
      {action && <div className="ba-empty-actions">{action}</div>}
    </Empty>
  );
}
