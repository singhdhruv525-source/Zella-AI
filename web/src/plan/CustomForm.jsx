// Custom pricing for <business>: the terms agreed with the business, sent as a request the Zella Voice owner or the
// partner approves (never the person asking). The status band says where the request stands. Below the Custom
// minimum, a written reason is required (the approver sees it); the server checks the minimum and refuses without it.
import { useId } from "react";
import { Icon } from "../Icon";
import { customHints } from "./planModel.js";

function Field({ id, label, value, onChange, prefix, suffix, hint, readOnly, invalid, mode = "numeric" }) {
  return (
    <div className="ps-f">
      <label htmlFor={id}>{label}</label>
      <div className="ps-affix" data-ro={readOnly} data-invalid={invalid}>
        {prefix && <em aria-hidden="true">{prefix}</em>}
        <input id={id} value={value} onChange={(e) => onChange(e.target.value)} readOnly={readOnly} inputMode={mode} aria-invalid={invalid || undefined}
          aria-describedby={hint || invalid ? `${id}-h` : undefined} />
        {suffix && <em aria-hidden="true">{suffix}</em>}
      </div>
      {invalid ? <small id={`${id}-h`} className="is-bad">{mode === "decimal" ? "Enter an amount, like 2900 or 2900.50." : "Enter a whole number."}</small>
        : hint ? <small id={`${id}-h`}>{hint}</small> : null}
    </div>
  );
}

function StatusBand({ view, editing, canChange, onChange }) {
  if (view.status === "draft") {
    return <div className="ps-banner neutral is-band"><span className="ps-chip">Not sent yet</span><div><p>{view.text}</p></div></div>;
  }
  const tone = { waiting: "info", approved: "good", declined: "bad" }[view.status];
  const icon = { waiting: "schedule", approved: "check_circle", declined: "cancel" }[view.status];
  return (
    <div className={`ps-banner ${tone} is-band`} role="status">
      <Icon name={icon} />
      <div>
        <b>{view.title}</b>
        <p>{view.text}</p>
        {view.next && <p>{view.next}</p>}
        {view.status === "waiting" && !editing && canChange && (
          <div className="ps-acts"><button type="button" className="ps-btn sm" onClick={onChange}>Change the request</button></div>
        )}
        {view.status === "waiting" && editing && <p>Sending these terms replaces the request that is waiting. You'll be asked first.</p>}
      </div>
    </div>
  );
}

export function CustomForm({ businessName, form, setForm, interval, options, status, editing, readOnly, canChange, onChange, errors, below, belowText, actuals, reasonRef, reasonError }) {
  const id = useId();
  const ro = readOnly || (status.status === "waiting" && !editing) || (status.status === "approved" && !editing);
  const yearly = interval === "yearly";
  const hints = customHints(options?.custom, interval, options?.currency);
  const set = (k) => (v) => setForm((f) => ({ ...f, [k]: v }));
  const bad = (k) => errors.includes(k);
  const f = (k, label, extra = {}) => <Field id={`${id}-${k}`} label={label} value={form[k]} onChange={set(k)} readOnly={ro} invalid={bad(k)} {...extra} />;
  return (
    <section className="ps-card" aria-labelledby={`${id}-h`}>
      <div className="ps-card-head">
        <div>
          <h2 id={`${id}-h`}>Custom pricing{businessName ? ` for ${businessName}` : ""}</h2>
          <p className="ps-lede">Enter the terms agreed with this business.</p>
        </div>
      </div>
      <StatusBand view={status} editing={editing} canChange={canChange} onChange={onChange} />

      <fieldset>
        <legend>How big is this business?</legend>
        <div className="ps-grid">
          {f("bizUsers", "Users", { suffix: "users", hint: "People who will use Zella Voice." })}
          {f("bizLocations", "Locations", { suffix: "locations" })}
          {f("bizMinutes", "Expected AI minutes a month", { suffix: "minutes" })}
        </div>
        <p className="ps-hint">{actuals ? "Filled in from this business's setup. " : ""}The Custom minimum is checked against these figures.</p>
      </fieldset>
      {below && (
        <>
          <div className="ps-minline" role="status">
            <Icon name="warning" />
            <div>{belowText}</div>
          </div>
          <div className="ps-f" style={{ marginTop: 12 }}>
            <label htmlFor={`${id}-below`}>Why Custom below the minimum <span style={{ fontWeight: 400, color: "var(--zella-text-secondary)" }}>(required)</span></label>
            <textarea id={`${id}-below`} ref={reasonRef} value={form.below} readOnly={ro} maxLength={500} aria-invalid={reasonError || undefined}
              aria-describedby={`${id}-below-h`} onChange={(e) => set("below")(e.target.value)} />
            <small id={`${id}-below-h`} className={reasonError ? "is-bad" : ""}>{reasonError ? "Write at least 5 characters. The approver sees this reason." : "The approver sees this reason."}</small>
          </div>
        </>
      )}
      <fieldset>
        <legend>Price</legend>
        <div className="ps-grid">
          {f("price", yearly ? "Price per year" : "Price per month", { prefix: "$", suffix: yearly ? "a year" : "a month", hint: hints.price, mode: "decimal" })}
          {f("setup", "Setup fee", { prefix: "$", suffix: "once", hint: hints.setup, mode: "decimal" })}
          {f("rate", "Extra minute rate", { prefix: "$", suffix: "a minute", hint: "Optional. Leave empty to not offer extra minutes.", mode: "decimal" })}
        </div>
      </fieldset>
      <fieldset>
        <legend>Each month</legend>
        <div className="ps-grid">
          {f("minutes", "AI minutes", { suffix: "minutes" })}
          {f("texts", "Texts", { suffix: "texts" })}
          {f("emails", "Emails", { suffix: "emails" })}
        </div>
      </fieldset>
      <fieldset>
        <legend>Account</legend>
        <div className="ps-grid">
          <div>
            {form.noLimit
              ? <div className="ps-f"><span className="ps-lbl">Users</span><div className="ps-affix" data-ro="true"><em>No limit (up to 1,000)</em></div></div>
              : f("users", "Users", { suffix: "users" })}
            <label className="ps-check"><input type="checkbox" checked={form.noLimit} disabled={ro} onChange={(e) => set("noLimit")(e.target.checked)} /> No limit (up to 1,000)</label>
          </div>
          {f("locations", "Locations", { suffix: "locations" })}
          {f("numbers", "Phone numbers", { suffix: "numbers" })}
        </div>
      </fieldset>

      {status.replaced && <ul className="ps-history" aria-label="Earlier requests"><li>{status.replaced}</li></ul>}
    </section>
  );
}
