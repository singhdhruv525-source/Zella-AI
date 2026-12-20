// One business's page, Activity and support tab (owner, 20 Dec 2026: support tickets joined Activity): admin and system
// changes, each with what it was before and after (BIZ-17), the total (BIZ-30), and, separately, who opened the business
// or revealed its contacts (Support access, BIZ-22); beside them the business's support tickets (business/SupportTab.jsx).
// The changes and support access are sent only to admins with audit.view (activityAllowed: that permission now AND the
// server said so for this response); without it the tab shows the tickets only. In the owner's UI Kit (mock-up, 20 Dec).
import { actionLabel } from "../copy/auditActions";
import { changeLines } from "./changes";
import { formatDateTime, timeAgo } from "../ownerFormat";
import { Icon } from "../BusinessUI";
import { Card, Empty } from "./shared";
import SupportTab from "./SupportTab";

function Row({ log }) {
  const lines = changeLines(log.old_data, log.new_data);
  return (
    <li className="tw:py-3">
      <strong className="tw:block tw:font-medium">{actionLabel(log.action, log.entity_type)}</strong>
      <span className="tw:text-sm tw:text-muted-foreground">{log.actor ?? (log.user_id ? "Someone not shown here" : "Zella Voice system")}, {formatDateTime(log.created_at)} ({timeAgo(log.created_at)})</span>
      {lines.length > 0 && (
        <ul className="tw:m-0 tw:mt-1 tw:list-none tw:p-0 tw:text-sm">
          {lines.map((l) => <li key={l} className="tw:flex tw:items-start tw:gap-1.5"><Icon name="arrow_right_alt" size="sm" />{l}</li>)}
        </ul>
      )}
    </li>
  );
}

const LIST = "tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0";

export default function ActivityTab({ data, can, activityAllowed = false }) {
  const total = typeof data.activityCount === "number" ? data.activityCount : null;
  // null from the server: the list couldn't be read (never shown as "nobody opened it")
  const support = Array.isArray(data.supportAccess) ? data.supportAccess : [];
  const supportUnavailable = data.activityAllowed === true && data.supportAccess === null;
  const activity = Array.isArray(data.activity) ? data.activity : [];
  const tickets = <SupportTab data={data} can={can} />;
  if (!activityAllowed) {
    return (
      <div className="tw:flex tw:flex-col tw:gap-4">
        {tickets}
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Changes and support access are shown to admins who may read the audit log.</p>
      </div>
    );
  }
  return (
    <div className="tw:grid tw:min-w-0 tw:gap-4 tw:lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
      <Card title="Activity" description={total !== null && total > activity.length
        ? `Admin and system changes to this business, each with what it was before and after. The newest ${activity.length} of ${total}.`
        : "Admin and system changes to this business, each with what it was before and after."}>
        {activity.length ? (
          <ul className={LIST}>{activity.map((log) => <Row key={log.id} log={log} />)}</ul>
        ) : <Empty>No activity recorded yet.</Empty>}
      </Card>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        {tickets}
        {(Array.isArray(data.supportAccess) || supportUnavailable) && (
          <Card title="Support access" description="Who opened this business, or revealed its contact details, and why.">
            {supportUnavailable ? <Empty alert icon="error">Support access history didn't load. Reload the page to try again.</Empty> : support.length ? (
              <ul className={LIST}>{support.map((log) => <Row key={log.id} log={{ ...log, old_data: null }} />)}</ul>
            ) : <Empty>No support access recorded. When an admin opens this business for support or shows its contact details, it appears here with their reason.</Empty>}
          </Card>
        )}
      </div>
    </div>
  );
}
