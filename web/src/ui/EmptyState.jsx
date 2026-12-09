// What will appear here and how to get it (UX-11), with the page's own add button.
import { Icon } from "../Icon";

export function EmptyState({ icon = "inbox", title, body, action }) {
  return (
    <div className="zb-empty">
      <Icon name={icon} />
      <p className="zb-empty-title">{title}</p>
      {body && <p className="zb-empty-body">{body}</p>}
      {action && <div className="zb-empty-action">{action}</div>}
    </div>
  );
}
