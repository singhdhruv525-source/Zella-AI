// Create a business, the team step (owner approved mock-up create-team, 15 Dec 2026: "yes build the team step"; D-308).
// Built from the owner's shadcn UI Kit, as the mock-up: List 16 (Card with CardAction, Item rows, Avatar, a per person
// menu), Empty State 12, Form Layout 4's staff card in a Sheet (Field rows, InputGroup with a phone and a mail icon),
// AlertDialog to remove a person. The industry's own word for its people (Stylists, HVAC Technicians, Attorneys).
// Nothing is saved here: the wizard's Save and continue sends the list to zella_setup_save_team (through
// owner-provision-business), which follows the staff rule in the database (sql/zella_team_save_rules.sql); a person it
// refuses comes back named (refused) and is marked on the row. The checks below give the same answer first (teamStep.js).
import { useRef, useState } from "react";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter,
  AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Empty, EmptyContent, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { Field, FieldDescription, FieldError, FieldGroup, FieldLabel, FieldSeparator } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemMedia, ItemTitle } from "@/components/ui/item";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { Toggle } from "./fields";
import { REPORT_HOURS, REPORT_ROLES } from "./options";
import { newMemberKey, termFor } from "./setupData";
import { usPhoneText, usPhoneValue } from "./usPhone.js";
import { KNOWN_LIMIT, NAME_MAX, ROLE_MAX, TEAM_LIMIT, finishPerson, hasProblem, initials, personProblems, phoneShown, rowState, staffWords } from "./teamStep.js";

const EMPTY = { name: "", title: "", phone: "", email: "" };
const subtle = "tw:bg-[var(--zella-subtle)]";

function PersonMenu({ name, onEdit, onRemove, saving }) {
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button type="button" variant="ghost" size="icon" disabled={saving} aria-label={`Actions for ${name}`}><Icon name="more_horiz" /></Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="tw:w-52">
        <DropdownMenuLabel className="tw:truncate">{name}</DropdownMenuLabel>
        <DropdownMenuItem className="tw:pointer-coarse:min-h-[var(--zella-tap-min)]" onSelect={onEdit}><Icon name="edit" size="sm" />Edit details</DropdownMenuItem>
        <DropdownMenuSeparator />
        <DropdownMenuItem variant="destructive" className="tw:pointer-coarse:min-h-[var(--zella-tap-min)]" onSelect={onRemove}><Icon name="person_remove" size="sm" />Remove from the list</DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

// Empty State 12: what will appear here and how (UX-11); the step can be skipped
function NothingYet({ words, onAdd, saving }) {
  return (
    <Empty className="tw:border tw:border-dashed tw:border-border">
      <EmptyMedia className="tw:mb-2 tw:w-full tw:max-w-72 tw:flex-col tw:gap-3" aria-hidden="true">
        {[0, 1].map((row) => (
          <Card key={row} className="tw:w-full tw:flex-row tw:items-center tw:gap-3 tw:px-4 tw:py-3">
            <Avatar className="tw:size-8"><AvatarFallback className={subtle}><Icon name="person" size="sm" /></AvatarFallback></Avatar>
            <div className="tw:flex tw:flex-1 tw:flex-col tw:gap-1.5"><Skeleton className="tw:h-2 tw:w-full tw:rounded-full tw:motion-reduce:animate-none" /><Skeleton className="tw:h-2 tw:w-2/3 tw:rounded-full tw:motion-reduce:animate-none" /></div>
          </Card>
        ))}
      </EmptyMedia>
      <EmptyHeader className="tw:max-w-md">
        <EmptyTitle className="tw:font-semibold">No {words.manyLower} added yet</EmptyTitle>
        <EmptyDescription>Add the people callers can book with. You can skip this step: bookings then follow the business's opening hours.</EmptyDescription>
      </EmptyHeader>
      <EmptyContent><Button type="button" variant="outline" disabled={saving} onClick={onAdd}><Icon name="person_add" size="sm" />Add {words.oneLower}</Button></EmptyContent>
    </Empty>
  );
}

// Form Layout 4's staff card in a Sheet: one person's details. was: that person as last saved (null when new); a detail
// saved before the rule is kept while it isn't changed (teamStep.js personProblems, finishPerson).
function PersonSheet({ open, person, adding, was, words, saving, onDone, onClose }) {
  const kept = was?.phone ?? "";
  const [draft, setDraft] = useState(person);
  const [phoneText, setPhoneText] = useState(() => usPhoneText(person.phone));
  const [tried, setTried] = useState(false);
  const [left, setLeft] = useState({});
  const nameRef = useRef(null);
  const problems = personProblems(draft, was);
  const shown = (k) => (tried || left[k] ? problems[k] : "");
  const set = (patch) => setDraft((d) => ({ ...d, ...patch }));
  const blur = (k) => () => setLeft((l) => ({ ...l, [k]: true }));
  const done = (e) => {
    e.preventDefault();
    setTried(true);
    if (hasProblem(problems)) {
      const first = ["name", "title", "phone", "email"].find((k) => problems[k]);
      document.getElementById(`team-${first}`)?.focus();
      return;
    }
    if (saving) return;
    onDone(finishPerson(draft, was));
  };
  const title = adding ? `Add ${words.oneLower}` : `Edit ${person.name || words.oneLower}`;
  return (
    <Sheet open={open} onOpenChange={(o) => { if (!o) onClose(); }}>
      <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-md" onOpenAutoFocus={(e) => { e.preventDefault(); nameRef.current?.focus(); }}>
        <form onSubmit={done} noValidate className="tw:flex tw:min-h-full tw:flex-col">
          <SheetHeader>
            <SheetTitle className="tw:min-w-0 tw:break-words tw:[overflow-wrap:anywhere]">{title}</SheetTitle>
            <SheetDescription>They work the business's opening hours until their own hours are set in the CRM.</SheetDescription>
          </SheetHeader>
          <FieldGroup className="tw:px-4">
            <Field orientation="horizontal" className="tw:items-center">
              <Avatar className="tw:size-12"><AvatarFallback className={`${subtle} tw:font-semibold`}>{initials(draft.name)}</AvatarFallback></Avatar>
              <div className="tw:min-w-0">
                <p className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">{draft.name.trim() || `New ${words.oneLower}`}</p>
                <FieldDescription>Shown in the CRM and to the AI receptionist.</FieldDescription>
              </div>
            </Field>
            <FieldSeparator />
            <Field data-invalid={Boolean(shown("name")) || undefined}>
              <FieldLabel htmlFor="team-name">Name</FieldLabel>
              <Input id="team-name" disabled={saving} ref={nameRef} value={draft.name} autoComplete="off" aria-invalid={Boolean(shown("name"))}
                aria-describedby="team-name-msg" onChange={(e) => set({ name: e.target.value })} onBlur={blur("name")} />
              {shown("name") ? <FieldError id="team-name-msg">{shown("name")}</FieldError> : <FieldDescription id="team-name-msg">Required. Up to {NAME_MAX} characters.</FieldDescription>}
            </Field>
            <Field data-invalid={Boolean(shown("title")) || undefined}>
              <FieldLabel htmlFor="team-title">Role</FieldLabel>
              <Input id="team-title" disabled={saving} value={draft.title} placeholder={words.one} autoComplete="off" aria-invalid={Boolean(shown("title"))}
                aria-describedby="team-title-msg" onChange={(e) => set({ title: e.target.value })} onBlur={blur("title")} />
              {shown("title") ? <FieldError id="team-title-msg">{shown("title")}</FieldError> : <FieldDescription id="team-title-msg">Optional. Up to {ROLE_MAX} characters. Left empty, the CRM shows {words.one}.</FieldDescription>}
            </Field>
            <Field data-invalid={Boolean(shown("phone")) || undefined}>
              <FieldLabel htmlFor="team-phone">Mobile phone</FieldLabel>
              <InputGroup>
                <InputGroupAddon><Icon name="call" size="sm" /></InputGroupAddon>
                <InputGroupInput id="team-phone" disabled={saving} type="tel" inputMode="tel" autoComplete="off" value={phoneText} placeholder="(512) 555 0100"
                  aria-invalid={Boolean(shown("phone"))} aria-describedby="team-phone-msg"
                  onChange={(e) => { setPhoneText(e.target.value); set({ phone: usPhoneValue(e.target.value, kept) }); }} onBlur={blur("phone")} />
              </InputGroup>
              {shown("phone") ? <FieldError id="team-phone-msg">{shown("phone")}</FieldError> : <FieldDescription id="team-phone-msg">Optional. A US number.</FieldDescription>}
            </Field>
            <Field data-invalid={Boolean(shown("email")) || undefined}>
              <FieldLabel htmlFor="team-email">Email</FieldLabel>
              <InputGroup>
                <InputGroupAddon><Icon name="mail" size="sm" /></InputGroupAddon>
                <InputGroupInput id="team-email" disabled={saving} type="email" autoComplete="off" value={draft.email} placeholder="name@business.com"
                  aria-invalid={Boolean(shown("email"))} aria-describedby="team-email-msg" onChange={(e) => set({ email: e.target.value })} onBlur={blur("email")} />
              </InputGroup>
              {shown("email") ? <FieldError id="team-email-msg">{shown("email")}</FieldError> : <FieldDescription id="team-email-msg">Optional.</FieldDescription>}
            </Field>
          </FieldGroup>
          <SheetFooter className="tw:mt-auto tw:flex-row tw:justify-end tw:gap-2">
            <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
            <Button type="submit" disabled={saving}>{saving ? "Saving…" : adding ? "Add to the list" : "Keep changes"}</Button>
          </SheetFooter>
        </form>
      </SheetContent>
    </Sheet>
  );
}

// value: the team on screen; saved: the team as last saved (null before a save), for the New and Changed marks;
// refused: { member, message } from the last save's answer, the person the database refused (cleared on any change);
// more: the business has more active members than the setup read loads (KNOWN_LIMIT), so the list is only part of it;
// saving: the wizard is saving this step; adding, editing and removing wait until it finishes (as the Locations step), so
// the reload after the save never replaces an edit made meanwhile
export function TeamStep({ value, onChange, config, terminology, saved, more = false, refused, saving = false }) {
  const words = staffWords(termFor(terminology, "staff"), termFor(terminology, "staff_plural"));
  const [editing, setEditing] = useState(null);   // { at: index or -1 for a new person, person, was, n: a fresh form each time }
  const opened = useRef(0);
  const [removing, setRemoving] = useState(null); // index
  const full = value.length >= TEAM_LIMIT;
  const add = () => { if (!full && !saving) setEditing({ at: -1, person: { ...EMPTY }, was: null, n: ++opened.current }); };
  const edit = (i) => {
    if (saving) return;
    const p = value[i];
    const was = (saved ?? []).find((m) => p.id && m.id === p.id) ?? null;
    setEditing({ at: i, person: { name: p.name ?? "", title: p.title ?? "", phone: p.phone ?? "", email: p.email ?? "" }, was, n: ++opened.current });
  };
  const done = (person) => {
    if (editing.at < 0) onChange([...value, { id: "", key: newMemberKey(), ...person }]);
    else onChange(value.map((m, i) => (i === editing.at ? { ...m, ...person } : m)));
    setEditing(null);
  };
  const removed = removing === null ? null : value[removing];
  const recommended = config?.team === "recommended";
  return (
    <>
      <Card>
        <CardHeader>
          <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
            <h3 className="tw:m-0 tw:text-base tw:font-semibold">{words.many}</h3>
            <StatusBadge tone={recommended ? "success" : "neutral"}>{recommended ? "Recommended" : "Optional"}</StatusBadge>
          </CardTitle>
          <CardDescription>{config?.teamHint || "Each person works the opening hours until their own hours are set in the CRM."}</CardDescription>
          {value.length > 0 && (
            <CardAction>
              <Button type="button" variant="outline" disabled={full || saving} onClick={add}><Icon name="person_add" size="sm" />Add {words.oneLower}</Button>
            </CardAction>
          )}
        </CardHeader>
        <CardContent>
          {value.length === 0 ? <NothingYet words={words} onAdd={add} saving={saving} /> : (
            <ItemGroup aria-label={words.many} className="tw:gap-0">
              {value.map((p, i) => {
                const state = rowState(p, saved);
                const problem = refused && refused.member === i ? refused.message : "";
                const name = p.name?.trim() || `Unnamed ${words.oneLower}`;
                const details = [p.title?.trim() || words.one, phoneShown(p.phone), p.email?.trim()].filter(Boolean);
                return (
                  <Item key={p.id || p.key || i} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
                    <ItemMedia>
                      <Avatar className="tw:size-10"><AvatarFallback className={`${subtle} tw:text-sm tw:font-semibold`}>{initials(p.name)}</AvatarFallback></Avatar>
                    </ItemMedia>
                    <ItemContent className="tw:min-w-0">
                      <ItemTitle className="tw:flex-wrap">
                        {name}
                        {problem ? <StatusBadge tone="danger">Needs attention</StatusBadge>
                          : state === "new" ? <StatusBadge tone="info">New, not saved yet</StatusBadge>
                          : state === "changed" ? <StatusBadge tone="info">Changed, not saved yet</StatusBadge> : null}
                      </ItemTitle>
                      {/* commas between the details, as the CRM's team page (no middle dots: house style); each detail kept whole */}
                      <ItemDescription className="tw:flex tw:flex-wrap tw:gap-x-1">
                        {details.map((t, n) => <span key={`${n}-${t}`} className="tw:whitespace-nowrap">{n < details.length - 1 ? `${t},` : t}</span>)}
                      </ItemDescription>
                      {problem && <p className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
                    </ItemContent>
                    <ItemActions><PersonMenu name={name} onEdit={() => edit(i)} onRemove={() => setRemoving(i)} saving={saving} /></ItemActions>
                  </Item>
                );
              })}
            </ItemGroup>
          )}
        </CardContent>
        {value.length > 0 && (
          <CardFooter className="tw:flex tw:flex-col tw:items-start tw:gap-1 tw:border-t tw:border-border tw:text-sm tw:text-muted-foreground">
            <span>{value.length} of {TEAM_LIMIT} {words.manyLower}</span>
            {more && <span role="status" className="tw:text-foreground">
              {`This business has more than ${KNOWN_LIMIT} active ${words.manyLower}. This list shows the first ${KNOWN_LIMIT}, so manage the team in the CRM.`}
            </span>}
            {full && <span role="status" className="tw:text-foreground">
              {value.length > TEAM_LIMIT ? `The list is over ${TEAM_LIMIT}. Remove people to save it.` : `The list is full at ${TEAM_LIMIT}. Remove someone before adding another.`}
            </span>}
            <span>Removing someone switches them off when you save. Past bookings keep their name.</span>
          </CardFooter>
        )}
      </Card>

      {editing && <PersonSheet key={editing.n} open person={editing.person} adding={editing.at < 0} was={editing.was} words={words} saving={saving}
        onDone={done} onClose={() => setEditing(null)} />}

      <AlertDialog open={removed !== null} onOpenChange={(o) => { if (!o) setRemoving(null); }}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Remove {removed?.name?.trim() || `this ${words.oneLower}`}?</AlertDialogTitle>
            <AlertDialogDescription>
              {removed?.id
                ? `When you save, ${removed.name.trim()} is switched off and can't be booked. Past bookings keep the name. Nothing is deleted, and you can add them again later.`
                : "They aren't saved yet, so they are only taken off this list."}
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Keep</AlertDialogCancel>
            <AlertDialogAction variant="destructive" disabled={saving} onClick={() => { if (saving) return; onChange(value.filter((_, n) => n !== removing)); setRemoving(null); }}>Remove</AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </>
  );
}

// ---------------------------------------------------------------------------
// Automations (on/off, then optional fine-tuning) and CRM setup (optional)
// ---------------------------------------------------------------------------

export function DailyReportStep({ value, onChange, timezone, showErrors }) {
  const set = (patch) => onChange({ ...value, ...patch });
  const needsHour = value.enabled && value.hour === "";
  return (
    <div className="wiz-automation-list">
     <div className={`wiz-automation ${value.enabled ? "on" : ""}`}>
      <div className="wiz-module-top">
        <div>
          <strong>Daily report</strong>
          <p>A summary of calls, bookings and follow ups, sent in the CRM once a day at the time you choose.</p>
        </div>
        <Toggle checked={value.enabled} label="Daily report" onChange={(enabled) => set({ enabled })} />
      </div>
      {value.enabled && (
        <div className="wiz-automation-body">
          <label className="wiz-inline">
            Send at{" "}
            <select value={value.hour} aria-invalid={showErrors && needsHour} onChange={(e) => set({ hour: e.target.value })}>
              <option value="">Choose a time</option>
              {REPORT_HOURS.map(([h, label]) => <option key={h} value={String(h)}>{label}</option>)}
            </select>{" "}
            business time{timezone ? ` (${timezone})` : ""}, covering{" "}
            <select value={value.period} onChange={(e) => set({ period: e.target.value })}>
              <option value="yesterday">the previous day</option>
              <option value="last_24_hours">the last 24 hours</option>
            </select>
          </label>
          <div className="wiz-chip-row">
            {REPORT_ROLES.map(([role, label]) => (
              <label key={role} className={`wiz-chip ${value.roles.includes(role) ? "on" : ""}`}>
                <input type="checkbox" checked={value.roles.includes(role)}
                  onChange={(e) => set({ roles: e.target.checked ? [...value.roles, role] : value.roles.filter((r) => r !== role) })} />
                {label}
              </label>
            ))}
          </div>
        </div>
      )}
     </div>
    </div>
  );
}
