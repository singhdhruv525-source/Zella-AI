// AI receptionist tab, beside the hours: the business's closed days (closures_list), adding one on the business's
// request (closure_add) and removing one (closure_remove), each confirmed in a dialog. Dates are calendar days in the
// business's own time zone (DB-10). docs/admin/MANAGE_BACKEND.md §4.
import { useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import ActionDialog from "./ActionDialog";
import { Choices, ManageState, Outcome, StaleNote } from "./ManageParts";
import { shows, useManageRead } from "./useManageRead";
import { calendarDay, changeWords, closureAddAnswer, closureDays, closureRemoveAnswer, closureHours, closureReady, pageAfterRemove } from "./manage";
import { Card } from "./shared";

const EMPTY = { startsOn: "", endsOn: "", label: "", special: false, opens: "10:00", closes: "14:00", reason: "" };

function AddClosureDialog({ businessId, today, timezone, onClose, onDone, onOverlap }) {
  const [f, setF] = useState(EMPTY);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const label = f.label.trim() || (f.special ? "Special hours" : "Closed");
  return (
    <ActionDialog title="Add closed days" button="Add closed days"
      body={`On these days the AI receptionist tells callers the business is closed, or gives the special hours. Dates are in ${timezone}.`}
      ready={closureReady(f)}
      sayError={(err) => {
        if (err?.code !== "OVERLAPS") return changeWords(err);
        onOverlap();   // a retry after a lost answer is refused this way too: the list shows whether the first try saved
        return `${changeWords(err)} The list behind this dialog was reloaded, so check it for an earlier try.`;
      }}
      onRun={async () => closureAddAnswer(await callOwnerFunction("closure_add", {
        businessId, startsOn: f.startsOn, endsOn: f.endsOn || f.startsOn, label, reason: f.reason.trim(),
        ...(f.special ? { opens: f.opens, closes: f.closes } : {}),
      }), businessId)}
      onDone={(r) => onDone({ tone: "ok", text: `Added ${r.label}, ${closureDays(r)}.` })}
      onClose={onClose}>
      <div className="bd-form">
        <div className="bd-form-row">
          <label className="owner-field"><span>First day</span>
            <input type="date" value={f.startsOn} min={today || undefined} onChange={set("startsOn")} /></label>
          <label className="owner-field"><span>Last day (leave empty for one day)</span>
            <input type="date" value={f.endsOn} min={f.startsOn || today || undefined} onChange={set("endsOn")} /></label>
        </div>
        <label className="owner-field"><span>Name (optional, for example Christmas Day)</span>
          <input value={f.label} onChange={set("label")} maxLength={80} /></label>
        <Choices label="On these days" name="closure-hours" value={f.special ? "special" : "closed"}
          onChange={(v) => setF({ ...f, special: v === "special" })}
          options={[{ value: "closed", label: "Closed all day" }, { value: "special", label: "Special hours", help: "Open for part of the day" }]} />
        {f.special && (
          <div className="bd-form-row">
            <label className="owner-field"><span>Opens</span><input type="time" value={f.opens} onChange={set("opens")} /></label>
            <label className="owner-field"><span>Closes</span><input type="time" value={f.closes} onChange={set("closes")} /></label>
          </div>
        )}
        <label className="owner-field"><span>The business's request (at least 5 characters, kept in the audit log)</span>
          <textarea value={f.reason} onChange={set("reason")} maxLength={300} rows={2} /></label>
      </div>
    </ActionDialog>
  );
}

export default function ClosedDaysCard({ businessId, canManage }) {
  const [page, setPage] = useState(0);
  const read = useManageRead("closures_list", businessId, { page });
  const [dialog, setDialog] = useState(null);   // "add" or the closed day to remove
  const [outcome, setOutcome] = useState(null);
  const d = shows(read) ? read.data : null;
  const rows = Array.isArray(d?.rows) ? d.rows : [];
  const size = d?.size ?? 50;
  const pages = d ? Math.max(1, Math.ceil((d.total ?? 0) / size)) : 1;
  const done = (o) => { setDialog(null); setOutcome(o); read.reload(); };
  return (
    <Card title="Closed days"
      description={d?.timezone ? `Holidays and days off not yet over. Dates are in the business's time zone, ${d.timezone}${d.today ? `, where today is ${calendarDay(d.today)}` : ""}.` : "Holidays and days off, in the business's own time zone."}
      action={canManage && <button type="button" className="owner-primary-button op-small bd-act" disabled={!d} onClick={() => { setOutcome(null); setDialog("add"); }}>Add closed days</button>}>
      <Outcome outcome={outcome} />
      <ManageState read={read} what="Closed days" />
      {d && (
        <>
          <StaleNote read={read} />
          {rows.length ? (
            <ul className="op-list">
              {rows.map((c) => (
                <li key={c.id}>
                  <div><strong>{c.label || "Closed"}</strong><span>{closureDays(c)}. {closureHours(c)}</span></div>
                  {canManage && <button type="button" className="owner-secondary-button op-small bd-act" onClick={() => { setOutcome(null); setDialog(c); }}>Remove</button>}
                </li>
              ))}
            </ul>
          ) : (
            <div className="op-empty">No closed days planned. Add a holiday or a day off, and the AI receptionist tells callers the business is closed that day.</div>
          )}
          {pages > 1 && (
            <div className="bd-pager">
              <button type="button" className="owner-secondary-button op-small bd-act" disabled={page === 0} onClick={() => setPage(page - 1)}>Previous</button>
              <span className="op-muted">Page {page + 1} of {pages}, {d.total} closed days</span>
              <button type="button" className="owner-secondary-button op-small bd-act" disabled={page + 1 >= pages} onClick={() => setPage(page + 1)}>Next</button>
            </div>
          )}
        </>
      )}
      {dialog === "add" && (
        <AddClosureDialog businessId={businessId} today={d?.today} timezone={d?.timezone ?? "the business's time zone"}
          onClose={() => setDialog(null)} onDone={done} onOverlap={read.reload} />
      )}
      {dialog && dialog !== "add" && (
        <ActionDialog title="Remove this closed day?" button="Remove" danger
          body={`${dialog.label || "Closed"}, ${closureDays(dialog)}. The AI receptionist goes back to the usual hours on these days.`}
          reason={{ min: 5, max: 300, label: "The business's request" }} sayError={changeWords}
          onRun={async (reason) => closureRemoveAnswer(await callOwnerFunction("closure_remove", { businessId, closureId: dialog.id, reason }), dialog.id)}
          onDone={() => {
            // the server doesn't move back a page: go to the last page that still has rows before the reload
            setPage(pageAfterRemove(page, d?.total ?? 0, size));
            done({ tone: "ok", text: `Removed ${dialog.label || "the closed day"}, ${closureDays(dialog)}.` });
          }}
          onClose={() => setDialog(null)} />
      )}
    </Card>
  );
}
