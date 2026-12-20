// Settings, Platform: Zella Voice's own details, language and time, branding and the maintenance notice. Read with
// platform_profile_get; saved with platform_profile_save (profile, branding) and maintenance_save, each checked by the
// server (owner-provision-business settings.ts: email, phone, https address, time zone and currency checked; the logo
// must be stored with Zella Voice; maintenance needs a Zella Voice owner or super admin and a reason).
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { uploadImage } from "../PersonalPanels";
import { Confirm, useAsync, useForm, when } from "../SettingsKit";
import { isPlatformOwner } from "../../lib/platformOwner.js";
import { fromZoneInputKeeping, toZoneInput, viewerZone, zoneName } from "../../lib/time";
import { Loaded, ReadOnlyNote, SettingsCard, SettingsField, SettingsFormCard, TAP, Value } from "./SettingsParts.jsx";
import { can } from "./canDo.js";

const call = (action, payload) => callOwnerFunction(action, payload);
const US_ZONES = ["America/New_York", "America/Chicago", "America/Denver", "America/Phoenix", "America/Los_Angeles", "America/Anchorage", "Pacific/Honolulu"];
const CURRENCIES = [["USD", "US dollars"], ["CAD", "Canadian dollars"], ["GBP", "British pounds"], ["EUR", "Euros"], ["AUD", "Australian dollars"]];
const COUNTRIES = [["US", "United States"], ["CA", "Canada"], ["GB", "United Kingdom"], ["AU", "Australia"]];

export default function PlatformSection({ me }) {
  const state = useAsync(() => call("platform_profile_get"), []);
  const canEdit = can(me, "platform.configure");
  return (
    <Loaded state={state}>{(d) => (
      <>
        {!canEdit && <ReadOnlyNote>Changing platform settings needs the platform settings permission. A Zella Voice owner can give it in Security, Users and access.</ReadOnlyNote>}
        <ProfileCards profile={d.profile ?? {}} canEdit={canEdit} />
        <BrandingCard branding={d.branding ?? {}} canEdit={canEdit} />
        <MaintenanceCard initial={d.maintenance ?? {}} allowed={isPlatformOwner(me) || me?.role === "super_admin"} reload={state.reload} />
      </>
    )}</Loaded>
  );
}

const profileFrom = (p) => ({
  display_name: p.display_name ?? "Zella Voice", legal_name: p.legal_name ?? "", support_email: p.support_email ?? "",
  support_phone: p.support_phone ?? "", website: p.website ?? "", address: p.address ?? "",
  country: p.country ?? "US", timezone: p.timezone ?? "America/New_York", currency: p.currency ?? "USD",
});

// Details and Language and time are two cards of one stored profile: each sends the whole profile, its own fields as
// typed and the other card's as last saved, so saving one never sends the other's unsaved edits.
function ProfileCards({ profile, canEdit }) {
  const [saved, setSaved] = useState(() => profileFrom(profile));
  const details = useForm({ display_name: saved.display_name, legal_name: saved.legal_name, support_email: saved.support_email, support_phone: saved.support_phone, website: saved.website, address: saved.address });
  const place = useForm({ country: saved.country, timezone: saved.timezone, currency: saved.currency });
  const saveWith = (form) => () => form.save(async (v) => {
    const r = await call("platform_profile_save", { section: "profile", values: { ...saved, ...v } });
    const next = profileFrom(r.value ?? {});
    setSaved(next);
    return Object.fromEntries(Object.keys(v).map((k) => [k, next[k]]));
  });
  const d = details.values, p = place.values;
  const zones = US_ZONES.includes(p.timezone) ? US_ZONES : [p.timezone, ...US_ZONES];
  const hasProfile = Boolean(profile.display_name || profile.support_email);
  return (
    <>
      <SettingsFormCard form={details} onSave={saveWith(details)} readOnly={!canEdit} title="Platform details"
        description="Zella Voice's own details, shown on sign in pages and to businesses in Help. Each business's own details are separate."
        hint={hasProfile ? "The server checks the email, phone and website." : "Not saved yet, so the defaults show."}>
        <SettingsField id="pf-name" label="Display name" description="The name businesses see."><Input id="pf-name" className={TAP} value={d.display_name} onChange={details.set("display_name")} maxLength={80} /></SettingsField>
        <SettingsField id="pf-legal" label="Legal company name" description="On invoices and legal documents."><Input id="pf-legal" className={TAP} value={d.legal_name} onChange={details.set("legal_name")} maxLength={200} placeholder="Not set" /></SettingsField>
        <SettingsField id="pf-email" label="Support email" description="Where businesses write for help."><Input id="pf-email" type="email" className={TAP} value={d.support_email} onChange={details.set("support_email")} placeholder="Not set" /></SettingsField>
        <SettingsField id="pf-phone" label="Support phone" description="With the country code, like +15551234567."><Input id="pf-phone" inputMode="tel" className={TAP} value={d.support_phone} onChange={details.set("support_phone")} placeholder="Not set" /></SettingsField>
        <SettingsField id="pf-web" label="Website" description="An https address."><Input id="pf-web" inputMode="url" className={TAP} value={d.website} onChange={details.set("website")} placeholder="Not set" /></SettingsField>
        <SettingsField id="pf-addr" label="Address" description="Zella Voice's business address."><Textarea id="pf-addr" value={d.address} onChange={details.set("address")} maxLength={300} placeholder="Not set" /></SettingsField>
      </SettingsFormCard>
      <SettingsFormCard form={place} onSave={saveWith(place)} readOnly={!canEdit} title="Language and time"
        description="How dates, times and money show on Zella Voice's own pages. Each business keeps its own time zone."
        hint="English (US) only. Dates show as Dec 20, 2026 and times as 2:14 PM.">
        <SettingsField id="pf-country" label="Country"><NativeSelect id="pf-country" className={TAP} value={p.country} onChange={place.set("country")}>
          {(COUNTRIES.some(([c]) => c === p.country) ? COUNTRIES : [[p.country, p.country], ...COUNTRIES]).map(([c, n]) => <NativeSelectOption key={c} value={c}>{n}</NativeSelectOption>)}</NativeSelect></SettingsField>
        <SettingsField id="pf-tz" label="Time zone" description="Used for platform emails and reports."><NativeSelect id="pf-tz" className={TAP} value={p.timezone} onChange={place.set("timezone")}>
          {zones.map((z) => <NativeSelectOption key={z} value={z}>{zoneName(z)}</NativeSelectOption>)}</NativeSelect></SettingsField>
        <SettingsField id="pf-cur" label="Currency"><NativeSelect id="pf-cur" className={TAP} value={p.currency} onChange={place.set("currency")}>
          {CURRENCIES.map(([c, n]) => <NativeSelectOption key={c} value={c}>{n}</NativeSelectOption>)}</NativeSelect></SettingsField>
      </SettingsFormCard>
    </>
  );
}

function BrandingCard({ branding, canEdit }) {
  const form = useForm({ logo_url: branding.logo_url ?? "", login_headline: branding.login_headline ?? "" });
  const [upload, setUpload] = useState({ busy: false, error: "" });
  const v = form.values;
  return (
    <SettingsFormCard form={form} readOnly={!canEdit} title="Branding" description="The logo and headline on the admin and business sign in pages."
      hint={upload.error ? <span role="alert" className="tw:text-destructive">{upload.error}</span> : "PNG, JPEG or WebP, up to 2 MB."}
      onSave={() => form.save(async (x) => (await call("platform_profile_save", { section: "branding", values: x })).value)}>
      <SettingsField label="Logo" description="Square, at least 256 pixels.">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
          {v.logo_url ? <img src={v.logo_url} alt="Logo" className="tw:size-12 tw:rounded-lg tw:object-contain" />
            : <div className="tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-lg tw:bg-[var(--zella-primary)] tw:font-semibold tw:text-[var(--zella-on-primary)]" aria-hidden="true">Z</div>}
          <span className="tw:text-sm tw:text-muted-foreground">{v.logo_url ? "Your logo" : "Zella Voice mark (default)"}</span>
          {canEdit && (
            <span className="tw:ml-auto tw:flex tw:gap-2">
              <label className={`${TAP} tw:inline-flex tw:cursor-pointer tw:items-center tw:rounded-md tw:border tw:border-input tw:px-3 tw:text-sm tw:font-medium tw:focus-within:ring-2 tw:focus-within:ring-ring tw:focus-within:ring-offset-2`}>
                {upload.busy ? "Uploading…" : v.logo_url ? "Replace" : "Upload"}
                <input type="file" className="tw:sr-only" accept="image/png,image/jpeg,image/webp" disabled={upload.busy} onChange={async (e) => {
                  const file = e.target.files?.[0]; e.target.value = ""; if (!file) return;
                  setUpload({ busy: true, error: "" });
                  try { form.set("logo_url")(await uploadImage("platform/logo", file)); setUpload({ busy: false, error: "" }); }
                  catch (err) { setUpload({ busy: false, error: `The logo wasn't uploaded: ${err.message}` }); }
                }} />
              </label>
              {v.logo_url && <Button type="button" variant="ghost" className={TAP} onClick={() => form.set("logo_url")("")}>Remove</Button>}
            </span>
          )}
        </div>
      </SettingsField>
      <SettingsField id="br-head" label="Sign in page headline" description="Optional. Shown under the logo."><Input id="br-head" className={TAP} value={v.login_headline} onChange={form.set("login_headline")} maxLength={120} placeholder="None" /></SettingsField>
    </SettingsFormCard>
  );
}

// datetime-local fields on the viewer's own clock (their profile's zone, else the device's; AA23), named in the hint.
// Each editor keeps the zone its fields were filled in (viewerZone() when it opened), so a profile zone that loads
// later never moves what is saved away from what the fields show.
const localInput = (v, zone) => toZoneInput(v, zone);
// a field still showing the stored instant saves that instant (a repeated-hour time never moves on an unrelated save)
const fromLocalKeeping = (v, zone, original) => fromZoneInputKeeping(v, zone, original);
const yourClock = (zone) => `In your time zone, ${zoneName(zone)}.`;

// The maintenance notice: shown on every sign in page, in the admin dashboard and in every business's workspace. It
// does not stop the app or block saving (the truth, not a read only mode: that needs a check in every save).
function MaintenanceCard({ initial, allowed, reload }) {
  const [draft, setDraft] = useState(() => {
    const zone = viewerZone();
    return { zone, message: initial.message ?? "", starts: localInput(initial.starts_at, zone), ends: localInput(initial.ends_at, zone) };
  });
  const [confirm, setConfirm] = useState(null);
  const active = Boolean(initial.active) && (!initial.ends_at || new Date(initial.ends_at) > new Date());
  const now = active && (!initial.starts_at || new Date(initial.starts_at) <= new Date());
  const save = (on) => async (reason) => {
    await call("maintenance_save", { active: on, message: draft.message, startsAt: fromLocalKeeping(draft.starts, draft.zone, initial.starts_at),
      endsAt: fromLocalKeeping(draft.ends, draft.zone, initial.ends_at), reason });
    reload();
  };
  return (
    <SettingsCard title="Maintenance notice" description="Shows a notice on every sign in page, in the admin dashboard and in every business's workspace. Calls are still answered, and nothing is blocked."
      action={now ? <StatusBadge tone="warning">Showing now</StatusBadge> : active ? <StatusBadge tone="info">Scheduled</StatusBadge> : <StatusBadge tone="neutral">Off</StatusBadge>}
      footer={allowed && (
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:px-6">
          <p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:text-xs tw:text-muted-foreground">{initial.set_at ? `Last changed ${when(initial.set_at)}.` : "Never turned on."} A reason is kept in the audit log.</p>
          {active && <Button type="button" variant="ghost" className={TAP} onClick={() => setConfirm("off")}>Turn off</Button>}
          <Button type="button" className={TAP} disabled={!draft.message.trim()} onClick={() => setConfirm("on")}>{active ? "Update notice" : "Turn on"}</Button>
        </div>
      )}>
      {!allowed && <p className="tw:m-0 tw:pb-3 tw:text-sm tw:text-muted-foreground">Only a Zella Voice owner or super admin can change the maintenance notice.</p>}
      <fieldset disabled={!allowed} className="tw:m-0 tw:min-w-0 tw:divide-y tw:divide-border tw:border-0 tw:p-0">
        <SettingsField id="mt-msg" label="Notice people will see" description="Up to 300 characters."><Textarea id="mt-msg" rows={2} maxLength={300} value={draft.message} onChange={(e) => setDraft({ ...draft, message: e.target.value })} placeholder="Zella Voice is being updated from 10 PM to 11 PM Eastern Time. Calls are still answered." /></SettingsField>
        <SettingsField id="mt-start" label="Starts" description={`Empty: now. ${yourClock(draft.zone)}`}><Input id="mt-start" type="datetime-local" className={TAP} value={draft.starts} onChange={(e) => setDraft({ ...draft, starts: e.target.value })} /></SettingsField>
        <SettingsField id="mt-end" label="Ends" description={`Empty: until it is turned off. ${yourClock(draft.zone)}`}><Input id="mt-end" type="datetime-local" className={TAP} value={draft.ends} onChange={(e) => setDraft({ ...draft, ends: e.target.value })} /></SettingsField>
      </fieldset>
      {initial.message && <SettingsField label="Showing now or scheduled"><Value>{initial.message}</Value></SettingsField>}
      {confirm && <Confirm title={confirm === "on" ? "Show the maintenance notice?" : "Turn the maintenance notice off?"} reason word={confirm === "on" ? "MAINTENANCE" : undefined}
        confirmLabel={confirm === "on" ? "Show notice" : "Turn off"} onClose={() => setConfirm(null)} onConfirm={save(confirm === "on")}>
        {confirm === "on" ? "Every admin and every business will see it on their next page load." : "The notice disappears for everyone."}
      </Confirm>}
    </SettingsCard>
  );
}
