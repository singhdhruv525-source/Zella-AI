// Mock-up only (/dev/mockups/create-team): Create a business, the team step, in the industry's own word. Built from
// the owner's shadcn UI Kit (shadcnuikit.com):
//   the list        List 16 (blocks/dashboard-ui/list): Card with CardAction, Item rows, Avatar, a per person menu
//   nothing yet     Empty State 12 (blocks/dashboard-ui/empty-state): Empty with skeleton rows and one action
//   add or edit     Form Layout 4 (blocks/dashboard-ui/form-layouts, its staff profile card) in a Sheet: an initials
//                   preview, Field rows, InputGroup with a phone and a mail icon, FieldError, FieldDescription
//   remove          AlertDialog; refused and couldn't load: Alert; saving: Spinner; saved: the kit's saved note
// Static example data with fake 555 01xx numbers. The built step keeps the real save (zella_setup_save_team through
// owner-provision-business). The switch at the top shows every state; it is not part of the screen.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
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
import { Spinner } from "@/components/ui/spinner";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

// the industry's own word, as production's industry_configurations.terminology has it (read only, 15 Dec 2026)
const INDUSTRIES = {
  salon: { name: "Beauty & Salon", one: "Stylist", many: "Stylists", badge: ["success", "Recommended"],
    people: [["Maria Lopez", "Senior stylist", "5125550142", "maria@example.com", "saved"],
      ["Jordan Lee", "Colorist", "", "jordan@example.com", "saved"],
      ["Sam Patel", "", "5125550147", "", "new"]] },
  hvac: { name: "HVAC", one: "HVAC Technician", many: "HVAC Technicians", badge: ["success", "Recommended"],
    people: [["Chris Walker", "Lead technician", "7135550118", "chris@example.com", "saved"],
      ["Dana Brooks", "Installer", "7135550121", "", "changed"]] },
  legal: { name: "Legal", one: "Attorney", many: "Attorneys", badge: ["neutral", "Optional"],
    people: [["Alex Morgan", "Partner", "", "alex@example.com", "saved"]] },
};
const STATES = [["list", "With people"], ["empty", "Empty"], ["loading", "Loading"], ["error", "Couldn't load"],
  ["saving", "Saving"], ["saved", "Saved"], ["refused", "Refused"], ["add", "Add"], ["edit", "Edit"], ["remove", "Remove"],
  ["full", "50 reached"]];
const CANADA = "Enter a US phone number with its area code. This one is in Canada.";

// the industry's word inside a sentence: lower case, except words written all in capitals (HVAC)
const lower = (w) => w.split(" ").map((x) => (x.length > 1 && x === x.toUpperCase() ? x : x.toLowerCase())).join(" ");
const phoneText = (d) => (d ? `(${d.slice(0, 3)}) ${d.slice(3, 6)} ${d.slice(6)}` : "");
const initials = (name) => name.split(/\s+/).filter(Boolean).map((w) => w[0]).slice(0, 2).join("").toUpperCase() || "?";

// the mock-up's own switch (not part of the screen): buttons that wrap on a phone
function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, v]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} aria-pressed={value === k} onClick={() => onChange(k)}>{v}</Button>)}
    </div>
  );
}

function PersonMenu({ name, onEdit, onRemove }) {
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button variant="ghost" size="icon" aria-label={`Actions for ${name}`}><Icon name="more_horiz" /></Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="tw:w-48">
        <DropdownMenuLabel className="tw:truncate">{name}</DropdownMenuLabel>
        <DropdownMenuItem onSelect={onEdit}><Icon name="edit" size="sm" />Edit details</DropdownMenuItem>
        <DropdownMenuSeparator />
        <DropdownMenuItem variant="destructive" onSelect={onRemove}><Icon name="person_remove" size="sm" />Remove from the list</DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

function People({ people, word, refused, go }) {
  return (
    <ItemGroup aria-label={word.many} className="tw:gap-0">
      {people.map(([name, role, phone, email, state], i) => {
        const problem = refused && i === people.length - 1 ? CANADA : "";
        return (
          <Item key={name} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
            <ItemMedia>
              <Avatar className="tw:size-10"><AvatarFallback className="tw:bg-[var(--zella-subtle)] tw:text-sm tw:font-semibold">{initials(name)}</AvatarFallback></Avatar>
            </ItemMedia>
            <ItemContent className="tw:min-w-0">
              <ItemTitle className="tw:flex-wrap">
                {name}
                {problem ? <StatusBadge tone="danger">Needs attention</StatusBadge>
                  : state === "new" ? <StatusBadge tone="info">New, not saved yet</StatusBadge>
                  : state === "changed" ? <StatusBadge tone="info">Changed, not saved yet</StatusBadge> : null}
              </ItemTitle>
              <ItemDescription className="tw:flex tw:flex-wrap tw:gap-x-1">
                {[role || word.one, phoneText(phone), email].filter(Boolean).map((t, n) => <span key={t} className="tw:whitespace-nowrap">{n ? `· ${t}` : t}</span>)}
              </ItemDescription>
              {problem && <p className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
            </ItemContent>
            <ItemActions><PersonMenu name={name} onEdit={() => go("edit", [name, role, phone, email])} onRemove={() => go("remove", [name, role, phone, email])} /></ItemActions>
          </Item>
        );
      })}
    </ItemGroup>
  );
}

function Loading({ many }) {
  return (
    <div aria-busy="true" aria-label={`Loading ${many}`}>
      {[0, 1, 2].map((i) => (
        <div key={i} className="tw:flex tw:items-center tw:gap-3 tw:border-b tw:border-border tw:py-3 tw:last:border-b-0">
          <Skeleton className="tw:size-10 tw:rounded-full" />
          <div className="tw:flex tw:flex-1 tw:flex-col tw:gap-2"><Skeleton className="tw:h-4 tw:w-40" /><Skeleton className="tw:h-3 tw:w-64 tw:max-w-full" /></div>
        </div>
      ))}
    </div>
  );
}

function NothingYet({ word, go }) {
  return (
    <Empty className="tw:border tw:border-dashed tw:border-border">
      <EmptyMedia className="tw:mb-2 tw:w-full tw:max-w-72 tw:flex-col tw:gap-3" aria-hidden="true">
        {[0, 1].map((row) => (
          <Card key={row} className="tw:w-full tw:flex-row tw:items-center tw:gap-3 tw:px-4 tw:py-3">
            <Avatar className="tw:size-8"><AvatarFallback className="tw:bg-[var(--zella-subtle)]"><Icon name="person" size="sm" /></AvatarFallback></Avatar>
            <div className="tw:flex tw:flex-1 tw:flex-col tw:gap-1.5"><Skeleton className="tw:h-2 tw:w-full tw:rounded-full" /><Skeleton className="tw:h-2 tw:w-2/3 tw:rounded-full" /></div>
          </Card>
        ))}
      </EmptyMedia>
      <EmptyHeader className="tw:max-w-md">
        <EmptyTitle className="tw:font-semibold">No {lower(word.many)} added yet</EmptyTitle>
        <EmptyDescription>Add the people callers can book with. You can skip this step: bookings then follow the business's opening hours.</EmptyDescription>
      </EmptyHeader>
      <EmptyContent><Button variant="outline" onClick={() => go("add")}><Icon name="person_add" size="sm" />Add {lower(word.one)}</Button></EmptyContent>
    </Empty>
  );
}

function CouldNotLoad({ many }) {
  return (
    <Alert variant="destructive" className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
      <Icon name="error" />
      <AlertTitle>We couldn't load the {many}</AlertTitle>
      <AlertDescription>
        <p className="tw:m-0">Nothing was changed. Check the connection and try again.</p>
        <Button variant="outline" className="tw:mt-2">Try again</Button>
      </AlertDescription>
    </Alert>
  );
}

// Form Layout 4's staff profile card, in a Sheet: the initials preview follows the name as it is typed
function PersonSheet({ mode, person, word, onClose }) {
  const one = lower(word.one);
  const editing = mode === "edit";
  // the person picked in the list (Jordan Lee when the switch at the top opens it)
  const [p0, p1, p2, p3] = person ?? ["Jordan Lee", "Colorist", "", "jordan@example.com"];
  const [name, setName] = useState(editing ? p0 : "Sam Patel");
  return (
    <Sheet open={mode === "add" || mode === "edit"} onOpenChange={(open) => { if (!open) onClose(); }}>
      <SheetContent side="right" className="tw:w-full tw:sm:max-w-md">
        <SheetHeader>
          <SheetTitle>{editing ? `Edit ${name || one}` : `Add ${one}`}</SheetTitle>
          <SheetDescription>They work the business's opening hours until their own hours are set in the CRM.</SheetDescription>
        </SheetHeader>
        <FieldGroup className="tw:px-4">
          <Field orientation="horizontal" className="tw:items-center">
            <Avatar className="tw:size-12"><AvatarFallback className="tw:bg-[var(--zella-subtle)] tw:font-semibold">{initials(name)}</AvatarFallback></Avatar>
            <div className="tw:min-w-0">
              <p className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">{name || `New ${one}`}</p>
              <FieldDescription>Shown in the CRM and to the AI receptionist.</FieldDescription>
            </div>
          </Field>
          <FieldSeparator />
          <Field>
            <FieldLabel htmlFor="tm-name">Name</FieldLabel>
            <Input id="tm-name" value={name} maxLength={120} onChange={(e) => setName(e.target.value)} />
            <FieldDescription>Required.</FieldDescription>
          </Field>
          <Field>
            <FieldLabel htmlFor="tm-role">Role</FieldLabel>
            <Input id="tm-role" maxLength={80} defaultValue={editing ? p1 : ""} placeholder={word.one} />
            <FieldDescription>Optional. Left empty, the CRM shows {word.one}.</FieldDescription>
          </Field>
          <Field data-invalid={!editing}>
            <FieldLabel htmlFor="tm-phone">Mobile phone</FieldLabel>
            <InputGroup>
              <InputGroupAddon><Icon name="call" size="sm" /></InputGroupAddon>
              <InputGroupInput id="tm-phone" inputMode="tel" aria-invalid={!editing} aria-describedby="tm-phone-msg" defaultValue={editing ? phoneText(p2) : "(416) 555 0199"} placeholder="(512) 555 0100" />
            </InputGroup>
            {editing ? <FieldDescription id="tm-phone-msg">Optional. A US number.</FieldDescription> : <FieldError id="tm-phone-msg">{CANADA}</FieldError>}
          </Field>
          <Field>
            <FieldLabel htmlFor="tm-email">Email</FieldLabel>
            <InputGroup>
              <InputGroupAddon><Icon name="mail" size="sm" /></InputGroupAddon>
              <InputGroupInput id="tm-email" type="email" defaultValue={editing ? p3 : ""} placeholder="name@business.com" />
            </InputGroup>
            <FieldDescription>Optional.</FieldDescription>
          </Field>
        </FieldGroup>
        <SheetFooter className="tw:flex-row tw:justify-end tw:gap-2">
          <Button variant="outline" onClick={onClose}>Cancel</Button>
          <Button onClick={onClose}>{editing ? "Keep changes" : "Add to the list"}</Button>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  );
}

function RemoveDialog({ open, name, onClose }) {
  return (
    <AlertDialog open={open} onOpenChange={(o) => { if (!o) onClose(); }}>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>Remove {name}?</AlertDialogTitle>
          <AlertDialogDescription>When you save, {name} is switched off and can't be booked. Past bookings keep the name. Nothing is deleted, and you can add {name} again later.</AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>Keep</AlertDialogCancel>
          <AlertDialogAction variant="destructive">Remove</AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}

export function KitTeamStep() {
  const [industry, setIndustry] = useState("salon");
  const [state, setState] = useState("list");
  // the row whose menu opened the sheet or the dialog: [name, role, phone, email]
  const [picked, setPicked] = useState(null);
  const pick = (mode, person = null) => { setPicked(person); setState(mode); };
  const word = INDUSTRIES[industry];
  const many = lower(word.many);
  const noList = ["empty", "loading", "error"].includes(state);
  const busy = state === "saving";
  const people = state === "full"
    ? Array.from({ length: 50 }, (_, i) => { const p = word.people[i % word.people.length]; return [`${p[0]} ${i + 1}`, p[1], p[2], p[3], "saved"]; })
    : state === "saved" ? word.people.map((p) => [...p.slice(0, 4), "saved"])
    : state === "refused" ? word.people.map((p, i) => (i === word.people.length - 1 ? [p[0], p[1], "4165550199", p[3], p[4]] : p))
    : word.people;
  const unsaved = ["list", "add", "edit", "remove"].includes(state) && people.some((p) => p[4] !== "saved");
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-xs tw:text-muted-foreground">Mockup controls (not part of the screen)</span>
        <Switcher value={industry} onChange={setIndustry} options={Object.entries(INDUSTRIES).map(([k, v]) => [k, v.name])} label="Industry" />
        <Switcher value={state} onChange={setState} options={STATES} label="State" />
      </div>

      <div>
        <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Create a business · AI receptionist</p>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">{word.many}</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">Who callers can book with. The AI receptionist offers their free times.</p>
      </div>

      {state === "refused" && (
        <Alert variant="destructive" role="alert" className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
          <Icon name="error" />
          <AlertTitle>Nothing was saved</AlertTitle>
          <AlertDescription>One {lower(word.one)} needs a fix, marked below. Fix it and save again.</AlertDescription>
        </Alert>
      )}

      <Card>
        <CardHeader>
          <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{word.many}</h2><StatusBadge tone={word.badge[0]}>{word.badge[1]}</StatusBadge></CardTitle>
          <CardDescription>Each person works the opening hours until their own hours are set in the CRM.</CardDescription>
          {!noList && <CardAction><Button variant="outline" disabled={busy || state === "full"} onClick={() => setState("add")}><Icon name="person_add" size="sm" />Add {lower(word.one)}</Button></CardAction>}
        </CardHeader>
        <CardContent>
          {state === "loading" ? <Loading many={many} />
            : state === "error" ? <CouldNotLoad many={many} />
            : state === "empty" ? <NothingYet word={word} go={setState} />
            : <People people={people} word={word} refused={state === "refused"} go={pick} />}
        </CardContent>
        {!noList && (
          <CardFooter className="tw:flex tw:flex-col tw:items-start tw:gap-1 tw:border-t tw:border-border tw:text-sm tw:text-muted-foreground">
            <span>{people.length} of 50 {many}</span>
            {state === "full" && <span role="status" className="tw:text-foreground">The list is full at 50. Remove someone before adding another.</span>}
            <span>Removing someone switches them off when you save. Past bookings keep their name.</span>
          </CardFooter>
        )}
      </Card>

      <div className="tw:sticky tw:bottom-0 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:bg-[var(--zella-bg)] tw:py-3">
        <p role="status" className="tw:m-0 tw:flex tw:items-center tw:gap-1.5 tw:text-[13px] tw:text-muted-foreground">
          {state === "saved" && <span className="tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" /></span>}
          {state === "saving" ? "Saving the list" : state === "saved" ? `Saved just now. ${people.length} ${many} on the team.` : state === "refused" ? "Not saved" : unsaved ? "Changes not saved yet" : ""}
        </p>
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" disabled={busy}>Back</Button>
          <Button disabled={busy || state === "loading" || state === "error"}>
            {busy && <Spinner label="Saving" />}{busy ? "Saving" : state === "empty" ? "Skip for now" : "Save and continue"}
          </Button>
        </div>
      </div>

      <PersonSheet key={state} mode={state} person={picked} word={word} onClose={() => setState("list")} />
      <RemoveDialog open={state === "remove"} name={picked?.[0] ?? "Jordan Lee"} onClose={() => setState("list")} />
    </div>
  );
}
