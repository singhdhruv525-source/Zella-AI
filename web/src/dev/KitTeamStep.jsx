// Mock-up only (/dev/mockups/create-team): Create a business, step 6 (the team, in the industry's own word), laid out
// from the owner's shadcn UI Kit "List 16" team member list (blocks/dashboard-ui/list) with a Sheet to add or edit one
// person and a Dialog to remove one. Static example data with fake 555 01xx numbers; the built step keeps the real
// save (zella_setup_save_team through owner-provision-business). Every state is shown with the switch at the top.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { FormField } from "@/components/zv/FormField.jsx";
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
  ["saving", "Saving"], ["saved", "Saved"], ["refused", "Refused"], ["sheet", "Add or edit"], ["remove", "Remove"], ["full", "50 reached"]];

const phoneText = (d) => (d ? `(${d.slice(0, 3)}) ${d.slice(3, 6)} ${d.slice(6)}` : "");
const initials = (name) => name.split(/\s+/).map((w) => w[0]).slice(0, 2).join("").toUpperCase();

function Person({ p, word, problem }) {
  const [name, role, phone, email, state] = p;
  const detail = [role || word, phoneText(phone), email].filter(Boolean).join(" · ");
  return (
    <li className="tw:flex tw:items-center tw:gap-3 tw:border-b tw:border-border tw:py-3 tw:last:border-b-0">
      <span aria-hidden="true" className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-sm tw:font-semibold tw:text-foreground">{initials(name)}</span>
      <div className="tw:min-w-0 tw:flex-1">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <span className="tw:text-sm tw:font-semibold tw:text-foreground">{name}</span>
          {problem ? <StatusBadge tone="danger">Needs attention</StatusBadge>
            : state === "new" ? <StatusBadge tone="info">New, not saved yet</StatusBadge>
            : state === "changed" ? <StatusBadge tone="info">Changed, not saved yet</StatusBadge> : null}
        </div>
        <p className="tw:m-0 tw:truncate tw:text-[13px] tw:text-muted-foreground">{detail}</p>
        {problem && <p className="tw:m-0 tw:text-[13px] tw:text-destructive">{problem}</p>}
      </div>
      <div className="tw:flex tw:shrink-0 tw:gap-1">
        <Button variant="ghost" size="icon" aria-label={`Edit ${name}`}><Icon name="edit" /></Button>
        <Button variant="ghost" size="icon" aria-label={`Remove ${name}`}><Icon name="person_remove" /></Button>
      </div>
    </li>
  );
}

function Rows({ people, word, refused }) {
  return (
    <ul className="tw:m-0 tw:list-none tw:p-0" aria-label={word.many}>
      {people.map((p, i) => <Person key={p[0]} p={p} word={word.one} problem={refused && i === people.length - 1 ? "Enter a US phone number with its area code. This one is in Canada." : ""} />)}
    </ul>
  );
}

function Body({ state, word }) {
  const many = word.many.toLowerCase();
  if (state === "loading") {
    return <div aria-busy="true" aria-label={`Loading ${many}`}>{[0, 1, 2].map((i) => (
      <div key={i} className="tw:flex tw:items-center tw:gap-3 tw:border-b tw:border-border tw:py-3 tw:last:border-b-0">
        <Skeleton className="tw:size-10 tw:rounded-full" /><div className="tw:flex-1 tw:space-y-2"><Skeleton className="tw:h-4 tw:w-40" /><Skeleton className="tw:h-3 tw:w-64" /></div>
      </div>))}</div>;
  }
  if (state === "error") {
    return (
      <div role="alert" className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
        <Icon name="error" />
        <p className="tw:m-0 tw:text-sm tw:font-semibold">We couldn't load the {many}</p>
        <p className="tw:m-0 tw:max-w-sm tw:text-[13px] tw:text-muted-foreground">Nothing was changed. Check the connection and try again.</p>
        <Button variant="outline">Try again</Button>
      </div>
    );
  }
  if (state === "empty") {
    return (
      <div className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-dashed tw:border-border tw:py-10 tw:text-center">
        <span aria-hidden="true" className="tw:flex tw:size-10 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name="groups" /></span>
        <p className="tw:m-0 tw:text-sm tw:font-semibold">No {many} added yet</p>
        <p className="tw:m-0 tw:max-w-sm tw:text-[13px] tw:text-muted-foreground">Add the people callers can book with. You can skip this: bookings then follow the business's opening hours.</p>
        <Button variant="outline"><Icon name="person_add" />Add {word.one.toLowerCase()}</Button>
      </div>
    );
  }
  const people = state === "full" ? Array.from({ length: 6 }, (_, i) => word.people[i % word.people.length]).map((p, i) => [`${p[0]} ${i + 1}`, ...p.slice(1, 4), "saved"]) : word.people;
  const shown = state === "saved" ? people.map((p) => [...p.slice(0, 4), "saved"])
    : state === "refused" ? people.map((p, i) => (i === people.length - 1 ? [p[0], p[1], "4165550199", p[3], p[4]] : p)) : people;
  return <Rows people={shown} word={word} refused={state === "refused"} />;
}

function PersonSheet({ open, word, onOpenChange }) {
  const one = word.one.toLowerCase();
  return (
    <Sheet open={open} onOpenChange={onOpenChange}>
      <SheetContent side="right" className="tw:w-full tw:sm:max-w-md">
        <SheetHeader>
          <SheetTitle>Add {one}</SheetTitle>
          <SheetDescription>They work the business's opening hours until their own hours are set in the CRM.</SheetDescription>
        </SheetHeader>
        <div className="tw:flex tw:flex-col tw:gap-4 tw:px-4">
          <FormField id="tm-name" label="Name" hint="Required. Up to 120 characters."><Input defaultValue="Sam Patel" /></FormField>
          <FormField id="tm-role" label="Role" hint={`Optional. Shown in the CRM, for example ${word.one}.`}><Input placeholder={word.one} /></FormField>
          <FormField id="tm-phone" label="Mobile phone" hint="Optional. A US number." error="Enter a US phone number with its area code. This one is in Canada."><Input inputMode="tel" defaultValue="(416) 555 0199" /></FormField>
          <FormField id="tm-email" label="Email" hint="Optional."><Input type="email" placeholder="name@business.com" /></FormField>
        </div>
        <SheetFooter className="tw:flex-row tw:justify-end tw:gap-2">
          <Button variant="outline" onClick={() => onOpenChange(false)}>Cancel</Button>
          <Button onClick={() => onOpenChange(false)}>Add to the list</Button>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  );
}

function RemoveDialog({ open, onOpenChange }) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Remove Jordan Lee?</DialogTitle>
          <DialogDescription>When you save, Jordan Lee is switched off and can't be booked. Past bookings keep the name. Nothing is deleted, and you can add Jordan Lee again later.</DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="outline" onClick={() => onOpenChange(false)}>Keep</Button>
          <Button variant="destructive" onClick={() => onOpenChange(false)}>Remove</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

export function KitTeamStep() {
  const [industry, setIndustry] = useState("salon");
  const [state, setState] = useState("list");
  const word = INDUSTRIES[industry];
  const count = state === "full" ? 50 : ["empty", "loading", "error"].includes(state) ? null : word.people.length;
  const busy = state === "saving";
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-xs tw:text-muted-foreground">Mock-up controls (not part of the screen)</span>
        <Tabs value={industry} onValueChange={setIndustry}><TabsList>{Object.entries(INDUSTRIES).map(([k, v]) => <TabsTrigger key={k} value={k}>{v.name}</TabsTrigger>)}</TabsList></Tabs>
        <Tabs value={state} onValueChange={setState}><TabsList className="tw:h-auto tw:flex-wrap">{STATES.map(([k, v]) => <TabsTrigger key={k} value={k}>{v}</TabsTrigger>)}</TabsList></Tabs>
      </div>

      <div>
        <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Create a business · AI receptionist</p>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">{word.many}</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">Who callers can book with. The AI receptionist offers their free times.</p>
      </div>

      {state === "refused" && (
        <div role="alert" className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:p-3 tw:text-sm tw:text-[var(--zella-danger)]">
          <strong>Nothing was saved.</strong> One {word.one.toLowerCase()} needs a fix, marked below. Fix it and save again.
        </div>
      )}

      <Card>
        <CardHeader>
          <CardTitle className="tw:flex tw:items-center tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{word.many}</h2><StatusBadge tone={word.badge[0]}>{word.badge[1]}</StatusBadge></CardTitle>
          <CardDescription>Each person works the opening hours until their own hours are set in the CRM.</CardDescription>
          {!["empty", "loading", "error"].includes(state) && (
            <CardAction><Button variant="outline" disabled={busy || state === "full"}><Icon name="person_add" />Add {word.one.toLowerCase()}</Button></CardAction>
          )}
        </CardHeader>
        <CardContent><Body state={state} word={word} /></CardContent>
        {count !== null && (
          <CardFooter className="tw:flex tw:flex-col tw:items-start tw:gap-1 tw:text-[13px] tw:text-muted-foreground">
            <span>{count} of 50 {word.many.toLowerCase()}</span>
            {state === "full" && <span role="status" className="tw:text-foreground">The list is full at 50. Remove someone before adding another.</span>}
            <span>Removing someone switches them off when you save. Past bookings keep their name.</span>
          </CardFooter>
        )}
      </Card>

      <div className="tw:sticky tw:bottom-0 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:bg-[var(--zella-bg)] tw:py-3">
        <span role="status" className="tw:text-[13px] tw:text-muted-foreground">
          {state === "saving" ? "Saving…" : state === "saved" ? `Saved just now. ${word.people.length} ${word.many.toLowerCase()} on the team.` : state === "refused" ? "Not saved" : ["list"].includes(state) && word.people.some((p) => p[4] !== "saved") ? "Changes not saved yet" : ""}
        </span>
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" disabled={busy}>Back</Button>
          <Button disabled={busy || ["loading", "error"].includes(state)}>{busy ? "Saving…" : state === "empty" ? "Skip for now" : "Save and continue"}</Button>
        </div>
      </div>

      <PersonSheet open={state === "sheet"} word={word} onOpenChange={() => setState("list")} />
      <RemoveDialog open={state === "remove"} onOpenChange={() => setState("list")} />
    </div>
  );
}
