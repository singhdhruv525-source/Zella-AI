// What opens over a person's page: their details, family and consent, their data, the lead's quotes and answers, and a merge.
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { PersonDataRights } from "../BusinessDataRights";
import { PeopleAndConsent } from "../BusinessPeople";
import { changed, explain, loadPeople, useLoad } from "../BusinessShared";
import { LeadTab, PersonPicker } from "../BusinessWork";
import { FIELD } from "../calls/parts";
import { EmailField, PhoneField } from "../formFields";
import { checkEmail, validatePhone } from "../formValidation";
import { formatPhoneUs } from "../lib/format";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { nameOf } from "./clientModel";

export function EditClient({ person, onClose, onSaved }) {
  const id = useId();
  const [start] = useState(() => ({ first_name: person.first_name ?? "", last_name: person.last_name ?? "", company_name: person.company_name ?? "", phone: person.phone ?? "", email: person.email ?? "", date_of_birth: person.date_of_birth ?? "", address: person.address ?? "", preferred_contact: person.preferred_contact ?? "", tags: (person.tags ?? []).join(", "), notes: person.notes ?? "", do_not_contact: Boolean(person.do_not_contact) }));
  const [form, setForm] = useState(start), [busy, setBusy] = useState(false), [error, setError] = useState(""), [showErrors, setShowErrors] = useState(false), [leaving, setLeaving] = useState(false);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  const dirty = Object.keys(start).filter((k) => form[k] !== start[k]);
  const close = () => { if (dirty.length && !leaving) setLeaving(true); else onClose(); };
  async function save(event) {
    event.preventDefault();
    setShowErrors(true);
    if (dirty.includes("phone") && validatePhone(form.phone)) return setError(`Phone: ${validatePhone(form.phone)}`);
    if (dirty.includes("email") && checkEmail(form.email)) return setError(`Email: ${checkEmail(form.email)}`);
    if (!dirty.length) return onClose();
    // only what was changed here, so nobody else's change made meanwhile is undone
    const clean = { tags: (v) => [...new Set(v.split(",").map((t) => t.trim()).filter(Boolean))], email: (v) => v.trim().toLowerCase() || null, do_not_contact: Boolean };
    const values = Object.fromEntries(dirty.map((k) => [k, (clean[k] ?? ((v) => v.trim() || null))(form[k])]));
    setBusy(true); setError("");
    const { error: failure } = await changed(supabase.from("customers").update({ ...values, updated_at: new Date().toISOString() }).eq("id", person.id));
    setBusy(false);
    if (failure) return setError(explain(failure));
    onSaved();
  }
  const text = (k, label, more) => <div className={FIELD}><Label htmlFor={id + k}>{label}</Label><Input id={id + k} value={form[k]} onChange={set(k)} {...more} /></div>;
  return (
    <Panel title="Edit details" description={nameOf(person)} onClose={close} busy={busy} footer={<><Button type="submit" form={id} disabled={busy}>{busy ? "Saving…" : "Save"}</Button><Button variant="outline" onClick={close} disabled={busy}>Cancel</Button></>}>
      <form id={id} className="tw:flex tw:flex-col tw:gap-4" onSubmit={save} noValidate>
        {leaving && <Notice tone="warning" icon="edit" role="alert">Your changes aren't saved. Save them, or close again to leave them.</Notice>}
        {error && <Notice tone="warning" icon="error" role="alert">{error}</Notice>}
        <div className={FIELD}><Label htmlFor={`${id}notes`}>Good to know</Label><Textarea id={`${id}notes`} rows={3} maxLength={4000} value={form.notes} onChange={set("notes")} /><p className="tw:m-0 tw:text-xs tw:text-muted-foreground">For the front desk only, such as preferences. Don't record medical or treatment details here.</p></div>
        <div className="tw:grid tw:grid-cols-2 tw:gap-3">{text("first_name", "First name")}{text("last_name", "Last name")}</div>
        {text("company_name", "Company")}
        <div className={FIELD}><Label htmlFor={`${id}phone`}>Phone</Label><PhoneField id={`${id}phone`} value={form.phone} onChange={(phone) => setForm((f) => ({ ...f, phone }))} showErrors={showErrors} label="Phone" /></div>
        <div className={FIELD}><Label htmlFor={`${id}email`}>Email</Label><EmailField id={`${id}email`} value={form.email} onChange={(email) => setForm((f) => ({ ...f, email }))} showErrors={showErrors} /></div>
        {text("address", "Address")}
        <div className="tw:grid tw:grid-cols-2 tw:gap-3">{text("date_of_birth", "Birthday", { type: "date" })}
          <div className={FIELD}><Label htmlFor={`${id}pref`}>Prefers</Label><NativeSelect id={`${id}pref`} className="tw:h-[var(--zella-tap-min)]" value={form.preferred_contact} onChange={set("preferred_contact")}><NativeSelectOption value="">No preference</NativeSelectOption><NativeSelectOption value="phone">Phone call</NativeSelectOption><NativeSelectOption value="sms">Text message</NativeSelectOption><NativeSelectOption value="email">Email</NativeSelectOption></NativeSelect></div></div>
        {text("tags", "Tags, with commas between them")}
        <Label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={form.do_not_contact} onCheckedChange={(v) => setForm({ ...form, do_not_contact: Boolean(v) })} />Do not contact at all: no calls, texts, emails or reminders</Label>
      </form>
    </Panel>
  );
}

export const PeoplePanel = ({ person, workspace, onNotice, onClose }) => <Panel title="Family and consent" description={nameOf(person)} onClose={onClose}><PeopleAndConsent workspace={workspace} subject={{ customer: person }} onNotice={onNotice} /></Panel>;
export const PrivacyPanel = ({ person, workspace, onNotice, onChanged, onClose }) => <Panel title="Copy or delete their data" description={nameOf(person)} onClose={onClose}><PersonDataRights person={person} workspace={workspace} onChanged={onChanged} onNotice={onNotice} /></Panel>;
export const LeadPanel = ({ person, workspace, onNotice, onChanged, onClose }) => <Panel title="Quotes and follow up" description={nameOf(person)} onClose={onClose}><LeadTab person={person} workspace={workspace} onChanged={onChanged} onNotice={onNotice} /></Panel>;

const Who = ({ label, p }) => <div className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3 tw:text-sm"><p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{label}</p><p className="tw:m-0 tw:font-medium">{nameOf(p)}</p><p className="tw:m-0 tw:text-muted-foreground">{p.phone ? formatPhoneUs(p.phone) : "No phone"}</p><p className="tw:m-0 tw:break-words tw:text-muted-foreground">{p.email || "No email"}</p></div>;
// The same person twice: this page stays, the other one's calls, messages, visits and notes come here. It can't be undone, so it asks.
export function MergeClient({ person, workspace, noun, onClose, onSaved }) {
  const [other, setOther] = useState(null), [sure, setSure] = useState(false), [busy, setBusy] = useState(false), [error, setError] = useState("");
  const same = other?.id === person.id, full = useLoad(async () => (other ? (await loadPeople([other.id]))[other.id] : null), [other?.id]);
  async function merge() {
    setBusy(true); setError("");
    const { error: failure } = await supabase.rpc("zella_merge_customers", { p_business_id: workspace.id, p_keep: person.id, p_drop: other.id });
    setBusy(false);
    if (failure) return setError(explain(failure));
    onSaved();
  }
  return (
    <Panel title="Merge with the same person" description={`Find the other page of this ${noun}.`} onClose={onClose} busy={busy} footer={other && !same && full.data && <><Button disabled={busy || !sure} onClick={merge}>{busy ? "Merging…" : "Merge into this page"}</Button><Button variant="outline" onClick={onClose} disabled={busy}>Cancel</Button></>}>
      {error && <Notice tone="warning" icon="error" role="alert" title="They weren't merged">{error}</Notice>}
      <div className="tw:[&_:is(input,button)]:min-h-[var(--zella-tap-min)]!"><PersonPicker businessId={workspace.id} label="The other page" value={other} onChange={(p) => { setOther(p); setSure(false); }} /></div>
      {same && <p role="alert" className="tw:m-0 tw:text-sm">That is this same page. Choose the other one.</p>}
      {other && !same && full.error && <Notice tone="warning" icon="error" role="alert">{full.error}</Notice>}
      {other && !same && full.data && <><Who label="This page stays" p={person} /><Who label="This one goes, and everything on it comes here" p={full.data} />
        <Label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={sure} onCheckedChange={(v) => setSure(Boolean(v))} />They are the same person. This can't be undone.</Label></>}
    </Panel>
  );
}
