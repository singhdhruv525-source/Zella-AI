// One person as a full page (owner approved 24 Dec 2026, D-371): the next visit on top, how to reach them, their figures, one story, and
// what the team should know. The figures and the story come from the server (sql/zella_clients.sql); each part can fail on its own.
import { useEffect, useRef, useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { DATA_RIGHTS_ROLES } from "../BusinessDataRights";
import { useRoster } from "../BusinessLeads";
import { showMoney } from "../BusinessMoney";
import { changed, explain, orThrow, sourceLabel, useLoad } from "../BusinessShared";
import { initials } from "../BusinessUI";
import { formatDay, formatTime } from "../businessTime";
import { makeTerm } from "../businessWorkspace";
import { lengthWords, waitsForPerson, whenWords } from "../calls/callWords";
import { assigneeChoices, canAssignWork, mayWorkOn } from "../crm/assignee";
import { taskTitle } from "../crm/taskTitle";
import { formatPhoneUs } from "../lib/format";
import { humanize } from "../copy/labels";
import { KIND_LABEL } from "../peopleLogic";
import { addLeaveGuard, navigate } from "../router";
import { supabase } from "../supabase";
import { TINT } from "../tasks/taskLook";
import { EditClient, LeadPanel, MergeClient, PeoplePanel, PrivacyPanel } from "./ClientPanels";
import { ComingUp } from "./ComingUp";
import { PATH, STORY, byDay, canCall, canWrite, firstOf, gapWords, nameOf, notYet, personHref, stepOf, storyIcon } from "./clientModel";

const SMALL = "tw:text-xs tw:text-muted-foreground", STORY_PAGE = 30;
const Box = ({ title, action, children }) => <Card className="tw:gap-3 tw:p-5"><div className="tw:flex tw:min-h-9 tw:items-center tw:justify-between tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2>{action}</div>{children}</Card>;
const Line = ({ icon, children }) => <li className="tw:flex tw:items-center tw:gap-3"><Icon name={icon} size="sm" /><span className="tw:min-w-0 tw:break-words">{children}</span></li>;
const calendarDay = (date) => new Intl.DateTimeFormat("en-US", { month: "long", day: "numeric", timeZone: "UTC" }).format(new Date(`${date}T12:00:00Z`));
const ALLOW = [["do_not_call", "Calls"], ["do_not_sms", "Texts"], ["do_not_email", "Emails"]];

export function ClientPage({ id, workspace, base, can, types, visits, messages, canEdit, refreshKey, onBack, onOpen, onNotice, onChanged, onBook, onTask, onWrite }) {
  const tz = workspace.timezone, term = makeTerm(workspace), one = term("customer");
  const roster = useRoster(workspace);
  const [bump, setBump] = useState(0), [panel, setPanel] = useState(""), [busy, setBusy] = useState(""), [problem, setProblem] = useState(""), [note, setNote] = useState("");
  const written = useRef("");
  useEffect(() => { written.current = note; });
  useEffect(() => addLeaveGuard(() => Boolean(written.current.trim())), []);
  const top = useRef(null);

  const rpc = async (fn, args) => { const { data, error } = await supabase.rpc(fn, { p_business_id: workspace.id, p_customer_id: id, ...args }); if (notYet(error)) return { old: true }; if (error) throw error; return data; };
  const person = useLoad(async () => {
    const [row] = orThrow(await supabase.from("customers").select("*").eq("business_id", workspace.id).eq("id", id).limit(1));
    if (!row) throw new Error("This person isn't on your list any more.");
    return row;
  }, [id, refreshKey]);
  // a page opened over a list starts at the top, with the keyboard on the name
  const there = Boolean(person.data);
  useEffect(() => { if (there) { window.scrollTo(0, 0); top.current?.focus({ preventScroll: true }); } }, [there]);
  const card = useLoad(() => rpc("zella_client_card"), [id, refreshKey]);
  const people = useLoad(() => rpc("zella_people_panel", { p_record_id: null }), [id, refreshKey]);
  const files = useLoad(() => rpc("zella_client_files"), [id, refreshKey]);
  const records = useLoad(async () => orThrow(await supabase.from("crm_records").select("id, type_key, title, status, updated_at").eq("business_id", workspace.id).eq("customer_id", id).is("archived_at", null).order("updated_at", { ascending: false }).limit(20)), [id, refreshKey]);
  // what waits for the team: a caller who asked for a person, a change of phone or email asked for on a call
  const waits = useLoad(async () => {
    const [calls, changes] = await Promise.all([
      supabase.from("calls_view").select("*").eq("business_id", workspace.id).eq("customer_id", id).eq("needs_human", true).is("escalation_resolved_at", null).order("created_at", { ascending: false }).limit(5),
      supabase.from("customer_pending_changes").select("id, field, new_value, created_at").eq("business_id", workspace.id).eq("customer_id", id).eq("status", "pending").order("created_at"),
    ]);
    return { calls: orThrow(calls).filter(waitsForPerson), changes: orThrow(changes) };
  }, [id, refreshKey]);

  // ---------- The story, a page at a time ----------
  const [kind, setKind] = useState(""), [older, setOlder] = useState({ key: "", rows: [], next: null });
  const first = useLoad(async () => ({ kind, ...await rpc("zella_client_story", { p_kind: kind || null, p_before: null, p_limit: STORY_PAGE }) }), [id, kind, refreshKey]);
  const story = first.data?.kind === kind ? first.data : null, key = `${kind}:${story?.rows?.[0]?.id ?? ""}`, more = older.key === key ? older : { rows: [], next: story?.next ?? null };
  const showOlder = async () => {
    setBusy("older"); setProblem("");
    try { const d = await rpc("zella_client_story", { p_kind: kind || null, p_before: more.next, p_limit: STORY_PAGE }); setOlder({ key, rows: [...more.rows, ...(d.rows ?? [])], next: d.next ?? null }); } catch (e) { setProblem(explain(e)); }
    setBusy("");
  };

  const refresh = () => { setBump((n) => n + 1); person.reload(); card.reload(); people.reload(); files.reload(); records.reload(); waits.reload(); first.reload(); onChanged?.(); };
  const run = async (name, work, message) => {
    setBusy(name); setProblem("");
    const { error } = await work();
    setBusy("");
    if (error) { setProblem(explain(error)); return false; }
    onNotice(message);
    refresh();
    return true;
  };

  const goBack = <Button variant="ghost" className="tw:-mb-3 tw:-ms-3 tw:self-start" onClick={onBack}><Icon name="arrow_back" size="sm" />Back</Button>;
  if (!person.data) return <div className="zv tw:flex tw:flex-col tw:gap-6">{goBack}{person.error ? <StateView state="error" title="This person didn't load" detail={person.error} onRetry={person.reload} retrying={person.loading} /> : <StateView state="loading" rows={6} />}</div>;

  const p = person.data, name = nameOf(p), c = card.data?.old ? null : card.data, isLead = c ? Boolean(c.lead) : Boolean(p.lead_stage) && p.lead_stage !== "won", step = c?.lead?.step ?? stepOf(p.lead_stage), manage = canAssignWork(workspace.role);
  const mayStage = canEdit && mayWorkOn(workspace, p.assigned_to, { nobody: true });
  const setAllowed = (field, label, on) => run(field, () => changed(supabase.from("customers").update({ [field]: !on, updated_at: new Date().toISOString() }).eq("id", id)), `${label} ${on ? "allowed" : "turned off"} for ${firstOf(p)}.`);
  const facts = [visits && c && [c.visits.toLocaleString("en-US"), `${c.visits === 1 ? "visit" : "visits"}${c.gap_days ? `, about ${gapWords(c.gap_days)}` : ""}${c.no_shows ? `, ${c.no_shows} missed` : ""}`], visits && c?.last_visit && [formatDay(c.last_visit, tz), "last visit"],
    ...(c?.money ?? []).flatMap((m) => [[showMoney(m.paid_minor, m.currency), "paid so far"], [showMoney(m.owed_minor, m.currency), "owed"]]), c?.usual_staff?.name && [c.usual_staff.name.split(" ")[0], "is who they usually see"], [formatDay(p.created_at, tz), "added"]].filter(Boolean).slice(0, 5);
  const links = { call: can("calls") && ((r) => [["Open call", () => navigate(`${base}/calls?call=${r.link_id ?? r.id}`)]]), message: messages && ((r) => r.link_id && [["Open messages", () => navigate(`${base}/inbox?open=${r.link_id}`)]]) };
  const kin = (people.data?.relationships ?? []).filter((r) => r.state !== "revoked"), groups = [...new Set((records.data ?? []).map((r) => r.type_key))].map((k) => [types?.find((t) => t.key === k), records.data.filter((r) => r.type_key === k)]).filter(([t]) => t);
  const Edit = ({ to, children }) => <Button variant="ghost" onClick={() => setPanel(to)}>{children}</Button>;
  const openFile = async (f) => {
    const { data, error } = await supabase.storage.from("record-files").createSignedUrl(f.path, 300, f.kind === "photo" ? undefined : { download: f.file_name });
    if (error) setProblem("That file didn't open. Try again."); else window.open(data.signedUrl, "_blank", "noopener");
  };
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-6">
      {goBack}
      <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
        <div className="tw:flex tw:min-h-28 tw:flex-wrap tw:items-start tw:justify-between tw:gap-3 tw:bg-[var(--zella-primary-soft)] tw:px-6 tw:pt-5 tw:pb-14">
          <p className="tw:m-0 tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:text-sm tw:font-semibold"><Icon name={isLead ? "filter_alt" : "event"} size="sm" />{isLead ? `A lead from ${sourceLabel(p.source).toLowerCase()}, added ${whenWords(p.created_at, tz).replace(/^(Today|Yesterday)/, (w) => w.toLowerCase())}` : !visits ? `${one} since ${formatDay(p.created_at, tz)}` : c?.next_visit ? `Next visit ${whenWords(c.next_visit.at, tz).replace(/^(Today|Tomorrow)/, (w) => w.toLowerCase())}${c.next_visit.title ? `, ${c.next_visit.title}` : ""}` : card.loading ? "Looking up the next visit" : "Nothing booked"}</p>
          {visits && !isLead && c?.next_visit && <Button variant="outline" onClick={() => navigate(`${base}/calendar`)}>Open the calendar</Button>}
        </div>
        <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-x-5 tw:gap-y-3 tw:px-6 tw:pb-5">
          <Avatar className="tw:-mt-10 tw:size-24 tw:border-4 tw:border-card" aria-hidden="true"><AvatarFallback className="tw:bg-primary tw:text-2xl tw:text-primary-foreground">{name === "No name yet" ? <Icon name="person" /> : initials(name)}</AvatarFallback></Avatar>
          <div className="tw:min-w-0 tw:flex-1 tw:basis-56 tw:pt-3"><h1 ref={top} tabIndex={-1} className="tw:m-0 tw:text-2xl tw:font-bold tw:break-words tw:outline-none! tw:shadow-none!">{name}</h1><p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground">{[p.company_name !== name && p.company_name, isLead ? `Lead: ${step === "lost" ? "didn't work out" : PATH.find(([k]) => k === step)[1].toLowerCase()}` : one].filter(Boolean).join(", ")}{(p.tags ?? []).map((t) => <Badge key={t} variant="outline">{t}</Badge>)}</p></div>
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            {canCall(p) && <Button asChild><a href={`tel:${p.phone}`}><Icon name="call" size="sm" />Call</a></Button>}
            {messages && canEdit && canWrite(p) && <Button variant="outline" onClick={() => onWrite(id)}><Icon name="sms" size="sm" />Message</Button>}
            {onBook && <Button variant="outline" onClick={() => onBook(p)}><Icon name="event" size="sm" />Book</Button>}
            {canEdit && <Button variant="outline" onClick={() => onTask({ id, name })}><Icon name="add_task" size="sm" />Add task</Button>}
            {(canEdit || DATA_RIGHTS_ROLES.includes(workspace.role)) && <DropdownMenu modal={false}>
              <DropdownMenuTrigger asChild><Button variant="outline" size="icon" aria-label="More"><Icon name="more_horiz" size="sm" /></Button></DropdownMenuTrigger>
              <DropdownMenuContent align="end" className="zv tw:[&_[role=menuitem]]:min-h-[var(--zella-tap-min)]">
                {canEdit && <DropdownMenuItem onSelect={() => setPanel("edit")}>Edit details</DropdownMenuItem>}
                {canEdit && <DropdownMenuItem onSelect={() => run("contacted", () => changed(supabase.from("customers").update({ last_contacted_at: new Date().toISOString(), updated_at: new Date().toISOString() }).eq("id", id)), "Marked as contacted.")}>Mark contacted</DropdownMenuItem>}
                <DropdownMenuItem onSelect={() => setPanel("lead")}>Quotes and follow up</DropdownMenuItem>
                {canEdit && manage && <DropdownMenuItem onSelect={() => setPanel("merge")}>Merge with the same person</DropdownMenuItem>}
                {DATA_RIGHTS_ROLES.includes(workspace.role) && <DropdownMenuItem onSelect={() => setPanel("privacy")}>Copy or delete their data</DropdownMenuItem>}
              </DropdownMenuContent>
            </DropdownMenu>}
          </div>
        </div>
        {facts.length > 0 && <dl className="tw:m-0 tw:flex tw:flex-wrap tw:gap-x-10 tw:gap-y-4 tw:border-t tw:border-border tw:px-6 tw:py-4">{facts.map(([v, l]) => <div key={`${l}${v}`} className="tw:flex tw:min-w-28 tw:flex-1 tw:flex-col-reverse tw:justify-end"><dt className={SMALL}>{l}</dt><dd className="tw:m-0 tw:text-xl tw:font-bold tw:tabular-nums">{v}</dd></div>)}</dl>}
      </Card>

      {problem && <Notice tone="warning" icon="error" role="alert" title="That wasn't saved">{problem}</Notice>}
      {person.error && <Notice tone="warning" icon="history" role="alert" title="Showing what we loaded before" action={<Button variant="outline" onClick={person.reload}>Try again</Button>}>{person.error}</Notice>}
      {(card.error || waits.error) && <Notice tone="warning" icon="history" role="alert" title={card.error ? "Their visits and payments didn't load" : "What waits for your team didn't load"} action={<Button variant="outline" onClick={() => { card.reload(); waits.reload(); }}>Try again</Button>}>{card.error || waits.error}</Notice>}
      {p.do_not_contact && <Notice tone="warning" icon="block" title={`${firstOf(p)} asked not to be contacted`}>No calls, texts, emails or reminders go to this person.</Notice>}
      {waits.data?.calls.length > 0 && <Notice tone="warning" icon="support_agent" title={`${firstOf(p)} asked for a person`} action={can("calls") && <Button onClick={() => navigate(`${base}/calls?call=${waits.data.calls[0].id}`)}>Open call</Button>}>{waits.data.calls[0].summary || `On a call ${whenWords(waits.data.calls[0].created_at, tz)}.`}</Notice>}
      {(waits.data?.changes ?? []).map((x) => <Notice key={x.id} tone="info" icon="edit" title="Check this change" action={canEdit && <span className="tw:flex tw:gap-2"><Button variant="outline" disabled={Boolean(busy)} onClick={() => run(x.id, () => supabase.rpc("zella_customer_pending_change_decide", { p_id: x.id, p_approve: false }), "Change rejected.")}>No</Button><Button disabled={Boolean(busy)} onClick={() => run(x.id, () => supabase.rpc("zella_customer_pending_change_decide", { p_id: x.id, p_approve: true }), "Change approved.")}>OK</Button></span>}>A caller on this number asked to change the {x.field === "email" ? "email" : "phone number"} to {x.field === "email" ? x.new_value : formatPhoneUs(x.new_value)}. Nothing has changed yet.</Notice>)}

      <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <Card className="tw:gap-4 tw:p-5">
            <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Their story</h2>
              <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-1">{STORY.filter(([k]) => (k !== "visits" || visits) && (k !== "money" || c?.money)).map(([k, l]) => <Button key={l} variant={kind === k ? "secondary" : "ghost"} aria-pressed={kind === k} className="tw:px-3" onClick={() => setKind(k)}>{l}</Button>)}</div></div>
            {canEdit && <form className="tw:flex tw:items-end tw:gap-2" onSubmit={async (e) => { e.preventDefault(); if (note.trim() && await run("note", () => supabase.rpc("zella_client_note", { p_customer_id: id, p_body: note.trim() }), "Note added.")) setNote(""); }}>
              <Textarea rows={1} maxLength={2000} aria-label="Add a note" placeholder="Add a note for your team" value={note} onChange={(e) => setNote(e.target.value)} className="tw:min-h-[var(--zella-tap-min)] tw:flex-1" /><Button type="submit" variant="outline" disabled={busy === "note" || !note.trim()}>Add</Button></form>}
            <div aria-busy={first.loading} className="tw:flex tw:flex-col tw:gap-2">
              {!story ? (first.error ? <StateView state="error" title="The story didn't load" detail={first.error} onRetry={first.reload} retrying={first.loading} /> : <StateView state="loading" rows={4} />)
                : story.old ? <StateView state="empty" title="The story starts soon" detail="It shows here once Zella Voice finishes an update." />
                : !story.rows.length ? <StateView state="empty" title="Nothing here yet" detail="Calls, messages, visits and notes show here as they happen." />
                : byDay([...story.rows, ...more.rows], tz).map(([day, rows]) => (
                  <section key={day} aria-label={day}><h3 className="tw:m-0 tw:pb-3 tw:text-xs tw:font-semibold tw:text-muted-foreground">{day}</h3>
                    <ol className="tw:m-0 tw:list-none tw:p-0">{rows.map((r, n) => { const [icon, tint] = storyIcon(r.kind), go = links[r.kind] ? links[r.kind](r) : null, money = r.amount_minor != null ? showMoney(r.amount_minor, r.currency) : ""; return (
                      <li key={`${r.kind}${r.id}`} className="tw:flex tw:gap-3">
                        <span aria-hidden="true" className="tw:flex tw:flex-col tw:items-center"><span className={`tw:grid tw:size-9 tw:place-items-center tw:rounded-full ${TINT[tint]}`}><Icon name={icon} size="sm" /></span>{n < rows.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</span>
                        <div className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-wrap tw:items-start tw:gap-2 tw:pb-5"><div className="tw:min-w-0 tw:flex-1 tw:basis-48">
                          <p className="tw:m-0 tw:text-sm tw:font-semibold tw:break-words">{r.kind === "note" ? `${r.by_name || "Your team"}'s note` : r.kind === "call" ? `${r.title || "Call"}${r.seconds ? `, ${lengthWords(r.seconds)}` : ""}` : r.kind === "task" ? taskTitle(r.title) : [r.title, money].filter(Boolean).join(", ")}</p>
                          {r.detail && <p className="tw:m-0 tw:text-sm tw:break-words tw:whitespace-pre-line">{r.detail}</p>}
                          <p className={`tw:m-0 ${SMALL}`}>{[formatTime(r.at, tz), r.status && humanize(r.status), r.kind !== "note" && r.by_name].filter(Boolean).join(", ")}</p></div>
                          {(go || []).map(([l, on]) => <Button key={l} variant="outline" onClick={on}>{l}</Button>)}</div>
                      </li>); })}</ol>
                  </section>))}
              {story && more.next && <Button variant="outline" disabled={busy === "older"} onClick={showOlder}>{busy === "older" ? "Loading…" : "Show older"}</Button>}
            </div>
          </Card>
          {files.data?.length > 0 && <Box title="Files and photos"><ul className="tw:m-0 tw:grid tw:list-none tw:gap-2 tw:p-0 tw:sm:grid-cols-2">{files.data.map((f) => <li key={f.id}><Button variant="outline" className="tw:w-full tw:justify-start" onClick={() => openFile(f)}><Icon name={f.kind === "photo" ? "image" : "description"} size="sm" /><span className="tw:truncate">{f.caption || f.file_name}</span></Button></li>)}</ul></Box>}
          {files.error && <Notice tone="warning" icon="attach_file" role="alert" title="Their files didn't load" action={<Button variant="outline" onClick={files.reload}>Try again</Button>}>{files.error}</Notice>}
        </div>

        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          {isLead && <Box title="Where they are" action={<Edit to="lead">Quotes and answers</Edit>}>
            <div role="group" aria-label="Move this lead" className="tw:grid tw:grid-cols-2 tw:gap-2">{PATH.map(([k, l, , stage]) => <Button key={k} variant={step === k ? "default" : "outline"} aria-pressed={step === k} disabled={!mayStage || Boolean(busy) || step === k} onClick={() => run(k, () => supabase.rpc("zella_set_lead_stage", { p_customer_id: id, p_stage: stage }), `Moved to ${l}.`)}>{l}</Button>)}</div></Box>}
          <ComingUp id={id} workspace={workspace} refreshKey={`${refreshKey}:${bump}`} />
          <Box title="Good to know" action={canEdit && <Edit to="edit">Edit</Edit>}><p className={`tw:m-0 tw:text-sm tw:break-words tw:whitespace-pre-line ${p.notes ? "" : "tw:text-muted-foreground"}`}>{p.notes || "Nothing written yet. What should your team always know?"}</p></Box>
          {groups.map(([t, rows]) => <Box key={t.key} title={t.plural} action={can(`rec:${t.key}`) && <Button variant="ghost" onClick={() => navigate(`${base}/records/${encodeURIComponent(t.key)}`)}>Open</Button>}><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{rows.map((r) => <li key={r.id} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-sm"><span className="tw:min-w-0 tw:break-words"><span className="tw:block tw:font-medium">{r.title}</span><span className={SMALL}>Updated {formatDay(r.updated_at, tz)}</span></span><StatusBadge tone={(t.closed_statuses ?? []).includes(r.status) ? "success" : "neutral"}>{(t.statuses ?? []).find((s) => s.key === r.status)?.label ?? humanize(r.status)}</StatusBadge></li>)}</ul></Box>)}
          {records.error && <Notice tone="warning" icon="folder" role="alert" title="Their records didn't load" action={<Button variant="outline" onClick={records.reload}>Try again</Button>}>{records.error}</Notice>}
          <Box title="Contact" action={canEdit && <Edit to="edit">Edit</Edit>}>
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm"><Line icon="call">{p.phone ? formatPhoneUs(p.phone) : "No phone"}</Line><Line icon="mail">{p.email || "No email"}</Line>{p.address && <Line icon="location_on">{p.address}</Line>}{p.date_of_birth && <Line icon="cake">{calendarDay(p.date_of_birth)}</Line>}</ul>
            <fieldset className="tw:m-0 tw:flex tw:flex-col tw:border-0 tw:border-t tw:border-border tw:p-0 tw:pt-2"><legend className="tw:sr-only">How we may contact {firstOf(p)}</legend>{ALLOW.map(([f, l]) => { const on = !p[f] && !p.do_not_contact; return <Label key={f} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:text-sm tw:font-normal"><span>{l}{on ? "" : ", not allowed"}</span><Switch checked={on} disabled={!canEdit || p.do_not_contact || Boolean(busy)} onCheckedChange={(v) => setAllowed(f, l, v)} aria-label={`${l} allowed`} /></Label>; })}</fieldset>
            <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:pt-3 tw:text-sm"><Label htmlFor="client-owner" className="tw:font-normal">Who looks after them</Label>
              {manage && canEdit ? <NativeSelect id="client-owner" className="tw:h-[var(--zella-tap-min)]" value={p.assigned_to ?? ""} disabled={Boolean(busy)} onChange={(e) => run("assign", () => supabase.rpc("zella_assign_lead", { p_customer_id: id, p_user_id: e.target.value || null }), e.target.value ? "Saved who looks after them." : "Nobody looks after them now.")}><NativeSelectOption value="">Nobody yet</NativeSelectOption>{assigneeChoices(roster.list, p.assigned_to).map((m) => <NativeSelectOption key={m.value} value={m.value}>{m.label}</NativeSelectOption>)}</NativeSelect> : <span>{p.assigned_to ? roster.nameOf[p.assigned_to] ?? "Team member" : "Nobody yet"}</span>}</div>
          </Box>
          <Box title="Family and contacts" action={<Edit to="people">{canEdit ? "Manage" : "See all"}</Edit>}>
            {people.error ? <p role="alert" className="tw:m-0 tw:text-sm">This didn't load. <Button variant="link" onClick={people.reload}>Try again</Button></p> : !kin.length ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Nobody yet. Add a parent, a partner or anyone who may decide for them.</p>
              : <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">{kin.map((r) => <li key={r.id}>{r.person?.id ? <a href={personHref(base, r.person.id)} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.button > 0) return; e.preventDefault(); onOpen(r.person.id); }} className="tw:font-semibold tw:text-foreground">{r.person.name || "No name yet"}</a> : <span className="tw:font-semibold">{r.person?.name || "No name yet"}</span>}, {(KIND_LABEL[r.kind] ?? humanize(r.kind)).toLowerCase()}</li>)}</ul>}
          </Box>
        </div>
      </div>
      {panel === "edit" && <EditClient person={p} onClose={() => setPanel("")} onSaved={() => { setPanel(""); onNotice("Details saved."); refresh(); }} />}
      {panel === "people" && <PeoplePanel person={p} workspace={workspace} onNotice={onNotice} onClose={() => { setPanel(""); people.reload(); }} />}
      {panel === "privacy" && <PrivacyPanel person={p} workspace={workspace} onNotice={onNotice} onChanged={refresh} onClose={() => setPanel("")} />}
      {panel === "lead" && <LeadPanel person={p} workspace={workspace} onNotice={onNotice} onChanged={refresh} onClose={() => setPanel("")} />}
      {panel === "merge" && <MergeClient person={p} workspace={workspace} noun={one.toLowerCase()} onClose={() => setPanel("")} onSaved={() => { setPanel(""); onNotice("Merged. Everything is on this page now."); refresh(); }} />}
    </div>
  );
}
