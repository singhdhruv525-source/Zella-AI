// Today's cards added by the CRM redesign, batch 1 (docs/superpowers/specs/2026-12-09-crm-batch1-design.md). Each
// reads a Zella Voice feature that already exists, with the member's own session:
// - the jobs list: the dispatch board (zella_dispatch_board), the same data as the Dispatch page, for field work;
// - callbacks due: the callbacks queue (callbacks), the same rule as the Callbacks page (queueOf);
// - on the waitlist: the waitlist (waitlist_entries) still waiting.
// Their reads are in useTodayExtras.js; a read that fails says so instead of showing 0.
import { useState } from "react";
import { Icon, Pill, personName } from "../BusinessUI";
import { formatTime, timeAgo } from "../businessTime";
import { JOB_STATUS } from "../schedulingLogic";
import { CB_REASON, CB_STATUS } from "../BusinessWork";
import { PillTabs } from "../ui/TopTabs";
import { PhoneRow, PhoneSheet, PhoneState } from "./PhonePage";
import { countTabs } from "./pageSystem";
import { formatPhone } from "../lib/format";

export function Card({ title, action, children, className = "", tabs }) {
  return (
    <section className={`ba-panel td-card ${className}`}>
      <div className="td-card-head"><h2>{title}</h2>{action}</div>
      {tabs}
      <div className="td-card-body">{children}</div>
    </section>
  );
}

export function Empty({ title, children }) {
  return <div className="ba-empty">{title && <strong>{title}</strong>}{children}</div>;
}

const JOB_TABS = [
  ["all", "All", () => true],
  ["unassigned", "Unassigned", (j) => !j.staff_id],
  ["working", "In progress", (j) => ["en_route", "on_site", "paused"].includes(j.status)],
  ["completed", "Completed", (j) => j.status === "completed"],
  ["return", "Needs a return visit", (j) => j.status === "needs_return"],
];

// Today's jobs for field work, from the dispatch board. Changing a job's state stays on the board (its checks and
// refusals live there); Today shows where each job is and opens the board.
export function JobsCard({ section, board, tz, term, phone, onGo, onOpenPerson }) {
  const [tab, setTab] = useState("all");
  const [open, setOpen] = useState(null);
  const jobs = board.data?.jobs ?? [];
  const tech = Object.fromEntries((board.data?.technicians ?? []).map((t) => [t.id, t.name]));
  const tabs = JOB_TABS.map(([key, label, keep]) => [key, label, jobs.filter(keep).length]).filter(([key, , n]) => key === "all" || n > 0);
  const show = tabs.some(([k]) => k === tab) ? tab : "all";
  const rows = jobs.filter(JOB_TABS.find(([k]) => k === show)[2]);
  const who = (j) => j.customer?.name ?? (j.customer?.phone ? formatPhone(j.customer.phone) : j.title);
  const staffOf = (j) => (j.staff_id ? tech[j.staff_id] ?? "Former team member" : "Not assigned");
  const label = `${term("jobs")} by status`;
  const action = section.action && <button type="button" className="ba-btn sm" onClick={() => onGo(section.action.page)}>{section.action.label}</button>;
  // the page system's in-card filter: pill tabs, the count as each pill's badge (crm/pageSystem.js countTabs)
  const tabRow = jobs.length > 0 && (
    <PillTabs label={label} groups={[{ key: "filter", label, tabs: countTabs(tabs) }]} current={show} onSelect={setTab} idPrefix="td-jobs" controls={() => null} className="crm-card-tabs" />
  );
  const sheet = open && jobs.find((j) => j.id === open);
  return (
    <Card className="td-span2" title={section.title} action={action} tabs={tabRow}>
      {board.error ? <Empty title="Couldn't load the board">{board.error}</Empty>
        : board.loading && !board.data ? <Empty title="Loading…" />
          : !rows.length ? <Empty title={section.empty.title}>{section.empty.body}</Empty>
            : phone ? (
              <ul className="crm-list" aria-label={section.title}>
                {rows.map((j) => {
                  const [word, tone] = JOB_STATUS[j.status] ?? [j.status, ""];
                  return (
                    <PhoneRow key={j.id} time lead={<><b>{formatTime(j.start, tz)}</b></>} name={who(j)}
                      line={[j.customer?.name ? j.title : "", staffOf(j)].filter(Boolean).join(", ")}
                      state={<PhoneState word={word} tone={tone || "neutral"} />}
                      label={`${formatTime(j.start, tz)}, ${who(j)}, ${word}. Open details`} onOpen={() => setOpen(j.id)} />
                  );
                })}
              </ul>
            ) : (
              <div className="ba-table-wrap crm-table-wrap" tabIndex={0}>
                <table className="ba-table crm-table">
                  <thead><tr><th className="crm-col-time">Time</th><th>{term("customer")}</th><th>{term("staff")}</th><th>Where</th><th className="crm-col-status">Status</th><th className="col-actions"><span className="ba-sr">Details</span></th></tr></thead>
                  <tbody>
                    {rows.map((j) => {
                      const [word, tone] = JOB_STATUS[j.status] ?? [j.status, ""];
                      // the whole row opens the job's drawer; the name and the "…" are its keyboard ways in
                      return (
                        <tr key={j.id} className="ao-clickable" onClick={(e) => { if (!e.target.closest("button, a")) setOpen(j.id); }}>
                          <td className="crm-col-time">{formatTime(j.start, tz)}</td>
                          <td><button type="button" className="td-row-open crm-row-name" onClick={() => setOpen(j.id)}>{who(j)}</button>
                            <small className="owner-table-secondary">{[j.customer?.name ? j.title : "", j.record?.title].filter(Boolean).join(", ")}</small></td>
                          <td>{j.staff_id ? staffOf(j) : <span className="op-muted">Not assigned</span>}</td>
                          <td className="crm-col-where"><span className="owner-cell-truncate" title={j.location ?? ""}>{j.location ?? ""}</span></td>
                          <td className="crm-col-status"><Pill tone={tone}>{word}</Pill>{j.booking_state === "tentative" && <small className="owner-table-secondary">Planned</small>}</td>
                          <td className="col-actions"><button type="button" className="ba-btn ghost sm crm-row-more" aria-label={`Details for ${who(j)}`} title="Details" onClick={() => setOpen(j.id)}><Icon name="more_horiz" size="sm" /></button></td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
      {sheet && (() => {
        const [word, tone] = JOB_STATUS[sheet.status] ?? [sheet.status, ""];
        return (
          <PhoneSheet drawer={!phone} icon="home_repair_service" eyebrow={term("job")} title={who(sheet)} sub={<PhoneState word={word} tone={tone || "neutral"} />}
            onClose={() => setOpen(null)}
            facts={[
              { icon: "schedule", label: "Time", value: formatTime(sheet.start, tz) },
              sheet.customer?.name && { icon: "build", label: term("job"), value: sheet.title },
              { icon: "engineering", label: term("staff"), value: staffOf(sheet) },
              sheet.location && { icon: "location_on", label: "Where", value: sheet.location },
              sheet.customer?.phone && { icon: "call", label: "Phone", value: formatPhone(sheet.customer.phone) },
            ].filter(Boolean)}
            actions={[
              sheet.customer?.phone && { key: "call", label: "Call", icon: "call", href: `tel:${sheet.customer.phone}` },
              sheet.customer?.id && onOpenPerson && { key: "profile", label: "Open profile", icon: "person", run: () => { setOpen(null); onOpenPerson(sheet.customer.id); } },
            ].filter(Boolean)}
            primary={{ label: section.action.label, icon: "local_shipping", run: () => { setOpen(null); onGo(section.action.page); } }} />
        );
      })()}
    </Card>
  );
}

const QUEUE_WORD = { overdue: ["Overdue", "danger"], now: ["Due now", "warning"], person: ["Needs a person", "danger"] };

// Callbacks that are due now, overdue or need a person: who, why, and since when. The work happens on Callbacks.
export function CallbacksCard({ section, callbacks, phone, onGo }) {
  const rows = (callbacks.rows ?? []).slice(0, 5);
  const action = <button type="button" className="ba-btn sm" onClick={() => onGo(section.action.page)}>{section.action.label}</button>;
  const name = (c) => personName(c.customer) ?? (c.contact_number ? formatPhone(c.contact_number) : "Unknown caller");
  return (
    <Card title={section.title} action={action}>
      {callbacks.error ? <Empty title="Couldn't load the callbacks">{callbacks.error}</Empty>
        : callbacks.loading && !callbacks.rows ? <Empty title="Loading…" />
          : !rows.length ? <Empty title={section.empty.title}>{section.empty.body}</Empty>
            : phone ? (
              <ul className="crm-list" aria-label={section.title}>
                {rows.map((c) => {
                  const [word, tone] = QUEUE_WORD[c.queue] ?? (CB_STATUS[c.status] ?? [c.status, ""]);
                  return (
                    <PhoneRow key={c.id} lead={<Icon name="phone_callback" size="sm" />} name={name(c)} meta={timeAgo(c.due_at ?? c.created_at)}
                      line={CB_REASON[c.reason] ?? CB_REASON.other} state={<PhoneState word={word} tone={tone} />}
                      label={`${name(c)}, ${CB_REASON[c.reason] ?? CB_REASON.other}, ${word}. Open callbacks`} onOpen={() => onGo("callbacks")} />
                  );
                })}
              </ul>
            ) : (
              <ul className="td-list">
                {rows.map((c) => {
                  const [word, tone] = QUEUE_WORD[c.queue] ?? (CB_STATUS[c.status] ?? [c.status, ""]);
                  return (
                    <li key={c.id}>
                      <span className="ba-kpi-icon"><Icon name="phone_callback" size="sm" /></span>
                      <div><button type="button" className="ba-namebtn" onClick={() => onGo("callbacks")}>{name(c)}</button>
                        <small>{CB_REASON[c.reason] ?? CB_REASON.other}{c.summary ? `, ${String(c.summary).slice(0, 70)}` : ""}</small></div>
                      <div className="td-right"><Pill tone={tone}>{word}</Pill><small>{timeAgo(c.due_at ?? c.created_at)}</small></div>
                    </li>
                  );
                })}
              </ul>
            )}
    </Card>
  );
}
