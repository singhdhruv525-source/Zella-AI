// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { EmailField, PhoneField, TimeZoneSelect, UrlField } from "../formFields";
import IndustryBadge from "../admin/spaces/IndustryBadge.jsx";
import { displayIdentity } from "../admin/spaces/identity.js";
import { Field, Section } from "./fields";
import { COUNTRIES } from "./options";

export function BusinessStep({ value, onChange, industries, isExisting, locked, showErrors }) {
  const chosen = industries.find((i) => i.id === value.industryId) ?? null;
  // how the business will show in the admin's lists: its initials in its industry's colors
  const shownName = String(value.name ?? "").trim() || "New business";
  const set = (key) => (event) => onChange({ ...value, [key]: event.target.value });

  return (
    <>
      <Section title="Business details" description="The basics Zella Voice uses across the CRM and the AI receptionist.">
        <div className="owner-form-grid">
          <Field label="Business name" required>
            <input value={value.name} onChange={set("name")} placeholder="For example, Sunshine Dental Clinic"
              aria-invalid={showErrors && !value.name.trim()} aria-describedby={showErrors && !value.name.trim() ? "wiz-error" : undefined} />
          </Field>
          <Field label="Legal name" hint="If different from the business name">
            <input value={value.legalName} onChange={set("legalName")} />
          </Field>
          <Field
            label="Industry"
            required
            hint={isExisting && !locked ? "Changing the industry resets the CRM words and modules." : locked ? "Can't be changed after setup is finished." : undefined}
          >
            <select value={value.industryId} onChange={set("industryId")} disabled={locked}
              aria-invalid={showErrors && !value.industryId} aria-describedby={showErrors && !value.industryId ? "wiz-error" : undefined}>
              <option value="">{industries.length ? "Select an industry" : "No industries available"}</option>
              {industries.map((industry) => (
                <option key={industry.id} value={industry.id}>{industry.name}</option>
              ))}
            </select>
            {chosen && (
              <span className="sp-wiz-industry">
                <IndustryBadge identity={displayIdentity(chosen)} name={shownName} />
                <span><b>{shownName}</b>, {chosen.name}</span>
              </span>
            )}
          </Field>
          <Field label="Time zone" required bare>
            <TimeZoneSelect label="Time zone" value={value.timezone} onChange={(timezone) => onChange({ ...value, timezone })} />
          </Field>
          <Field label="Business email" bare>
            <EmailField label="Business email" value={value.email} onChange={(email) => onChange({ ...value, email })} placeholder="hello@business.com" showErrors={showErrors} />
          </Field>
          <Field label="Business phone" hint="The number customers know today" bare>
            <PhoneField value={value.phone} onChange={(phone) => onChange({ ...value, phone })} showErrors={showErrors} label="Business phone" />
          </Field>
          <Field label="Website" full bare>
            <UrlField label="Website" value={value.website} onChange={(website) => onChange({ ...value, website })} showErrors={showErrors} />
          </Field>
        </div>
      </Section>

      <Section title="Address">
        <div className="owner-form-grid">
          <Field label="Street address" full>
            <input value={value.addressLine1} onChange={set("addressLine1")} />
          </Field>
          <Field label="Address line 2" full>
            <input value={value.addressLine2} onChange={set("addressLine2")} placeholder="Suite, unit, floor" />
          </Field>
          <Field label="City"><input value={value.city} onChange={set("city")} /></Field>
          <Field label="State"><input value={value.state} onChange={set("state")} /></Field>
          <Field label="ZIP code"><input value={value.postalCode} onChange={set("postalCode")} /></Field>
          <Field label="Country">
            <select value={value.country} onChange={set("country")}>
              {COUNTRIES.map(([code, label]) => <option key={code} value={code}>{label}</option>)}
            </select>
          </Field>
        </div>
      </Section>
    </>
  );
}
