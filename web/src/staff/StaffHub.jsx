// The Staff page (D-383, owner approved 24 Dec 2026; ARCHITECTURE 18.4b): the industry's own word for its people. People (the UI Kit's Users list), Schedule,
// Time off and On call; ?person= opens one person. Owners, admins and managers see all of it; a team member the schedule and their own time off.
import { useEffect, useRef, useState } from "react";
import { AlertDialog, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { changed, explain, useLoad } from "../BusinessShared";
import { todayInput } from "../businessTime";
import { makeTerm } from "../businessWorkspace";
import { emailsOffPopup, inviteOutcome } from "../copy/inviteOutcome";
import { formatDate } from "../lib/format";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { receptionistName } from "../receptionistName.js";
import { navigate, usePlace } from "../router";
import { call } from "../siva/useDraft";
import { supabase } from "../supabase";
import { sendInvitationEmail } from "./invite";
import { OnCall, OnCallNow } from "./OnCall";
import { AccessPanel, Deactivate, PersonPanel, ReassignPanel, TimeOffPanel } from "./Panels";
import { People } from "./People";
import { Person } from "./Person";
import { Schedule, loadSchedule } from "./Schedule";
import { Requests, TimeOff, useTimeOff } from "./TimeOff";
import { H } from "./parts";
import { TABS, headline, hrefOf, personIn, refused, tabIn } from "./staffModel";

const Beside = ({ workspace, page, now, tz, words, k, onChanged, onNotice, base, stopped }) => {
  const list = useTimeOff(workspace.id, false, k);
  return <div className="tw:grid tw:items-start tw:gap-10 tw:lg:grid-cols-[minmax(0,1fr)_320px] tw:lg:gap-14"><Requests hideNone list={list} page={page} tz={tz} words={words} onChanged={onChanged} onNotice={onNotice} stopped={stopped} onAll={() => navigate(hrefOf(base, { tab: "timeoff" }))} />{page.can_manage && <OnCallNow workspace={workspace} page={page} now={now} tz={tz} refreshKey={k} onAll={() => navigate(hrefOf(base, { tab: "oncall" }))} />}</div>;
};

// D-187: Send again while invitation emails are off. Nothing was sent or changed, and a business can't turn them on
function EmailsOff({ invite, tz, onClose }) {
  const p = emailsOffPopup("crm", formatDate(invite.expires_at, tz));
  return <AlertDialog open onOpenChange={(o) => !o && onClose()}><AlertDialogContent className="zv"><AlertDialogHeader><AlertDialogTitle>{p.title}</AlertDialogTitle><AlertDialogDescription>{p.body}</AlertDialogDescription></AlertDialogHeader><AlertDialogFooter><AlertDialogCancel className={H}>{p.close}</AlertDialogCancel></AlertDialogFooter></AlertDialogContent></AlertDialog>;
}

export function StaffSection({ workspace, base, can, refreshKey, onNotice, onChanged }) {
  const place = usePlace(), tz = workspace.timezone, term = makeTerm(workspace), stopped = useStopped(), words = { one: term("staff"), many: term("staff_plural"), booking: term("appointment"), bookings: term("appointments") };
  const [bump, setBump] = useState(0), [now, setNow] = useState(() => new Date()), [panel, setPanel] = useState(null), k = `${refreshKey}:${bump}`, today = todayInput(tz, now), box = useRef(null), came = useRef(null), sending = useRef(false);
  useEffect(() => { const t = setInterval(() => setNow(new Date()), 60000); return () => clearInterval(t); }, []);
  const load = useLoad(async () => ({ of: workspace.id, ...(await call("zella_staff_page", { p_business_id: workspace.id })) }), [workspace.id, k]);
  const day = useLoad(async () => ({ today, ...(await loadSchedule(workspace.id, [today], tz)) }), [workspace.id, today, k]);
  const page = load.data, sched = day.data?.today === today ? day.data : null, again = () => { setBump((n) => n + 1); onChanged?.(); }, lead = page?.can_manage, tab = tabIn(place.search, lead), wanted = personIn(place.search);
  const open = (r) => { came.current = r.id; navigate(hrefOf(base, { person: r.id })); }, back = () => navigate(hrefOf(base));
  useEffect(() => { if (!wanted && came.current && page) { const id = came.current; came.current = null; setTimeout(() => [...(box.current?.querySelectorAll(`[data-person="${id}"]`) ?? [])].find((e) => e.offsetParent)?.focus(), 0); } }, [wanted, page]);
  const close = () => setPanel(null), saved = (m) => { close(); onNotice(m); again(); };
  async function act(work, words2) { try { const m = (await work()) ?? words2; if (m) onNotice(m); } catch (e) { onNotice(refused(e, explain)); } again(); }
  const actions = {
    open, edit: (person) => setPanel({ kind: "person", person }), toSchedule: (member) => setPanel({ kind: "person", member }), timeOff: (person) => setPanel({ kind: "off", person }), reassign: (r) => setPanel({ kind: "reassign", r }), access: (r, taking) => setPanel({ kind: "access", r, taking }), deactivate: (r) => setPanel({ kind: "gone", r }),
    reactivate: (r) => act(async () => { const { error } = await changed(supabase.from("staff_members").update({ is_active: true, updated_at: new Date().toISOString() }).eq("id", r.id).eq("business_id", workspace.id)); if (error) throw error; }, `${r.name} is active again.`),
    cancelInvite: (r) => act(() => call("zella_cancel_invitation", { p_invitation_id: r.invite.id }).then(() => null), "Invitation canceled."),
    // D-199: one request; D-187: while invitation emails are off nothing changed, and it says so
    resend: (i) => { if (sending.current) return; sending.current = true; act(async () => { const out = await sendInvitationEmail(i.id, true); if (out?.sent === false && out?.emailsOff === true) { setPanel({ kind: "emailsOff", invite: i }); return null; } return inviteOutcome(i.email, out); }).finally(() => { sending.current = false; }); },
  };
  if (!page) return <div className="zv">{load.error ? <StateView state="error" title={`Your ${words.many.toLowerCase()} didn't load`} detail={load.error} onRetry={load.reload} retrying={load.loading} /> : <StateView state="loading" rows={6} />}</div>;
  const seen = stopped ? { ...page, can_manage: false, can_access: false, can_set_roles: false, may_take: page.can_access, may_take_admin: page.can_set_roles } : page, shown = lead ? TABS : TABS.filter(([x]) => ["schedule", "timeoff"].includes(x));
  const one = wanted && page.people.find((p) => p.id === wanted), person = one && { ...one, kind: "person", key: one.id, invite: !one.role && page.invitations.find((i) => i.staff_id === one.id) || null };
  const panels = panel && <>{panel.kind === "person" && <PersonPanel workspace={workspace} page={page} person={panel.person} member={panel.member} words={words} receptionist={receptionistName(workspace)} onClose={close} onSaved={saved} />}{panel.kind === "off" && <TimeOffPanel workspace={workspace} page={page} person={panel.person} words={words} tz={tz} onClose={close} onSaved={saved} />}
    {panel.kind === "reassign" && <ReassignPanel workspace={workspace} r={panel.r} onClose={close} onSaved={saved} />}{panel.kind === "access" && <AccessPanel workspace={workspace} page={page} r={panel.r} taking={panel.taking} onEdit={() => actions.edit(panel.r)} onClose={close} onSaved={saved} />}{panel.kind === "emailsOff" && <EmailsOff invite={panel.invite} tz={tz} onClose={close} />}{panel.kind === "gone" && <Deactivate workspace={workspace} page={page} r={panel.r} words={words} onClose={close} onSaved={saved} />}</>;
  const notes = <>{stopped && workspace.role !== "viewer" && <Notice icon="lock">{PAYMENT_STOP_READ_ONLY}</Notice>}{load.error && <Notice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button type="button" variant="outline" className={H} onClick={load.reload}>Try again</Button>}>{load.error}</Notice>}
    {day.error && <Notice tone="warning" icon="schedule" role="alert" title="Today's schedule didn't load" action={<Button type="button" variant="outline" className={H} onClick={day.reload}>Try again</Button>}>{day.error}</Notice>}</>;
  if (wanted) return <div className="zv tw:flex tw:flex-col tw:gap-6">{notes}{person && (lead || person.id === page.my_staff_id) ? <Person key={person.id} r={person} workspace={workspace} base={base} page={seen} sched={sched} now={now} tz={tz} words={words} refreshKey={k} actions={actions} onBack={back} canCalendar={can("calendar")} stopped={stopped} /> : <><Button type="button" variant="ghost" className={`${H} tw:self-start`} onClick={back}><Icon name="arrow_back" size="sm" />{words.many}</Button><StateView state="empty" title="This person isn't available" detail="They may have been removed, or your role can't open them." /></>}{panels}</div>;
  const mayAsk = !stopped && (page.can_manage ? page.people.some((p) => p.is_active) : Boolean(page.my_staff_id));
  return (
    <div ref={box} className="zv tw:flex tw:flex-col tw:gap-8">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div><h1 className="tw:m-0 tw:text-2xl tw:font-bold">{words.many}</h1><p className="tw:m-0 tw:pt-1 tw:text-sm tw:text-muted-foreground">{headline(page, sched, words, now, tz)}</p></div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">{page.my_staff_id && !lead && <Button type="button" variant="outline" className={H} onClick={() => open({ id: page.my_staff_id })}>My profile</Button>}{mayAsk && <Button type="button" variant={lead ? "outline" : "default"} className={H} onClick={() => setPanel({ kind: "off" })}><Icon name="event_busy" size="sm" />{lead ? "Add time off" : "Request time off"}</Button>}{seen.can_manage && <Button type="button" className={H} data-pn-page-action onClick={() => setPanel({ kind: "person" })}><Icon name="add" size="sm" />Add {words.one.toLowerCase()}</Button>}</div></div>
      <Tabs value={tab} onValueChange={(v) => navigate(hrefOf(base, { tab: v }))} activationMode="manual" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" aria-label={words.many} className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{shown.map(([x, l]) => <TabsTrigger key={x} value={x} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{l}{x === "timeoff" && page.time_off_waiting > 0 && <Badge variant="secondary" aria-label={`${page.time_off_waiting} pending`}>{page.time_off_waiting}</Badge>}</TabsTrigger>)}</TabsList></Tabs>
      {notes}
      {!lead && !page.my_staff_id && <Notice icon="info">Your sign in isn&apos;t linked to a schedule yet. Ask an owner or admin to link it, then you can request time off.</Notice>}
      {tab === "people" ? <People page={seen} sched={sched} now={now} tz={tz} words={words} actions={actions} onAdd={seen.can_manage ? () => setPanel({ kind: "person" }) : null} />
        : tab === "schedule" ? <><Schedule workspace={workspace} base={base} page={page} now={now} tz={tz} words={words} refreshKey={k} /><Beside workspace={workspace} page={page} now={now} tz={tz} words={words} k={k} onChanged={again} onNotice={onNotice} base={base} stopped={stopped} /></>
        : tab === "timeoff" ? <TimeOff workspace={workspace} page={page} tz={tz} now={now} words={words} refreshKey={k} onChanged={again} onNotice={onNotice} stopped={stopped} />
        : <OnCall workspace={workspace} page={page} tz={tz} now={now} refreshKey={k} onNotice={onNotice} stopped={stopped} />}
      {panels}
    </div>
  );
}
