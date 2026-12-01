// Pieces the "Manage after setup" cards share (numbers, people, billing, closed days; docs/admin/MANAGE_BACKEND.md):
// how each state of a read (useManageRead.js) looks. Every state is different on screen (UX-1): loading, not
// available on an older server, waiting for the database update, refused, failed with Try again, ready, and ready but
// stale (the last answer kept, with a warning, when a refresh fails).
import { Pill } from "../OwnerOverview";
import { NEEDS_UPDATE, NOT_AVAILABLE_YET } from "./manage";

// The look of every state but ready; `what` names the thing ("Numbers on the plan"). Renders nothing when ready.
export function ManageState({ read, what }) {
  if (read.kind === "loading") return <div className="op-empty" role="status" aria-busy="true">Loading {what.toLowerCase()}…</div>;
  if (read.kind === "unavailable") {
    return <div className="op-empty bd-later" role="status"><Pill tone="neutral">Not yet</Pill><span>{NOT_AVAILABLE_YET} {what} will show here once the Zella Voice update reaches it.</span></div>;
  }
  if (read.kind === "update") {
    return <div className="op-empty bd-later" role="status"><Pill tone="neutral">Not yet</Pill><span>{NEEDS_UPDATE} {what} will show here once it is applied.</span></div>;
  }
  if (read.kind === "refused") return <div className="op-empty" role="status">{read.text}</div>;
  if (read.kind === "error") {
    return (
      <div className="bd-load-error">
        <div className="owner-form-error" role="alert">{what} didn't load. {read.text}</div>
        <button type="button" className="owner-secondary-button op-small bd-act" onClick={read.reload}>Try again</button>
      </div>
    );
  }
  return null;
}

// shown above ready data: a failed refresh keeps the last answer and says so; a refresh in progress says it is loading
export function StaleNote({ read }) {
  if (read.kind === "refreshing") return <p className="op-muted bd-hint" role="status">Refreshing…</p>;
  if (!read.stale) return null;
  return (
    <div className="ic-warning bd-stale" role="status">
      <span>Showing what loaded before. The refresh failed: {read.stale}</span>
      <div><button type="button" className="owner-secondary-button op-small bd-act" onClick={read.reload}>Try again</button></div>
    </div>
  );
}

// The answer to a change, in past tense, only after the server confirmed it (UX-2). tone: ok or warning.
export function Outcome({ outcome }) {
  if (!outcome) return null;
  return <div className={outcome.tone === "warning" ? "ic-warning" : "ic-notice"} role="status">{outcome.text}</div>;
}

// A choice among a few options (a role, closed or special hours) as native radio buttons, so arrow keys work; the
// selected one uses the soft primary tokens, never a solid fill.
export function Choices({ label, name, options, value, onChange }) {
  return (
    <fieldset className="bd-choices">
      <legend>{label}</legend>
      {options.map((o) => (
        <label key={o.value} className="bd-choice">
          <input type="radio" name={name} value={o.value} checked={value === o.value} onChange={() => onChange(o.value)} />
          <span><strong>{o.label}</strong>{o.help && <small>{o.help}</small>}</span>
        </label>
      ))}
    </fieldset>
  );
}
