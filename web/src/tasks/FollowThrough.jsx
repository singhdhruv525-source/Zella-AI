// Follow through: approvals waiting, dates coming up and problems holding work up, across every kind of record (Release 3,
// sql/zella_record_workflows.sql, one read: zella_workflow_due). Each row opens its list of records.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { showMoney } from "../BusinessMoney";
import { useLoad } from "../BusinessShared";
import { formatDay, timeAgo, todayInput } from "../businessTime";
import { humanize } from "../copy/labels";
import { supabase } from "../supabase";
import { ChipSelect } from "../ui/ChipSelect.jsx";
import { APPROVAL_LABEL, EXCEPTION_LABEL, MILESTONE_LABEL, dueText } from "../workflowLogic";

const MOST = 200;   // the server sends at most this many of each
const howMany = (rows) => (rows.length >= MOST ? `${MOST} or more` : String(rows.length));

function Part({ title, rows, empty, children }) {
  return (
    <section className="tw:border-t tw:border-border">
      <h2 className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:px-4 tw:pt-4 tw:pb-2 tw:text-base tw:font-semibold">{title}<span className="tw:text-sm tw:font-normal tw:text-muted-foreground">{howMany(rows)}</span></h2>
      {rows.length ? <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{rows.map(children)}</ul> : <p className="tw:m-0 tw:px-4 tw:pb-4 tw:text-sm tw:text-muted-foreground">{empty}</p>}
    </section>
  );
}
function Row({ title, record, note, badge, onOpen, openLabel }) {
  return (
    <li className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:px-4 tw:py-3">
      <div className="tw:min-w-0 tw:flex-1 tw:basis-60"><p className="tw:m-0 tw:text-sm tw:font-medium">{title}</p><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{record}</p><p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{note}</p></div>
      {badge && <StatusBadge tone={badge[1]}>{badge[0]}</StatusBadge>}
      {onOpen && <Button variant="outline" onClick={onOpen} aria-label={openLabel}>Open records</Button>}
    </li>
  );
}

export function FollowThrough({ workspace, types, refreshKey, can, onGo }) {
  const today = todayInput(workspace.timezone);
  const [days, setDays] = useState(14);
  const due = useLoad(async () => {
    const r = await supabase.rpc("zella_workflow_due", { p_business_id: workspace.id, p_days: days });
    if (r.error) throw r.error;
    return { days, rows: r.data };
  }, [workspace.id, days, refreshKey]);
  const typeOf = (key) => types?.find((t) => t.key === key);
  // results name their own range: while a new range loads, the loader shows instead of the last range's rows
  const d = due.data?.days === days ? due.data.rows : null;
  const day = (date) => formatDay(date, workspace.timezone);
  const where = (r) => {
    const type = typeOf(r.type_key), page = `rec:${r.type_key}`;
    return { record: `${type?.singular ?? "Record"}: ${r.record}`, ...(type && can(page) ? { onOpen: () => onGo(page), openLabel: `Open the ${(type.plural ?? "records").toLowerCase()}, to find ${r.record}` } : {}) };
  };
  return (
    <div data-follow="ready">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:px-4 tw:pb-4">
        <ChipSelect label="Dates in the next" value={String(days)} onChange={(v) => setDays(Number(v))} lead={<Icon name="date_range" size="sm" />} options={[7, 14, 30, 60, 90].map((n) => [String(n), `${n} days`])} />
        {due.error && d && <Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={due.reload}>Try again</Button>}>{due.error}</Notice>}
        {d && !d.can_work && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">You can see this list but not change it: open a record to see the details.</p>}
      </div>
      {!d ? <div className="tw:border-t tw:border-border tw:px-4">{due.error ? <StateView state="error" title="Follow through didn't load" detail={due.error} onRetry={due.reload} retrying={due.loading} /> : <StateView state="loading" rows={4} />}</div> : (
        <>
          {d.approvals !== null && (
            <Part title="Waiting for approval" rows={d.approvals} empty="Nothing is waiting for an answer.">
              {(a) => <Row key={a.id} title={a.title} {...where(a)} note={`${APPROVAL_LABEL[a.kind] ?? humanize(a.kind)}${a.amount_minor ? `, ${showMoney(a.amount_minor, a.currency)}` : ""}, asked ${timeAgo(a.requested_at)}`}
                badge={a.expired ? ["Expired", "danger"] : a.expires_on ? [`Answer by ${day(a.expires_on)}`, "warning"] : null} />}
            </Part>
          )}
          <Part title="Dates coming up" rows={d.milestones} empty={`Nothing is due in the next ${d.days} days.`}>
            {(m) => <Row key={m.id} title={m.title} {...where(m)} note={`${MILESTONE_LABEL[m.kind] ?? humanize(m.kind)}${m.staff ? `, ${m.staff}` : ""}`} badge={[dueText(m.due_on, today), m.overdue ? "danger" : m.due_on === today ? "warning" : "neutral"]} />}
          </Part>
          <Part title="Problems holding work up" rows={d.exceptions} empty="No problems are flagged.">
            {(e) => <Row key={e.id} title={EXCEPTION_LABEL[e.kind] ?? humanize(e.kind)} {...where(e)} note={`${e.detail ? `${e.detail}, ` : ""}opened ${timeAgo(e.opened_at)}`} badge={e.expected_by ? (e.late ? ["Late", "danger"] : [`Expected ${day(e.expected_by)}`, "warning"]) : null} />}
          </Part>
        </>
      )}
    </div>
  );
}
