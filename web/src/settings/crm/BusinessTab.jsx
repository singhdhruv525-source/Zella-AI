// Settings, Business profile: the details customers and the AI receptionist get, the address, the time zone and the workspace's own words.
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { makeTerm } from "../../businessWorkspace";
import { checkEmail } from "../../formValidation";
import { formatPhoneUs } from "../../lib/format";
import { stateCode, usStates, usTimeZones } from "../../wizard/usPlaces";
import { uploadImage } from "../PersonalPanels";
import { useForm } from "../SettingsKit";
import { Act, Box, Facts, FormPanel, H, Links, MUTED, Problem, Row, Status, Two, WIDE } from "./parts";
import { ask, saveProfile } from "./settingsApi";
import { addressOf, bareWeb, openState, phoneOf, webOf } from "./settingsModel";

const INFO = ["name", "legal_name", "business_type", "phone", "alternate_phone", "email", "website", "description"], PLACE = ["address_line_1", "address_line_2", "city", "state", "postal_code", "timezone"];
const shownAs = { phone: (v) => (v ? formatPhoneUs(v) : ""), alternate_phone: (v) => (v ? formatPhoneUs(v) : ""), website: bareWeb, state: stateCode };
const formOf = (b, keys) => Object.fromEntries(keys.map((k) => [k, (shownAs[k] ?? ((v) => v ?? ""))(b[k])]));
const initials = (name) => (name || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((x) => x[0].toUpperCase()).join("");
const Face = ({ b, className }) => (b.logo_url ? <img src={b.logo_url} alt="" className={`tw:shrink-0 tw:rounded-full tw:bg-card tw:object-cover ${className}`} /> : <span aria-hidden="true" className={`tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:bg-primary tw:font-semibold tw:text-primary-foreground ${className}`}>{initials(b.name)}</span>);

function Logo({ ctx, b }) {
  const [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  async function pick(e) {
    const file = e.target.files?.[0]; e.target.value = ""; if (!file) return;
    setBusy(true); setProblem("");
    try { await ask("zella_set_business_logo", { p_business_id: ctx.w.id, p_url: await uploadImage(`business/${ctx.w.id}/logo`, file) }); ctx.onNotice("Logo updated."); ctx.reload(); ctx.onReload?.(); } catch (x) { setProblem(x.message); }
    setBusy(false);
  }
  return <Row label="Logo" note="PNG, JPEG or WebP, up to 2 MB"><div className="tw:flex tw:flex-wrap tw:items-center tw:gap-4"><Face b={b} className="tw:size-14" />
    {ctx.edit && <Button asChild variant="outline" className={H}><Label className="tw:cursor-pointer tw:has-focus-visible:ring-[3px] tw:has-focus-visible:ring-ring">{busy ? "Uploading…" : b.logo_url ? "Replace logo" : "Upload logo"}<input type="file" className="tw:sr-only" accept="image/png,image/jpeg,image/webp" disabled={busy} onChange={pick} /></Label></Button>}<Problem always>{problem}</Problem></div></Row>;
}

// one card of the profile: only the fields that changed are sent, over what the database has now
function useProfile(ctx, keys, check) {
  const form = useForm(formOf(ctx.s.business, keys));
  const save = () => form.save(async (v) => {
    const wrong = check?.(v); if (wrong) throw new Error(wrong);
    const sent = Object.fromEntries(keys.filter((k) => v[k] !== form.saved[k]).map((k) => [k, /phone$/.test(k) ? phoneOf(v[k]) : k === "website" ? webOf(v[k]) : v[k]]));
    const b = await saveProfile(ctx.w, sent, (b2) => { const latest = formOf(b2, keys); if (!Object.keys(sent).some((k) => latest[k] !== form.saved[k])) return false; form.rebase(latest); ctx.reload(); return true; }); ctx.reload(); if (["name", "timezone"].some((k) => k in sent)) ctx.onReload?.(); return formOf(b, keys);
  }, "Changes saved.");
  return { form, save };
}
const infoProblem = (v) => (!v.name.trim() ? "Enter the business name." : phoneOf(v.phone) === null ? "Phone: enter a US phone number." : phoneOf(v.alternate_phone) === null ? "Alternate phone: enter a US phone number." : v.email.trim() && checkEmail(v.email) ? `Email: ${checkEmail(v.email)}` : null);

function Info({ ctx }) {
  const id = useId(), { form, save } = useProfile(ctx, INFO, infoProblem), f = (k, p) => <Input id={id + k} className={WIDE} disabled={!ctx.edit || form.busy} value={form.values[k]} onChange={form.set(k)} {...p} />;
  return <Box title="Business information" form={ctx.edit ? form : null} onSave={save}>
    <Logo ctx={ctx} b={ctx.s.business} />
    <Row id={`${id}name`} label="Business name">{f("name", { maxLength: 200 })}</Row>
    <Row id={`${id}legal_name`} label="Legal name" note="Registered company name">{f("legal_name", { maxLength: 200, "aria-describedby": `${id}legal_namen` })}</Row>
    <Row id={`${id}business_type`} label="Business type">{f("business_type", { maxLength: 80 })}</Row>
    <Row id={`${id}phone`} label="Phone">{f("phone", { type: "tel" })}</Row>
    <Row id={`${id}alternate_phone`} label="Alternate phone">{f("alternate_phone", { type: "tel" })}</Row>
    <Row id={`${id}email`} label="Email">{f("email", { type: "email" })}</Row>
    <Row id={`${id}website`} label="Website">{f("website", { inputMode: "url" })}</Row>
    <Row id={`${id}description`} label="Description"><Textarea id={`${id}description`} rows={3} maxLength={1000} disabled={!ctx.edit || form.busy} value={form.values.description} onChange={form.set("description")} /></Row></Box>;
}
function Address({ ctx }) {
  const id = useId(), { form, save } = useProfile(ctx, PLACE), v = form.values, off = !ctx.edit || form.busy, p = (k) => ({ disabled: off, value: v[k], onChange: form.set(k) });
  return <Box title="Address and time zone" form={ctx.edit ? form : null} onSave={save}>
    <Row id={`${id}a`} label="Street address"><Input id={`${id}a`} className={WIDE} autoComplete="address-line1" maxLength={200} {...p("address_line_1")} /></Row>
    <Row id={`${id}b`} label="Suite or unit"><Input id={`${id}b`} className={WIDE} autoComplete="address-line2" maxLength={200} {...p("address_line_2")} /></Row>
    <Row label="City, state and ZIP code"><div className="tw:grid tw:grid-cols-[minmax(0,1fr)_110px] tw:gap-3 tw:sm:grid-cols-[minmax(0,1fr)_160px_110px]"><Input className={`${H} tw:max-sm:col-span-2`} aria-label="City" maxLength={120} {...p("city")} /><NativeSelect className={WIDE} aria-label="State" {...p("state")}><NativeSelectOption value="">State</NativeSelectOption>{usStates(v.state).map((x) => <NativeSelectOption key={x.code} value={x.code}>{x.name}</NativeSelectOption>)}</NativeSelect><Input className={H} aria-label="ZIP code" inputMode="numeric" maxLength={20} {...p("postal_code")} /></div></Row>
    <Row id={`${id}z`} label="Time zone" note="Used for hours, appointments and reports"><NativeSelect id={`${id}z`} className={WIDE} aria-describedby={`${id}zn`} {...p("timezone")}>{usTimeZones(v.timezone).map((x) => <NativeSelectOption key={x.zone} value={x.zone}>{x.label}</NativeSelectOption>)}</NativeSelect></Row></Box>;
}

const TERMS = [["customer", "Customer, singular"], ["customers", "Customers, plural"], ["staff", "Staff, singular"], ["staff_plural", "Staff, plural"], ["appointment", "Booking, singular"], ["appointments", "Bookings, plural"], ["service", "Service, singular"], ["services", "Services, plural"], ["job", "Job, singular"], ["jobs", "Jobs, plural"]];
function TermsPanel({ ctx, onClose }) {
  const id = useId(), term = makeTerm(ctx.w), [v, setV] = useState(() => Object.fromEntries(TERMS.map(([k]) => [k, term(k)])));
  return <FormPanel id={id} title="Edit terminology" description="Used in menus, pages and messages to your team." onClose={onClose} check={() => (TERMS.some(([k]) => !v[k].trim()) ? "Enter every term." : null)}
    work={async () => { const kept = Object.fromEntries(["visit", "visits"].filter((k) => ctx.w.terminology?.[k]).map((k) => [k, ctx.w.terminology[k]])); await ask("zella_save_terminology", { p_business_id: ctx.w.id, p_words: { ...kept, ...v } }); return "Terminology updated."; }} onDone={(m) => { onClose(); ctx.onNotice(m); ctx.onReload?.(); }}>
    <div className="tw:grid tw:grid-cols-2 tw:gap-4">{TERMS.map(([k, l]) => <div key={k} className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={id + k}>{l}</Label><Input id={id + k} className={WIDE} maxLength={40} value={v[k]} onChange={(e) => setV({ ...v, [k]: e.target.value })} /></div>)}</div></FormPanel>;
}

export function BusinessTab({ ctx }) {
  const { w, s } = ctx, b = s.business, now = openState(s, b.timezone || w.timezone, ctx.now), term = makeTerm(w), [terms, setTerms] = useState(false);
  const lines = [["location_on", addressOf(b)], ["call", b.phone && formatPhoneUs(b.phone)], ["mail", b.email], ["language", bareWeb(b.website)]].filter(([, t]) => t);
  return <><Two left={<><Info ctx={ctx} /><Address ctx={ctx} /></>} right={<>
    <Card className="tw:gap-0 tw:overflow-hidden tw:py-0"><div className="tw:h-24 tw:bg-[linear-gradient(120deg,var(--zella-primary-soft),var(--zella-info-bg))]" /><CardContent className="tw:-mt-9 tw:flex tw:flex-col tw:gap-4 tw:pb-6">
      <Face b={b} className="tw:size-18 tw:border-4 tw:border-card tw:text-lg" />
      <div><div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3"><h2 className="tw:m-0 tw:min-w-0 tw:text-lg tw:font-semibold tw:break-words">{b.name}</h2>{now && <Status tint={now.open ? "success" : null}>{now.open ? "Open" : "Closed"}</Status>}</div><p className={`tw:m-0 tw:pt-1 tw:text-sm ${MUTED}`}>{b.business_type || b.industry || w.industry}</p></div>
      {lines.length > 0 && <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0 tw:text-sm">{lines.map(([i, t]) => <li key={i} className="tw:flex tw:items-start tw:gap-3"><Icon name={i} size="sm" className={MUTED} /><span className="tw:min-w-0 tw:break-words">{t}</span></li>)}</ul>}</CardContent></Card>
    <Box title="Terminology" sub="Names used across your workspace" action={ctx.edit && <Act label="Edit terminology" onClick={() => setTerms(true)}>Edit</Act>}><Facts rows={[["Customers", term("customers")], ["Staff", term("staff_plural")], ["Bookings", term("appointments")], ["Services", term("services")]]} /></Box>
    <Links title="Workspace" ctx={ctx} items={[["Business capabilities", "settings/industry/capabilities"], ["Modules", "settings/industry/modules"], ["Roles and permissions", "settings/team/roles"], ["Plan and billing", "settings/billing/plan"]]} /></>} />
    {terms && <TermsPanel ctx={ctx} onClose={() => setTerms(false)} />}</>;
}
