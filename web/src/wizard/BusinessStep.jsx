// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does. Its rows, their order and their hints follow the owner-approved mock-up (14 Dec 2026,
// /dev/mockups/create-new): one label-left row each, the United States only at launch (BIZ-8).
import { useEffect, useRef, useState } from "react";
import { EmailField, UrlField } from "../formFields";
import IndustryBadge from "../admin/spaces/IndustryBadge.jsx";
import { displayIdentity } from "../admin/spaces/identity.js";
import { KitField as Field } from "./kitField";
import { stateCode, usCountries, usStates, usTimeZones } from "./usPlaces.js";
import { usPhoneProblem, usPhoneText, usPhoneValue } from "./usPhone.js";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";

export function BusinessStep({ value, onChange, industries, isExisting, locked, showErrors }) {
  const chosen = industries.find((i) => i.id === value.industryId) ?? null;
  // how the business will show in the admin's lists: its initials in its industry's colors
  const shownName = String(value.name ?? "").trim() || "New business";
  const set = (key) => (event) => onChange({ ...value, [key]: event.target.value });
  const industryHint = locked
    ? "Can't be changed after setup is finished."
    : isExisting
      ? "Changing the industry resets the CRM words and modules."
      : "Only launched industries are offered. A pilot industry needs a chosen pilot business.";

  return (
    <div className="owner-form-grid">
      <Field label="Business name" hint="As callers know it">
        <Input value={value.name} onChange={set("name")} placeholder="Example Rivera Plumbing"
          aria-invalid={showErrors && !value.name.trim()} aria-describedby={showErrors && !value.name.trim() ? "wiz-error" : undefined} />
      </Field>
      <Field label="Industry" hint={industryHint}>
          <NativeSelect value={value.industryId} onChange={set("industryId")} disabled={locked}
            aria-invalid={showErrors && !value.industryId} aria-describedby={showErrors && !value.industryId ? "wiz-error" : undefined}>
            <NativeSelectOption value="">{industries.length ? "Choose…" : "No industries available"}</NativeSelectOption>
            {industries.map((industry) => (
              <NativeSelectOption key={industry.id} value={industry.id}>{industry.name}</NativeSelectOption>
            ))}
          </NativeSelect>
          {chosen && (
            <span className="sp-wiz-industry">
              <IndustryBadge identity={displayIdentity(chosen)} name={shownName} />
              <span><b>{shownName}</b>, {chosen.name}</span>
            </span>
          )}
      </Field>
      <Field label="Legal name" hint="Optional">
        <Input value={value.legalName} onChange={set("legalName")} placeholder="Example Rivera Plumbing LLC" />
      </Field>
      <Field label="Country and time zone" hint="The United States only at launch" bare>
        <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2">
          <NativeSelect aria-label="Country" value={value.country || "US"} onChange={set("country")}>
            {usCountries(value.country).map(([code, label]) => <NativeSelectOption key={code} value={code}>{label}</NativeSelectOption>)}
          </NativeSelect>
          <NativeSelect aria-label="Time zone" value={value.timezone} onChange={set("timezone")}
            aria-invalid={showErrors && !value.timezone} aria-describedby={showErrors && !value.timezone ? "wiz-error" : undefined}>
            {!value.timezone && <NativeSelectOption value="">Choose…</NativeSelectOption>}
            {usTimeZones(value.timezone).map((z) => <NativeSelectOption key={z.zone} value={z.zone}>{z.label}</NativeSelectOption>)}
          </NativeSelect>
        </div>
      </Field>
      <Field label="Business phone and email" hint="Where the business can be reached; not the Zella Voice number" bare>
        <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2 tw:items-start">
          <UsPhone value={value.phone} onChange={(phone) => onChange({ ...value, phone })} showErrors={showErrors} />
          <EmailField label="Business email" value={value.email} onChange={(email) => onChange({ ...value, email })} placeholder="office@example.com" showErrors={showErrors} />
        </div>
      </Field>
      <Field label="Website" hint="Optional" bare>
        <UrlField label="Website" value={value.website} onChange={(website) => onChange({ ...value, website })} showErrors={showErrors} />
      </Field>
      <Field label="Address" hint="Street, city, state and ZIP code" bare>
        <div className="tw:grid tw:gap-2">
          <Input aria-label="Street address" value={value.addressLine1} onChange={set("addressLine1")} placeholder="100 Example Street" />
          {/* the approved mock-up has one street line; a second line saved before stays shown so it can be changed */}
          {value.addressLine2 ? (
            <Input aria-label="Address line 2" value={value.addressLine2} onChange={set("addressLine2")} placeholder="Suite, unit, floor (optional)" />
          ) : null}
          <div className="tw:grid tw:gap-2 tw:sm:grid-cols-[2fr_1fr_1fr]">
            <Input aria-label="City" value={value.city} onChange={set("city")} placeholder="Brooklyn" />
            <NativeSelect aria-label="State" value={stateCode(value.state)} onChange={set("state")}>
              <NativeSelectOption value="">Choose…</NativeSelectOption>
              {usStates(value.state).map((s) => <NativeSelectOption key={s.code} value={s.code}>{s.name}</NativeSelectOption>)}
            </NativeSelect>
            <Input aria-label="ZIP code" value={value.postalCode} onChange={set("postalCode")} placeholder="11201" inputMode="numeric" />
          </div>
        </div>
      </Field>
    </div>
  );
}

// The business phone: one plain US box from the kit (approved mock-up). The error shows once the admin leaves the box
// or presses continue, tied to the box (UX-18).
function UsPhone({ value, onChange, showErrors }) {
  const [text, setText] = useState(() => usPhoneText(value));
  const [touched, setTouched] = useState(false);
  const last = useRef(value ?? "");
  // a value replaced from outside (the saved business after a reload) is shown; the admin's own typing is not undone
  useEffect(() => {
    if ((value ?? "") === last.current) return;
    last.current = value ?? "";
    setText(usPhoneText(value));
  }, [value]);
  const problem = touched || showErrors ? usPhoneProblem(text) : "";
  return (
    <div className="tw:flex tw:flex-col tw:gap-1">
      <Input aria-label="Business phone" type="tel" inputMode="tel" autoComplete="tel-national" value={text} placeholder="(555) 555-0140"
        aria-invalid={Boolean(problem)} aria-describedby={problem ? "wiz-biz-phone-error" : undefined}
        onChange={(e) => { const out = usPhoneValue(e.target.value); last.current = out; setText(e.target.value); onChange(out); }} onBlur={() => setTouched(true)} />
      {problem && <p id="wiz-biz-phone-error" role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
    </div>
  );
}
