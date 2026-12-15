// Mock-up only (/dev/mockups/create-automations): Create a business, the Automations step, by the business's plan (owner,
// 15 Dec 2026: the plan step comes first, after Business). From the owner's shadcn UI
// Kit: List 3 (blocks/dashboard-ui/list, a switch list with icon tiles and a live count) for the automations, a Sheet
// with Field rows to change one automation's timing and channel, a small card for the daily report, Alert for a save the
// database refused. Example data: the automation names and the industry's own ones are production's
// (industry_automation_presets, read only, 15 Dec 2026). The switch at the top shows every state; not part of the screen.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldError, FieldGroup, FieldLabel, FieldLegend, FieldSet } from "@/components/ui/field";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemMedia, ItemTitle } from "@/components/ui/item";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

// The plan decides (owner, 15 Dec 2026: "follow the price list"; production's price list v11, read only): Essentials on
// every plan; Follow-up Plus, Win-back and recall, Membership and package included on Nova, Apex and Custom, a paid pack
// on Core; AI call-back on Apex and Custom only. Quote follow up, Waitlist offers and Team member unavailable are in no
// pack, so they are hidden until the owner adds them to the price list.
// [key, icon, name, what it does, the current choice in words, on]
const PACKS = [
  { code: "essentials", name: "Essentials", prices: { core: 0, nova: 0, apex: 0 }, rows: [
    ["reminder", "notifications_active", "Appointment reminders", "Remind customers before their appointment.", "1 day and 2 hours before, by text", true],
    ["confirm", "event_available", "Appointment confirmation", "Ask customers to confirm their appointment.", "1 day before, by text", true],
    ["noshow", "event_busy", "No show follow up", "Contact customers who miss their appointment and offer to rebook.", "15 minutes after, by text", true],
    ["after", "rate_review", "Follow up after the appointment", "Thank customers and ask for feedback.", "1 day after, by text", true],
    ["missed", "phone_missed", "Missed call recovery", "Call back callers who didn't get through, unless the call was already handled.", "After 5 minutes, up to 2 tries, then a text", true],
    ["review", "star", "Review request", "Two days after a completed visit, ask for a review. Needs a review link in Settings; nothing is sent without one.", "", false],
  ] },
  { code: "follow_up_plus", name: "Follow-up Plus", prices: { core: 19 }, rows: [
    ["rebook", "event_repeat", "Rebooking reminder", "Remind customers it is time to rebook.", "", true],
    ["aftercare", "spa", "Aftercare check in", "Thank clients and invite questions the day after a visit.", "", true],
    ["feedback", "forum", "Visit feedback request", "Ask customers how their visit went the day after.", "", false],
  ] },
  { code: "win_back_recall", name: "Win-back and recall", prices: { core: 29 }, rows: [
    ["winback", "waving_hand", "Win back quiet customers", "Message customers you haven't heard from in a while. Only those who agreed to marketing messages get one.", "After 30 days without contact, by text", true],
    ["longgap", "history", "Long gap check in", "Check in with customers who have not visited for four months.", "", true],
  ] },
  { code: "membership_package", name: "Membership and package", prices: { core: 19 }, rows: [
    ["renewal", "card_membership", "Membership renewal reminder", "Tell members before their membership renews.", "", true],
  ] },
  { code: "ai_call_back", name: "AI call-back", prices: { apex: 0 }, only: "Apex and Custom", rows: [
    ["lead", "person_add", "New lead callback", "Call new leads from Meta, the website and other sources.", "After 5 minutes, up to 2 tries, retry after 1 day", true],
  ] },
];
const PLANS = { core: ["Core", "$239 a month", 1000, null], nova: ["Nova", "$499 a month", 2500, 30], apex: ["Apex", "$1,099 a month", 6000, 90] };
const STATES = [["list", "Usual choices"], ["change", "Change one"], ["report", "Daily report on"], ["saving", "Saving"], ["saved", "Saved"], ["refused", "Refused"]];
const HOURS = Array.from({ length: 24 }, (_, h) => [h, `${h % 12 || 12}:00 ${h < 12 ? "AM" : "PM"}`]);

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, v]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} aria-pressed={value === k} onClick={() => onChange(k)}>{v}</Button>)}
    </div>
  );
}

function Row({ row, on, onChange, problem, locked }) {
  const [key, icon, name, text, choice] = row;
  return (
    <Item size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
      <ItemMedia className="tw:size-9 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></ItemMedia>
      <ItemContent className="tw:min-w-0 tw:gap-0.5">
        <ItemTitle className="tw:flex-wrap">{name}{problem && <StatusBadge tone="danger">Needs attention</StatusBadge>}</ItemTitle>
        <ItemDescription className="tw:line-clamp-none">{text}</ItemDescription>
        {on && !locked && choice && <p className="tw:m-0 tw:text-[13px] tw:text-foreground">{choice}{" "}<Button variant="link" className="tw:h-auto tw:p-0 tw:text-[13px]" onClick={() => onChange(key)}>Change</Button></p>}
        {problem && <p className="tw:m-0 tw:text-[13px] tw:text-destructive">{problem}</p>}
      </ItemContent>
      <ItemActions><Switch checked={on && !locked} disabled={locked} aria-label={name} /></ItemActions>
    </Item>
  );
}

// one pack of the price list: included in the plan, a paid pack on this plan, or not in this plan
function Pack({ pack, plan, onChange }) {
  const included = pack.prices[plan] === 0 || (pack.code !== "ai_call_back" && plan !== "core");
  const price = pack.prices[plan];
  const locked = !included;
  const tag = included ? <StatusBadge tone="success">Included in {PLANS[plan][0]}</StatusBadge>
    : price ? <StatusBadge tone="neutral">${price} a month on {PLANS[plan][0]}</StatusBadge>
    : <StatusBadge tone="neutral">{pack.only} only</StatusBadge>;
  return (
    <section className="tw:flex tw:flex-col tw:gap-1">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
        <h3 className="tw:m-0 tw:text-sm tw:font-semibold">{pack.name}</h3>{tag}
      </div>
      {locked && (price
        ? <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Not in {PLANS[plan][0]}. Add the {pack.name} pack on the Add ons step, or choose Nova or Apex, to switch these on.</p>
        : <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Not in {PLANS[plan][0]}. Choose Apex, or Custom, to switch this on.</p>)}
      <ItemGroup className="tw:gap-0">
        {pack.rows.map((r) => <Row key={r[0]} row={r} on={r[5]} locked={locked} onChange={onChange} problem="" />)}
      </ItemGroup>
    </section>
  );
}

// call recordings and transcripts: what the plan gives; switched on in the Recording policy panel (one place, D-304)
function Recordings({ plan }) {
  const [name, , , days] = PLANS[plan];
  return (
    <Item size="sm" className="tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:px-4 tw:py-3">
      <ItemMedia className="tw:size-9 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-[var(--zella-subtle)]"><Icon name="graphic_eq" /></ItemMedia>
      <ItemContent className="tw:min-w-0 tw:gap-0.5">
        <ItemTitle className="tw:flex-wrap">Call recordings and transcripts
          {days ? <StatusBadge tone="success">Included in {name}, kept {days} days</StatusBadge> : <StatusBadge tone="neutral">$19 a month on {name}</StatusBadge>}
          <StatusBadge tone="neutral">Off</StatusBadge>
        </ItemTitle>
        <ItemDescription className="tw:line-clamp-none">Recording stays off until counsel approves the wording callers hear and deletion at the voice provider is switched on. A Zella Voice owner switches it on for each business in Settings, Legal, Policy configuration.</ItemDescription>
      </ItemContent>
      <ItemActions><Button variant="outline" size="sm">Open recording policy</Button></ItemActions>
    </Item>
  );
}

// two way AI texting (owner, 15 Dec 2026): included in Apex, $19 a month on Core and Nova, set per business on Custom; off until Zella Voice
// texting is live (sms_live off, registration not approved). Contract from the two way texting session (v1, not built yet).
function TwoWayTexting({ plan, mode }) {
  const name = PLANS[plan][0];
  const included = plan === "apex";
  const regulated = mode === "regulated";
  const live = mode === "live";
  const [on, setOn] = useState(mode === "live" && included);
  const [book, setBook] = useState(true);
  const usable = included && !regulated;
  return (
    <Card>
      <CardHeader>
        <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <h2 className="tw:m-0 tw:text-base tw:font-semibold">Two way AI texting</h2>
          {included ? <StatusBadge tone="success">Included in {name}</StatusBadge> : <StatusBadge tone="neutral">$19 a month on {name}</StatusBadge>}
          {!live && <StatusBadge tone="neutral">Not live yet</StatusBadge>}
        </CardTitle>
        <CardDescription>When a customer texts back, the AI receptionist answers with the same rules it uses on calls.</CardDescription>
        <CardAction><Switch checked={on && usable} disabled={!usable} onCheckedChange={setOn} aria-label="Two way AI texting" /></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {regulated ? (
          <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Not available for this industry. Every text goes to the business's team.</p>
        ) : !included ? (
          <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Not in {name}. Add it for $19 a month on the Add ons step, or choose Apex, to switch it on.</p>
        ) : null}
        {!live && !regulated && (
          <Alert className="tw:border-border tw:bg-[var(--zella-subtle)]">
            <Icon name="schedule" /><AlertTitle>Off until Zella Voice texting is live</AlertTitle>
            <AlertDescription>Nothing is sent before then. It also waits for the texting registration and the business's own number.</AlertDescription>
          </Alert>
        )}
        {usable && on && (
          <FieldGroup className="tw:gap-4">
            <Field orientation="horizontal">
              <Checkbox id="tw-book" checked={book} onCheckedChange={(v) => setBook(v === true)} />
              <div className="tw:flex tw:flex-col tw:gap-0.5">
                <FieldLabel htmlFor="tw-book">Let the AI book, move and cancel appointments by text</FieldLabel>
                <FieldDescription>It confirms a change only after it is saved in the calendar.</FieldDescription>
              </div>
            </Field>
            <Field className="tw:max-w-[260px]">
              <FieldLabel htmlFor="tw-max">Most AI replies an hour, in one conversation</FieldLabel>
              <NativeSelect id="tw-max" defaultValue="3">{[1, 2, 3, 4, 5].map((n) => <NativeSelectOption key={n} value={n}>{n}</NativeSelectOption>)}</NativeSelect>
            </Field>
          </FieldGroup>
        )}
      </CardContent>
      <CardFooter className="tw:flex-col tw:items-start tw:gap-1 tw:border-t tw:border-border tw:text-[13px] tw:text-muted-foreground">
        <span>Always handed to the team: upset customers, complaints, sensitive topics and anything the AI isn't sure about.</span>
        <span>Replies follow the same contact hours as the business's other texts, and count toward the plan's texts.</span>
      </CardFooter>
    </Card>
  );
}

function ChangeSheet({ open, onClose }) {
  return (
    <Sheet open={open} onOpenChange={(o) => { if (!o) onClose(); }}>
      <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-md">
        <SheetHeader>
          <SheetTitle>Appointment reminders</SheetTitle>
          <SheetDescription>Remind customers before their appointment. Sent by text, or by email when the customer prefers email.</SheetDescription>
        </SheetHeader>
        <FieldGroup className="tw:px-4">
          <FieldSet>
            <FieldLegend variant="label">When</FieldLegend>
            <FieldDescription>Up to 3 times. Reminders go out between 7:00 AM and 9:00 PM, the customer's time.</FieldDescription>
            <div className="tw:grid tw:grid-cols-2 tw:gap-2">
              {[["2 days", false], ["1 day", true], ["4 hours", false], ["2 hours", true], ["1 hour", false], ["30 minutes", false]].map(([t, on]) => (
                <label key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-3 tw:text-sm">
                  <Checkbox defaultChecked={on} />{t} before
                </label>
              ))}
            </div>
          </FieldSet>
          <Field>
            <FieldLabel htmlFor="au-notify">Tell the owner by</FieldLabel>
            <NativeSelect id="au-notify" defaultValue="both"><NativeSelectOption value="both">Text and email</NativeSelectOption><NativeSelectOption value="sms">Text</NativeSelectOption><NativeSelectOption value="email">Email</NativeSelectOption></NativeSelect>
            <FieldDescription>When this automation needs a person, for example a customer replies.</FieldDescription>
          </Field>
        </FieldGroup>
        <SheetFooter className="tw:mt-auto tw:flex-row tw:justify-end tw:gap-2">
          <Button variant="outline" onClick={onClose}>Cancel</Button>
          <Button onClick={onClose}>Keep changes</Button>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  );
}

function DailyReport({ on, missingHour }) {
  return (
    <Card>
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Daily report</h2></CardTitle>
        <CardDescription>A summary of calls, bookings and follow ups, in the CRM once a day.</CardDescription>
        <CardAction><Switch checked={on} aria-label="Daily report" /></CardAction>
      </CardHeader>
      {on && (
        <CardContent>
          <FieldGroup className="tw:grid tw:gap-4 tw:md:grid-cols-2">
            <Field data-invalid={missingHour || undefined}>
              <FieldLabel htmlFor="au-hour">Sent at</FieldLabel>
              <NativeSelect id="au-hour" defaultValue={missingHour ? "" : "8"} aria-invalid={missingHour}>
                <NativeSelectOption value="">Choose a time</NativeSelectOption>
                {HOURS.map(([h, t]) => <NativeSelectOption key={h} value={String(h)}>{t}</NativeSelectOption>)}
              </NativeSelect>
              {missingHour ? <FieldError>Choose the time the daily report is sent.</FieldError> : <FieldDescription>The business's time (Central Time).</FieldDescription>}
            </Field>
            <Field>
              <FieldLabel htmlFor="au-period">Covering</FieldLabel>
              <NativeSelect id="au-period" defaultValue="yesterday"><NativeSelectOption value="yesterday">The day before</NativeSelectOption><NativeSelectOption value="last_24_hours">The last 24 hours</NativeSelectOption></NativeSelect>
            </Field>
            <FieldSet className="tw:md:col-span-2">
              <FieldLegend variant="label">Who gets it</FieldLegend>
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                {[["Owner", true], ["Admins", false], ["Managers", false]].map(([r, c]) => (
                  <label key={r} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-3 tw:text-sm"><Checkbox defaultChecked={c} />{r}</label>
                ))}
              </div>
            </FieldSet>
          </FieldGroup>
        </CardContent>
      )}
    </Card>
  );
}

export function KitAutomationsStep() {
  const [plan, setPlan] = useState("core");
  const [state, setState] = useState("list");
  const [texting, setTexting] = useState("waiting");
  const [name, fee, runs] = PLANS[plan];
  const busy = state === "saving";
  const open = PACKS.filter((p) => p.prices[plan] === 0 || (p.code !== "ai_call_back" && plan !== "core"));
  const onCount = open.reduce((n, p) => n + p.rows.filter((r) => r[5]).length, 0);
  const all = open.reduce((n, p) => n + p.rows.length, 0);
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-xs tw:text-muted-foreground">Mockup controls (not part of the screen)</span>
        <Switcher value={plan} onChange={setPlan} options={[["core", "Core"], ["nova", "Nova"], ["apex", "Apex"]]} label="Plan" />
        <Switcher value={state} onChange={setState} options={STATES} label="State" />
        <Switcher value={texting} onChange={setTexting} options={[["waiting", "Texting not live"], ["live", "Texting live"], ["regulated", "Regulated industry"]]} label="Texting" />
      </div>

      <div>
        <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Step 9 of 12</p>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">Automations</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">What Zella Voice does on its own for this business, and when, as its plan allows.</p>
      </div>

      {state === "refused" && (
        <Alert variant="destructive" role="alert" className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
          <Icon name="error" /><AlertTitle>Nothing was saved</AlertTitle>
          <AlertDescription>The daily report needs the time it is sent, marked below. Choose one and save again.</AlertDescription>
        </Alert>
      )}

      <Card>
        <CardHeader>
          <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Automations</h2><StatusBadge>{onCount} of {all} on</StatusBadge></CardTitle>
          <CardDescription>Plan: {name}, {fee}, up to {runs.toLocaleString("en-US")} automation runs a month. The usual ones for Beauty & Salon are on. They are saved paused and start when the business goes live.</CardDescription>
          <CardAction><Button variant="link" className="tw:h-auto tw:p-0">Change plan</Button></CardAction>
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-6">
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button variant="outline" size="sm">Turn all on</Button>
            <Button variant="outline" size="sm">Turn all off</Button>
          </div>
          {PACKS.map((p) => <Pack key={p.code} pack={p} plan={plan} onChange={() => setState("change")} />)}
        </CardContent>
        <CardFooter className="tw:border-t tw:border-border tw:text-[13px] tw:text-muted-foreground">
          Texts and calls follow each customer's consent and the contact hours in the rules. Nothing is sent while the business is still being set up.
        </CardFooter>
      </Card>

      <TwoWayTexting key={plan + texting} plan={plan} mode={texting} />

      <Recordings plan={plan} />

      <DailyReport on={state === "report" || state === "refused"} missingHour={state === "refused"} />

      <div className="tw:sticky tw:bottom-0 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:bg-[var(--zella-bg)] tw:py-3">
        <p role="status" className="tw:m-0 tw:flex tw:items-center tw:gap-1.5 tw:text-[13px] tw:text-muted-foreground">
          {state === "saved" && <span className="tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" /></span>}
          {state === "saving" ? "Saving the automations" : state === "saved" ? "Saved just now." : state === "refused" ? "Not saved" : "Changes not saved yet"}
        </p>
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" disabled={busy}>Back</Button>
          <Button disabled={busy}>{busy && <Spinner label="Saving" />}{busy ? "Saving" : "Save and continue"}</Button>
        </div>
      </div>

      <ChangeSheet open={state === "change"} onClose={() => setState("list")} />
    </div>
  );
}
