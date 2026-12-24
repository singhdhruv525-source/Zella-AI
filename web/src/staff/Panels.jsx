// The Staff page's panels (D-383): add or edit a person, their access, time off, moving their open work, and deactivating them.
import { useId, useState } from "react";
import { cn } from "@/lib/utils";
import { AlertDialog, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { changed, defaultHours, explain, useLoad } from "../BusinessShared";
import { todayInput } from "../businessTime";
import { Field } from "../calendar/NewBooking";
import { inviteOutcome } from "../copy/inviteOutcome";
import { checkEmail } from "../formValidation";
import { formatPhoneUs } from "../lib/format";
import { call } from "../siva/useDraft";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { staffPhoneProblem } from "../wizard/teamStep.js";
import { sendInvitationEmail } from "./invite";
import { H, NOTE, soft } from "./parts";
import { COLORS, DAYS, affectsWords, colorOf, hoursProblem, nextColor, offTimes, ownHours, refused, roleLine, roleWord, rolesFor } from "./staffModel";

const WIDE = "tw:h-11 tw:w-full", FORM = "tw:flex tw:flex-col tw:gap-4 tw:[&_[data-slot=native-select-wrapper]]:w-full";
const Problem = ({ children }) => (children ? <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{children}</p> : null);
const Foot = ({ form, busy, verb, saving = "Saving…", onClose }) => <><Button type="button" variant="outline" className={H} disabled={busy} onClick={onClose}>Cancel</Button><Button type="submit" form={form} className={H} disabled={busy}>{busy ? saving : verb}</Button></>;
const RoleField = ({ id, value, onChange, isOwner }) => <Field id={id} label="Role" hint={roleLine(value)}><NativeSelect id={id} className={WIDE} value={value} onChange={(e) => onChange(e.target.value)}>{rolesFor(isOwner).map((r) => <NativeSelectOption key={r.value} value={r.value}>{r.label}</NativeSelectOption>)}</NativeSelect></Field>;
// "(212) 555-0118" or "+12125550118", as the database keeps it; null: not a US number
const e164 = (v) => { const d = v.replace(/\D/g, ""), ten = d.length === 11 && d[0] === "1" ? d.slice(1) : d; return !v.trim() ? "" : ten.length === 10 ? `+1${ten}` : null; };

// saves the invitation for this person, then emails it: what to say, never "sent" unless it was
export async function invitePerson(businessId, person, role) {
  const id = await call("zella_staff_invite_person", { p_business_id: businessId, p_staff_id: person.id, p_role: role });
  try { return inviteOutcome(person.email, await sendInvitationEmail(id)); } catch (e) { return `The invitation for ${person.email} is saved, but the email wasn't sent. ${e.message}`; }
}

function Hours({ hours, onChange }) {
  const set = (k, x) => onChange({ ...hours, [k]: { ...hours[k], ...x } });
  return <div className="tw:flex tw:flex-col tw:divide-y tw:divide-border tw:rounded-xl tw:bg-[var(--zella-alt)] tw:px-4">{DAYS.map(([k, name]) => { const d = hours[k] ?? {}, rest = Boolean(d.break_start || d.break_end); return <fieldset key={k} className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:border-0 tw:px-0 tw:py-2"><legend className="tw:sr-only">{name}</legend>
    <Label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:justify-between tw:gap-3">{name}<Switch checked={Boolean(d.on)} onCheckedChange={(on) => set(k, { on, start: d.start || "09:00", end: d.end || "17:00" })} /></Label>
    {d.on && <><div className="tw:grid tw:grid-cols-2 tw:gap-3"><Input type="time" className={cn(WIDE, "tw:bg-card")} aria-label={`${name}, start time`} value={d.start ?? ""} onChange={(e) => set(k, { start: e.target.value })} /><Input type="time" className={cn(WIDE, "tw:bg-card")} aria-label={`${name}, end time`} value={d.end ?? ""} onChange={(e) => set(k, { end: e.target.value })} /></div>
      <Label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={rest} onCheckedChange={(v) => set(k, v === true ? { break_start: "12:00", break_end: "13:00" } : { break_start: "", break_end: "" })} />Break</Label>
      {rest && <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:pb-2"><Input type="time" className={cn(WIDE, "tw:bg-card")} aria-label={`${name}, break start time`} value={d.break_start ?? ""} onChange={(e) => set(k, { break_start: e.target.value })} /><Input type="time" className={cn(WIDE, "tw:bg-card")} aria-label={`${name}, break end time`} value={d.break_end ?? ""} onChange={(e) => set(k, { break_end: e.target.value })} /></div>}</>}</fieldset>; })}</div>;
}

// person: one to edit. member: somebody with a sign in who gets a place on the schedule
export function PersonPanel({ workspace, page, person, member, words, receptionist, onClose, onSaved }) {
  const id = useId(), one = words.one.toLowerCase(), [f, setF] = useState({ name: person?.name ?? member?.name ?? "", title: person?.title ?? "", email: person?.email ?? "", phone: person?.phone ? formatPhoneUs(person.phone) : "", color: person?.color ?? nextColor(page.people) });
  const [own, setOwn] = useState(ownHours(person?.working_hours)), [hours, setHours] = useState({ ...defaultHours(), ...(person?.working_hours ?? {}) }), [access, setAccess] = useState(false), [role, setRole] = useState("staff"), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const set = (k) => (e) => { setProblem(""); setF({ ...f, [k]: e.target.value }); }, asks = !person && !member && page.can_access, colors = COLORS.some(([c]) => c === f.color.toUpperCase()) ? COLORS : [[f.color, "Current color"], ...COLORS];
  async function save(e) {
    e.preventDefault();
    const kept = person?.phone && f.phone.trim() === formatPhoneUs(person.phone), phone = kept ? person.phone : e164(f.phone), email = f.email.trim().toLowerCase();
    const wrong = !f.name.trim() ? "Enter a name." : phone === null || (!kept && staffPhoneProblem(phone, person?.phone ?? "")) ? "Enter a US phone number." : email && checkEmail(email) ? `Email: ${checkEmail(email)}` : access && !email ? "Enter an email address for the invitation." : own ? hoursProblem(hours) : null;
    if (wrong) return setProblem(wrong);
    setBusy(true);
    const row = { name: f.name.trim(), title: f.title.trim() || null, email: email || null, phone: phone || null, color: f.color, working_hours: own ? hours : {}, updated_at: new Date().toISOString() };
    const { data, error } = person ? await changed(supabase.from("staff_members").update(row).eq("id", person.id).eq("business_id", workspace.id)) : await supabase.from("staff_members").insert({ ...row, business_id: workspace.id, sort_order: page.people.length }).select("id").single();
    if (error) { setBusy(false); return setProblem(refused(error, explain)); }
    let said = person ? "Changes saved." : `${row.name} added.`;
    // the person is saved: what follows says so when it fails, and is offered again from their row
    if (member) { try { await call("zella_staff_link", { p_business_id: workspace.id, p_staff_id: data.id, p_user_id: member.key }); } catch (err) { said = `${row.name} added, but not linked to their sign in. ${refused(err, explain)} Use Give access to link them.`; } }
    if (asks && access) { try { said = `${row.name} added. ${await invitePerson(workspace.id, { id: data.id, email }, role)}`; } catch (err) { said = `${row.name} added, but not invited. ${refused(err, explain)} Use Give access to try again.`; } }
    onSaved(said);
  }
  return (
    <Panel title={person ? `Edit ${one}` : `Add ${one}`} description={`${receptionist} books ${words.bookings.toLowerCase()} during their working hours.`} busy={busy} onClose={onClose} footer={<Foot form={id} busy={busy} verb={person ? "Save" : `Add ${one}`} onClose={onClose} />}>
      <form id={id} noValidate onSubmit={save} className={FORM}>
        <Field id={`${id}n`} label="Name"><Input id={`${id}n`} className={WIDE} maxLength={120} value={f.name} onChange={set("name")} /></Field>
        <Field id={`${id}t`} label="Job title"><Input id={`${id}t`} className={WIDE} maxLength={80} value={f.title} onChange={set("title")} /></Field>
        <Field id={`${id}e`} label="Email"><Input id={`${id}e`} type="email" className={WIDE} value={f.email} onChange={set("email")} /></Field>
        <Field id={`${id}p`} label="Phone" hint="Required for on call shifts."><Input id={`${id}p`} type="tel" className={WIDE} value={f.phone} onChange={set("phone")} /></Field>
        <fieldset className="tw:m-0 tw:border-0 tw:p-0"><legend className="tw:p-0 tw:pb-2 tw:text-sm tw:font-medium">Calendar color</legend><div className="tw:flex tw:flex-wrap tw:gap-2">{colors.map(([c, l]) => <Label key={c} title={l} className="tw:relative tw:flex tw:size-11 tw:cursor-pointer tw:items-center tw:justify-center tw:rounded-full tw:has-focus-visible:ring-[3px] tw:has-focus-visible:ring-ring" style={{ ...soft(c), boxShadow: `inset 0 0 0 2px ${colorOf(c)}` }}><input type="radio" name={`${id}c`} className="tw:sr-only" checked={f.color.toUpperCase() === c.toUpperCase()} onChange={() => setF({ ...f, color: c })} /><span className="tw:sr-only">{l}</span>{f.color.toUpperCase() === c.toUpperCase() && <Icon name="check" size="sm" />}</Label>)}</div></fieldset>
        <Field id={`${id}h`} label="Working hours"><NativeSelect id={`${id}h`} className={WIDE} value={own ? "own" : "business"} onChange={(e) => { setProblem(""); setOwn(e.target.value === "own"); }}><NativeSelectOption value="business">Same as business hours</NativeSelectOption><NativeSelectOption value="own">Custom hours</NativeSelectOption></NativeSelect></Field>
        {own && <Hours hours={hours} onChange={(h) => { setProblem(""); setHours(h); }} />}
        {asks && <div className="tw:flex tw:flex-col tw:gap-4 tw:rounded-xl tw:bg-[var(--zella-alt)] tw:p-4"><Label htmlFor={`${id}a`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:justify-between tw:gap-4"><span>App access<span className={cn("tw:block tw:pt-1 tw:font-normal", NOTE)}>Invites them by email to sign in.</span></span><Switch id={`${id}a`} checked={access} onCheckedChange={setAccess} /></Label>{access && <RoleField id={`${id}r`} value={role} onChange={setRole} isOwner={page.can_set_roles} />}</div>}
        <Problem>{problem}</Problem>
      </form>
    </Panel>
  );
}

// person: null for a manager's choice of anyone
export function TimeOffPanel({ workspace, page, person, words, tz, onClose, onSaved }) {
  const id = useId(), today = todayInput(tz), people = page.people.filter((p) => p.is_active), mine = !page.can_manage;
  const [f, setF] = useState({ who: person?.id ?? (mine ? page.my_staff_id : ""), whole: true, day: today, last: today, from: "09:00", until: "12:00", reason: "" }), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const set = (k) => (e) => { setProblem(""); setF({ ...f, [k]: e.target.value, ...(k === "day" && f.last < e.target.value ? { last: e.target.value } : {}) }); };
  async function save(e) {
    e.preventDefault();
    if (!f.who) return setProblem(`Choose a ${words.one.toLowerCase()}.`);
    const t = offTimes(f, tz, today); if (t.problem) return setProblem(t.problem);
    setBusy(true);
    try { await call("zella_request_time_off", { p_business_id: workspace.id, p_staff_id: f.who, p_from: t.from, p_to: t.to, p_reason: f.reason.trim() || null }); onSaved(mine ? "Time off requested. You'll be notified when it's answered." : "Time off added. Affected bookings are in Tasks to reschedule."); }
    catch (err) { setProblem(refused(err, explain)); setBusy(false); }
  }
  return (
    <Panel title={mine ? "Request time off" : "Add time off"} description={mine ? "An owner, admin or manager approves it." : "These times can't be booked."} busy={busy} onClose={onClose} footer={<Foot form={id} busy={busy} verb={mine ? "Request" : "Add time off"} onClose={onClose} />}>
      <form id={id} noValidate onSubmit={save} className={FORM}>
        {!mine && <Field id={`${id}w`} label={words.one}><NativeSelect id={`${id}w`} className={WIDE} value={f.who} onChange={set("who")}><NativeSelectOption value="">Choose</NativeSelectOption>{people.map((p) => <NativeSelectOption key={p.id} value={p.id}>{p.name}</NativeSelectOption>)}</NativeSelect></Field>}
        <Label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={f.whole} onCheckedChange={(v) => { setProblem(""); setF({ ...f, whole: v === true }); }} />All day</Label>
        <div className="tw:grid tw:grid-cols-2 tw:gap-3"><div className={f.whole ? "" : "tw:col-span-2"}><Field id={`${id}d`} label={f.whole ? "Start date" : "Date"}><Input id={`${id}d`} type="date" min={today} className={WIDE} value={f.day} onChange={set("day")} /></Field></div>
          {f.whole ? <Field id={`${id}l`} label="End date"><Input id={`${id}l`} type="date" min={f.day} className={WIDE} value={f.last} onChange={set("last")} /></Field> : <><Field id={`${id}a`} label="Start time"><Input id={`${id}a`} type="time" className={WIDE} value={f.from} onChange={set("from")} /></Field><Field id={`${id}z`} label="End time"><Input id={`${id}z`} type="time" className={WIDE} value={f.until} onChange={set("until")} /></Field></>}</div>
        <Field id={`${id}r`} label="Reason (optional)" hint={mine ? "Shown to owners, admins and managers." : "Shown to managers and this person."}><Input id={`${id}r`} className={WIDE} maxLength={200} value={f.reason} onChange={set("reason")} /></Field>
        <Problem>{problem}</Problem>
      </form>
    </Panel>
  );
}

const useRoster = (id) => useLoad(() => call("zella_team_roster", { p_business_id: id }), [id]);
const People = ({ id, label, hint, roster, not, none, value, onChange }) => <Field id={id} label={label} hint={roster.error ? "The list didn't load. Close this and try again." : hint}><NativeSelect id={id} className={WIDE} value={value} disabled={!roster.data} onChange={(e) => onChange(e.target.value)}><NativeSelectOption value="">{none}</NativeSelectOption>{(roster.data ?? []).filter((p) => p.user_id !== not && p.role !== "viewer").map((p) => <NativeSelectOption key={p.user_id} value={p.user_id}>{p.name}</NativeSelectOption>)}</NativeSelect></Field>;

export function ReassignPanel({ workspace, r, onClose, onSaved }) {
  const id = useId(), user = r.user_id ?? r.key, roster = useRoster(workspace.id), [to, setTo] = useState(""), [note, setNote] = useState(""), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  async function save(e) {
    e.preventDefault(); if (!to) return setProblem("Choose who takes over.");
    setBusy(true); setProblem("");
    try { await call("zella_create_handover", { p_business_id: workspace.id, p_to_user: to, p_note: note.trim() || null, p_from_user: user }); onSaved("Work reassigned."); } catch (err) { setProblem(refused(err, explain)); setBusy(false); }
  }
  return (
    <Panel title="Reassign work" description={`Moves ${r.name}'s open leads, callbacks and requests to someone else.`} busy={busy} onClose={onClose} footer={<Foot form={id} busy={busy} verb="Reassign" onClose={onClose} />}>
      <form id={id} onSubmit={save} className={FORM}><People id={`${id}t`} label="Assign to" roster={roster} not={user} none="Choose" value={to} onChange={(v) => { setProblem(""); setTo(v); }} /><Field id={`${id}n`} label="Note (optional)"><Textarea id={`${id}n`} rows={3} maxLength={300} value={note} onChange={(e) => setNote(e.target.value)} /></Field><Problem>{problem}</Problem></form>
    </Panel>
  );
}

// somebody's access: their role (the owner changes it), removing it, or giving it with an invitation or a sign in that is here already
export function AccessPanel({ workspace, page, r, onEdit, onClose, onSaved }) {
  const id = useId(), user = r.user_id ?? r.key, has = Boolean(r.role), roster = useRoster(workspace.id), [role, setRole] = useState(r.role ?? "staff"), [link, setLink] = useState(""), [to, setTo] = useState(""), [taking, setTaking] = useState(false), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const mayTake = page.can_set_roles || r.role !== "admin", free = page.members ?? [];
  async function run(work) { setBusy(true); setProblem(""); try { onSaved(await work()); } catch (e) { setProblem(refused(e, explain)); setBusy(false); } }
  const save = (e) => { e.preventDefault(); run(async () => {
    if (taking) { await call("zella_offboard_member", { p_business_id: workspace.id, p_user_id: user, p_reassign_to: to || null }); return `${r.name} no longer has access.`; }
    if (has) { await call("zella_staff_role_set", { p_business_id: workspace.id, p_user_id: user, p_role: role, p_expected: r.role }); return `${r.name} is now ${roleWord(role)}.`; }
    if (link) { await call("zella_staff_link", { p_business_id: workspace.id, p_staff_id: r.id, p_user_id: link }); return `${r.name} is linked to their sign in.`; }
    return invitePerson(workspace.id, r, role); }); };
  const noEmail = !has && !link && !r.email, idle = has && !taking && (!page.can_set_roles || role === r.role);
  return (
    <Panel title={taking ? "Remove access" : has ? "Change access" : "Give access"} description={taking ? `${r.name} can't sign in to this business anymore. Their history stays.` : r.name} busy={busy} onClose={onClose}
      footer={<><Button type="button" variant="outline" className={H} disabled={busy} onClick={taking ? () => setTaking(false) : onClose}>{taking ? "Back" : "Cancel"}</Button><Button type="submit" form={id} variant={taking ? "destructive" : "default"} className={H} disabled={busy || idle || noEmail}>{busy ? "Saving…" : taking ? "Remove access" : has ? "Save" : link ? "Link" : "Send invitation"}</Button></>}>
      <form id={id} onSubmit={save} className={FORM}>
        {taking ? <People id={`${id}o`} label="Reassign open work to" hint="Leads, callbacks and requests move to this person." roster={roster} not={user} none="Leave unassigned" value={to} onChange={setTo} />
          : has ? <>{page.can_set_roles ? <RoleField id={`${id}r`} value={role} onChange={setRole} isOwner /> : <p className="tw:m-0 tw:text-sm">Role: {roleWord(r.role)}. Only the owner can change a role.</p>}{mayTake && <Button type="button" variant="outline" className={cn(H, "tw:self-start")} onClick={() => { setProblem(""); setTaking(true); }}>Remove access</Button>}</>
          : <>{free.length > 0 && <Field id={`${id}l`} label="Sign in" hint={link ? "Their schedule and this sign in become one person." : "An invitation is sent to their email."}><NativeSelect id={`${id}l`} className={WIDE} value={link} onChange={(e) => { setProblem(""); setLink(e.target.value); }}><NativeSelectOption value="">New invitation</NativeSelectOption>{free.map((m) => <NativeSelectOption key={m.user_id} value={m.user_id}>{m.name}, {roleWord(m.role)}</NativeSelectOption>)}</NativeSelect></Field>}
            {!link && <><RoleField id={`${id}r`} value={role} onChange={setRole} isOwner={page.can_set_roles} />{noEmail ? <p className="tw:m-0 tw:text-sm">Add their email address first. <Button type="button" variant="outline" className={cn(H, "tw:mt-2")} onClick={onEdit}>Edit {r.name}</Button></p> : <p className={cn("tw:m-0", NOTE)}>Invitation to {r.email}</p>}</>}</>}
        <Problem>{problem}</Problem>
      </form>
    </Panel>
  );
}

export function Deactivate({ workspace, page, r, words, onClose, onSaved }) {
  const id = useId(), roster = useRoster(workspace.id), mayTake = page.can_access && r.role && r.role !== "owner" && r.user_id !== page.me && (page.can_set_roles || r.role !== "admin"), [take, setTake] = useState(Boolean(mayTake)), [to, setTo] = useState(""), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const count = useLoad(async () => { const { count: n, error } = await supabase.from("appointments").select("id", { count: "exact", head: true }).eq("business_id", workspace.id).eq("staff_id", r.id).in("status", ["scheduled", "confirmed"]).gt("start_time", new Date().toISOString()); if (error) throw error; return { n: n ?? 0 }; }, [workspace.id, r.id]);
  async function save() { setBusy(true); setProblem(""); try { await call("zella_staff_deactivate", { p_business_id: workspace.id, p_staff_id: r.id, p_remove_access: take, p_reassign_to: take && to ? to : null }); onSaved(`${r.name} is inactive.`); } catch (e) { setProblem(refused(e, explain)); setBusy(false); } }
  return (
    <AlertDialog open onOpenChange={(o) => !o && !busy && onClose()}><AlertDialogContent className="zv"><AlertDialogHeader><AlertDialogTitle>Deactivate {r.name}?</AlertDialogTitle><AlertDialogDescription>They can't be booked anymore. Their history stays. {count.data ? `${affectsWords(count.data.n, words.booking, words.bookings)}${count.data.n ? ", in Tasks" : ""}.` : ""}</AlertDialogDescription></AlertDialogHeader>
      {mayTake && <div className={FORM}><Label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={take} onCheckedChange={(v) => setTake(v === true)} />Remove app access</Label>{take && <People id={`${id}o`} label="Reassign open work to" roster={roster} not={r.user_id} none="Leave unassigned" value={to} onChange={setTo} />}</div>}
      <Problem>{problem}</Problem>
      <AlertDialogFooter><AlertDialogCancel className={H} disabled={busy}>Cancel</AlertDialogCancel><Button type="button" variant="destructive" className={H} disabled={busy} onClick={save}>{busy ? "Saving…" : "Deactivate"}</Button></AlertDialogFooter></AlertDialogContent></AlertDialog>
  );
}
