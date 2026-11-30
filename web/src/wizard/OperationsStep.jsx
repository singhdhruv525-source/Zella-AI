// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { ARRIVAL_WINDOW_OPTIONS, LENGTH_OPTIONS } from "../onboardingConfig";
import { DetailInput, Field, ListEditor, Section } from "./fields";
import { DAYS } from "./options";
import { termFor } from "./setupData";

export function OperationsStep({ value, onChange, config, terminology, industryName }) {
  const services = termFor(terminology, "services");
  const setHours = (day, patch) => onChange({ ...value, hours: { ...value.hours, [day]: { ...value.hours[day], ...patch } } });
  const copyMonday = () => {
    const mon = value.hours.mon;
    onChange({ ...value, hours: Object.fromEntries(DAYS.map(([day]) => [day, day === "mon" || value.hours[day].closed ? value.hours[day] : { ...value.hours[day], open: mon.open, close: mon.close }])) });
  };
  const setDetail = (key, v) => onChange({ ...value, details: { ...value.details, [key]: v } });
  const setBooking = (key, v) => onChange({ ...value, booking: { ...value.booking, [key]: v } });

  return (
    <>
      <Section title="Opening hours" description="Used everywhere: when the AI receptionist books, when it says you're closed, and when follow ups are allowed to go out.">
        {value.splitHours ? (
          <p className="op-muted">This schedule has more than one opening interval on a day. Edit opening hours in business settings. {value.preservesSplitHours
            ? "Saving this step keeps the existing hours."
            : "Saving this step requires the latest Zella Voice update."}</p>
        ) : <>
          <div className="wiz-hours">
            {DAYS.map(([day, label]) => {
              const h = value.hours[day];
              return (
                <div className={`wiz-hours-row ${h.closed ? "closed" : ""}`} key={day}>
                  <strong>{label}</strong>
                  <label className="wiz-inline-check">
                    <input type="checkbox" checked={h.closed} onChange={(e) => setHours(day, { closed: e.target.checked })} />
                    Closed
                  </label>
                  <input type="time" aria-label={`${label} opens`} value={h.open} disabled={h.closed} onChange={(e) => setHours(day, { open: e.target.value })} />
                  <span>to</span>
                  <input type="time" aria-label={`${label} closes`} value={h.close} disabled={h.closed} onChange={(e) => setHours(day, { close: e.target.value })} />
                </div>
              );
            })}
          </div>
          <button type="button" className="wiz-link wiz-gap-top" onClick={copyMonday} disabled={!value.hours.mon.open || !value.hours.mon.close}>Copy Monday's hours to every open day</button>
        </>}
      </Section>

      <Section title={`About ${industryName ? `this ${industryName.toLowerCase()} business` : "the business"}`} description="Real facts only. The AI repeats them to callers.">
        <div className="owner-form-grid">
          <Field label="Short description" full>
            <textarea value={value.about} onChange={(e) => onChange({ ...value, about: e.target.value })} placeholder="What the business does, who it serves and what makes it different." />
          </Field>
          {config.details.map((field) => (
            <Field key={field.key} label={field.label} required={field.required} hint={field.hint || (field.type === "list" ? "Separate with commas" : undefined)} bare={field.type === "yesno"}>
              <DetailInput field={field} value={value.details[field.key]} onChange={(v) => setDetail(field.key, v)} />
            </Field>
          ))}
        </div>
      </Section>

      {config.appointments && (
        <Section title={`${termFor(terminology, "appointment")} preferences`} description="How the AI receptionist and the online booking offer times.">
          <div className="owner-form-grid">
            <Field label={`Usual length of a ${termFor(terminology, "appointment").toLowerCase()}`}>
              <select value={value.booking.defaultMinutes} onChange={(e) => setBooking("defaultMinutes", Number(e.target.value))}>
                {LENGTH_OPTIONS.map(([v, label]) => <option key={v} value={v}>{label}</option>)}
              </select>
            </Field>
            <Field label="Gap between bookings">
              <select value={value.booking.bufferMinutes} onChange={(e) => setBooking("bufferMinutes", Number(e.target.value))}>
                {[[0, "None"], [5, "5 min"], [10, "10 min"], [15, "15 min"], [30, "30 min"]].map(([v, label]) => <option key={v} value={v}>{label}</option>)}
              </select>
            </Field>
            <Field label="Shortest notice">
              <select value={value.booking.minNoticeHours} onChange={(e) => setBooking("minNoticeHours", Number(e.target.value))}>
                {[[0, "No minimum"], [1, "1 hour"], [2, "2 hours"], [4, "4 hours"], [24, "1 day"], [48, "2 days"]].map(([v, label]) => <option key={v} value={v}>{label}</option>)}
              </select>
            </Field>
            <Field label="Callers are offered" hint={value.booking.arrivalWindowMinutes ? "The whole window is held for one team member, and callers hear that the team arrives within it." : undefined}>
              <select value={value.booking.arrivalWindowMinutes ?? 0} onChange={(e) => setBooking("arrivalWindowMinutes", Number(e.target.value))}>
                {ARRIVAL_WINDOW_OPTIONS.map(([v, label]) => <option key={v} value={v}>{label}</option>)}
              </select>
            </Field>
            <Field label="Book up to">
              <select value={value.booking.maxDaysAhead} onChange={(e) => setBooking("maxDaysAhead", Number(e.target.value))}>
                {[[7, "1 week ahead"], [14, "2 weeks ahead"], [30, "1 month ahead"], [60, "2 months ahead"], [90, "3 months ahead"], [180, "6 months ahead"]].map(([v, label]) => <option key={v} value={v}>{label}</option>)}
              </select>
            </Field>
          </div>
        </Section>
      )}

      <Section title={services} description={config.servicesHint}>
        <ListEditor
          items={value.services}
          onChange={(items) => onChange({ ...value, services: items })}
          addLabel={`Add ${termFor(terminology, "service").toLowerCase()}`}
          emptyText={`No ${services.toLowerCase()} added yet. The AI won't describe ones that aren't listed.`}
          fields={[
            { key: "name", label: "Name", required: true },
            { key: "price", label: "Price", placeholder: "Leave empty if the AI receptionist shouldn't quote it" },
            { key: "duration", label: "Duration", placeholder: "e.g. 45 minutes" },
            { key: "description", label: "Description", full: true, multiline: true },
          ]}
        />
      </Section>
    </>
  );
}

// ---------------------------------------------------------------------------
// Team (optional)
// ---------------------------------------------------------------------------
