// One business's page, Activity tab, in the kit's layout (owner-approved mock-ups KitBusinessTabs.jsx and
// KitBusinessSetupTabs.jsx): admin and system changes as a timeline, each with what it was before and after (BIZ-17),
// the total (BIZ-30), and, beside it, who opened the business or revealed its contacts (Support access, BIZ-22).
// The server sends this only to admins with audit.view; the tab is hidden for anyone else. Before and after go live it
// is the same list: setup's changes are recorded the same way.
import { actionLabel } from "../copy/auditActions";
import { changeLines } from "./changes";
import { formatDateTime, timeAgo } from "../ownerFormat";
import { BodyState, EmptyBlock, Section, Timeline } from "./kit";

// one row of the timeline: what happened, who and when, and the changed values
const item = (log) => ({
  key: log.id,
  title: actionLabel(log.action, log.entity_type),
  meta: `${log.actor ?? (log.user_id ? "Someone not shown here" : "Zella Voice system")}, ${formatDateTime(log.created_at)} (${timeAgo(log.created_at)})`,
  lines: changeLines(log.old_data, log.new_data),
});

export default function ActivityTab({ data }) {
  const total = typeof data.activityCount === "number" ? data.activityCount : null;
  // null from the server: the list couldn't be read (never shown as "nobody opened it")
  const support = Array.isArray(data.supportAccess) ? data.supportAccess : [];
  const supportUnavailable = data.activityAllowed === true && data.supportAccess === null;
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
      <Section title="Activity" flush={!data.activity.length}
        description={total !== null && total > data.activity.length
          ? `Admin and system changes to this business. The newest ${data.activity.length} of ${total}.`
          : "Admin and system changes to this business."}>
        {data.activity.length
          ? <Timeline items={data.activity.map(item)} />
          : <EmptyBlock icon="history" title="No activity recorded yet">Changes made by Zella Voice admins and the system show here, with what they were before and after.</EmptyBlock>}
      </Section>
      {(Array.isArray(data.supportAccess) || supportUnavailable) && (
        <Section title="Support access" className="tw:self-start" flush={supportUnavailable}
          description="Who opened this business, or revealed its contact details, and why.">
          {supportUnavailable ? <BodyState state="error" title="Support access history didn't load" detail="Nothing was changed. Reload the page to try again." /> : support.length ? (
            <Timeline items={support.map((log) => item({ ...log, old_data: null }))} />
          ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No support access recorded. When an admin opens this business for support or shows its contact details, it appears here with their reason.</p>}
        </Section>
      )}
    </div>
  );
}
