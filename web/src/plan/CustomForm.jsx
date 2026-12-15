// Custom pricing for <business>: the terms agreed with the business, sent as a request an approver (a Zella Voice
// owner or an admin the owners chose) approves (never the person asking). The status band says where the request stands. The business's size
// is asked once ("Business size"); what the plan includes is separate ("Included in the plan"). Why Custom is always
// required; below the Custom minimum a second reason is required too. The database checks both (NN-6).
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Icon } from "../Icon";
import { Badge } from "../wizard/fields";
import { charCount, customHints, groupDigits } from "./planModel.js";

function Field({ id, label, value, onChange, prefix, suffix, hint, readOnly, invalid, mode = "numeric" }) {
  const [focus, setFocus] = useState(false);
  return (
    <div className="ps-f">
      <label htmlFor={id}>{label}</label>
      <div className="ps-affix" data-ro={readOnly} data-invalid={invalid}>
        {prefix && <em aria-hidden="true">{prefix}</em>}
        {/* thousands separators while not being typed in; the text typed is kept as typed */}
        <input id={id} value={focus ? value : groupDigits(value)} onChange={(e) => onChange(e.target.value)} onFocus={() => setFocus(true)} onBlur={() => setFocus(false)}
          readOnly={readOnly} inputMode={mode} aria-invalid={invalid || undefined} aria-describedby={hint || invalid ? `${id}-h` : undefined} />
        {suffix && <em aria-hidden="true">{suffix}</em>}
      </div>
      {invalid ? <small id={`${id}-h`} className="is-bad">{mode === "decimal" ? "Enter an amount, like 2900 or 2900.50." : "Enter a whole number."}</small>
        : hint ? <small id={`${id}-h`}>{hint}</small> : null}
    </div>
  );
}

// counted in characters as the database counts them; longer text is cut at the limit in characters (a maxLength
// attribute would count UTF-16 units; CodeAnt on #227)
function Reason({ id, label, value, onChange, readOnly, max, invalid, invalidText, note, inputRef }) {
  const n = charCount(value);
  return (
    <div className="ps-f is-spaced">
      <label htmlFor={id}>{label} <span className="is-optional">(required)</span></label>
      <textarea id={id} ref={inputRef} value={value} readOnly={readOnly} aria-invalid={invalid || undefined} aria-describedby={`${id}-h`}
        onChange={(e) => onChange([...e.target.value].length > max ? [...e.target.value].slice(0, max).join("") : e.target.value)} />
      <small id={`${id}-h`} className={invalid ? "is-bad" : ""}>{invalid ? invalidText : note}<span className="ps-count" aria-hidden="true">{n.toLocaleString("en-US")}/{max.toLocaleString("en-US")}</span></small>
    </div>
  );
}

function StatusBand({ view, editing, canChange, onChange }) {
  if (view.status === "draft") {
    return <div className="zs-banner is-band"><Badge>Not sent yet</Badge><div><p>{view.text}</p></div></div>;
  }
  const cls = { waiting: ["banner-info"], approved: ["zs-banner", "success"], declined: ["zs-banner", "error"] }[view.status].join(" ");
  const icon = { waiting: "schedule", approved: "check_circle", declined: "cancel" }[view.status];
  return (
    <div className={`${cls} is-band`} role="status">
      <Icon name={icon} />
      <div>
        <strong>{view.title}</strong>
        <p>{view.text}</p>
        {view.next && <p>{view.next}</p>}
        {view.status === "waiting" && !editing && canChange && (
          <div className="ps-acts"><Button type="button" variant="outline" size="sm" onClick={onChange}>Change the request</Button></div>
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
    <Card aria-labelledby={`${id}-h`}>
     <CardContent>
      <div className="ps-card-head">
        <div>
          <h2 id={`${id}-h`} className="tw:text-base">Custom pricing{businessName ? ` for ${businessName}` : ""}</h2>
          <p className="ps-lede">Enter the terms agreed with this business.</p>
        </div>
      </div>
      <StatusBand view={status} editing={editing} canChange={canChange} onChange={onChange} />

      <fieldset>
        <legend>Business size</legend>
        <div className="ps-grid">
          {f("bizUsers", "Current users", { suffix: "users" })}
          {f("bizLocations", "Current locations", { suffix: "locations" })}
          {f("bizMinutes", "Expected AI minutes/month", { suffix: "minutes" })}
        </div>
        <p className="ps-hint">{actuals ? "Filled in from this business's setup. The Custom minimum is checked against these figures." : "The Custom minimum is checked against these figures."}</p>
      </fieldset>
      {below && (
        <>
          <div className="banner-warning ps-minline" role="status"><Icon name="warning" /><div><p>{belowText}</p></div></div>
          <Reason id={`${id}-below`} label="Why Custom below the minimum" value={form.below} onChange={set("below")} readOnly={ro} max={500} invalid={reasonError}
            invalidText="Write at least 5 characters. The approver sees this reason." note="The approver sees this reason." inputRef={reasonRef} />
        </>
      )}
      <fieldset>
        <legend>Pricing</legend>
        <div className="ps-grid">
          {f("price", yearly ? "Price per year" : "Price per month", { prefix: "$", suffix: yearly ? "/year" : "/month", hint: hints.price, mode: "decimal" })}
          {f("setup", "Setup fee", { prefix: "$", suffix: "one-time", hint: hints.setup, mode: "decimal" })}
          {f("rate", "Overage rate", { prefix: "$", suffix: "/minute", hint: "Optional. Leave blank for no overage.", mode: "decimal" })}
        </div>
      </fieldset>
      <fieldset>
        <legend>Monthly allowances</legend>
        <div className="ps-grid">
          {f("minutes", "AI minutes", { suffix: "minutes" })}
          {f("texts", "Texts", { suffix: "texts" })}
          {f("emails", "Emails", { suffix: "emails" })}
        </div>
      </fieldset>
      <fieldset>
        <legend>Included in the plan</legend>
        <div className="ps-grid">
          <div>
            {form.noLimit
              ? <div className="ps-f"><span className="ps-lbl">Users included</span><div className="ps-affix" data-ro="true"><em>Unlimited</em></div></div>
              : f("users", "Users included", { suffix: "users" })}
            <label className="ps-check"><input type="checkbox" checked={form.noLimit} disabled={ro} onChange={(e) => set("noLimit")(e.target.checked)} /> Unlimited users (up to 1,000)</label>
          </div>
          {f("locations", "Locations included", { suffix: "locations" })}
          {f("numbers", "Phone numbers included", { suffix: "numbers" })}
        </div>
      </fieldset>
      <Reason id={`${id}-why`} label="Why Custom" value={form.why} onChange={set("why")} readOnly={ro} max={1000} invalid={bad("why")}
        invalidText="Add a short reason for Custom (at least 5 characters)." note="What the business needs that a ready plan doesn't give. The approver sees this." />

      {status.replaced && <ul className="ps-history" aria-label="Earlier requests"><li>{status.replaced}</li></ul>}
     </CardContent>
    </Card>
  );
}
