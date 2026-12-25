// One business's page, Activity and support tab (owner, 20 Dec 2026: Support tickets joined Activity). The support
// tickets (SupportTab.jsx, its table and ticket panel) show to every admin who can open the business; the changes and
// Support access only to admins with audit.view, as before. Activity part, in the kit's layout (owner-approved mock-ups KitBusinessTabs.jsx and
// KitBusinessSetupTabs.jsx): admin and system changes as a timeline, each with what changed in plain words (BIZ-17), the
// total (BIZ-30), and, beside it, who opened the business or revealed its contacts (Support access, BIZ-22). The
// server sends this only to admins with audit.view; the tab is hidden for anyone else. Density (compare/differences.md,
// 13 Dec 2026): the newest four lead and All activity shows the rest; the database's own "(system record)" rows, which
// repeat a person's change beside them, show only when asked; the lines leave out ids, JSON and internal settings and say
// money and stored words plainly (sectionKit.js activityLines). The Audit logs page keeps the full record.
import { useState } from "react";
import { actionLabel } from "../copy/auditActions";
import { formatDateTime, timeAgo } from "../ownerFormat";
import { Button } from "@/components/ui/button";
import { BodyState, EmptyBlock, Section, Timeline } from "./kit";
import { activityLines, isSystemRecord } from "./sectionKit.js";
import { auditLinesFor } from "../copy/ticketWords.js";
import SupportTab from "./SupportTab";

const SHOWN = 4;

// one row of the timeline: what happened, who and when (the exact time on hover), and what changed
const item = (log) => ({
  key: log.id,
  title: actionLabel(log.action, log.entity_type),
  meta: <>{log.actor ?? (log.user_id ? "Someone not shown here" : "Zella Voice system")},{" "}
    <time dateTime={log.created_at} title={formatDateTime(log.created_at)}>{timeAgo(log.created_at).toLowerCase()}</time></>,
  // an entry about a support ticket says "You need Support access to see what a ticket says." where the server left its words out
  lines: auditLinesFor(log, activityLines(log.old_data, log.new_data)),
});

// activityShown: this admin has audit.view and the server sent the activity (BusinessDetails.jsx, fails closed)
export default function ActivityTab(props) {
  const { activityShown } = props;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {activityShown && <ActivityPart data={props.data} />}
      <SupportTab {...props} />
    </div>
  );
}

function ActivityPart({ data }) {
  const [all, setAll] = useState(false);
  const [system, setSystem] = useState(false);
  const total = typeof data.activityCount === "number" ? data.activityCount : null;
  const list = data.activity.filter((log) => system || !isSystemRecord(log));
  const hidden = data.activity.length - list.length;
  // business_detail sends the newest records only; when the business has more, the button never says it shows them all
  const more = total !== null && total > data.activity.length;
  const shown = all ? list : list.slice(0, SHOWN);
  // null from the server: the list couldn't be read (never shown as "nobody opened it")
  const support = Array.isArray(data.supportAccess) ? data.supportAccess : [];
  const supportUnavailable = data.activityAllowed === true && data.supportAccess === null;
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
      <Section title="Activity" flush={!list.length}
        description={`Admin and system changes to this business.${total !== null ? ` Showing ${shown.length} of ${total}.` : ""}`}
        action={data.activity.length > 0 && <>
          {(hidden > 0 || system) && <Button type="button" variant="ghost" size="sm" aria-pressed={system} onClick={() => setSystem(!system)}>
            {system ? "Hide system records" : `Include system records (${hidden})`}</Button>}
          {list.length > SHOWN && <Button type="button" variant="outline" size="sm" onClick={() => setAll(!all)}>{all ? "Show the newest 4" : more ? `Show the ${list.length} loaded` : `All activity (${list.length})`}</Button>}
        </>}>
        {list.length
          ? <Timeline items={shown.map(item)} />
          // the newest rows loaded are all system records; with older activity not loaded, never "only system records so far"
          : hidden > 0 ? (more ? <EmptyBlock icon="history" title="No admin changes in the newest records">Only system records are among the newest loaded here. Include system records above to see them; older activity is in the audit log.</EmptyBlock>
            : <EmptyBlock icon="history" title="Only system records so far">Include system records above to see them.</EmptyBlock>)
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
