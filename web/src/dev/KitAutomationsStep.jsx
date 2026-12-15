// Mock-up only (/dev/mockups/create-automations): Create a business, the Automations step, from the owner's shadcn UI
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

// [key, icon, name, what it does, the current choice in words, preferred for the industry, on]
const VISITS = [
  ["reminder", "notifications_active", "Appointment reminders", "Remind customers before their appointment.", "1 day and 2 hours before, by text", true, true],
  ["confirm", "event_available", "Confirmation and check in", "Ask customers to confirm their appointment.", "1 day before, by text", true, true],
  ["noshow", "event_busy", "No show follow up", "Contact customers who miss their appointment and offer to rebook.", "15 minutes after, by AI call", true, true],
  ["after", "rate_review", "Follow up after the appointment", "Thank customers and ask for feedback.", "1 day after, by text", true, true],
  ["waitlist", "hourglass_top", "Waitlist offers", "When an appointment opens up, offer it to people waiting.", "To 3 people, 30 minutes each, by text", true, true],
  ["staff", "person_off", "Team member unavailable", "Tell customers and offer another time when their appointment can't go ahead.", "By text", true, true],
];
const CALLS = [
  ["missed", "phone_missed", "Missed call recovery", "Call back callers who didn't get through, unless the call was already handled.", "After 5 minutes, up to 2 tries, then a text", true, true],
  ["lead", "person_add", "New lead callback", "Call new leads from Meta, the website and other sources.", "After 5 minutes, up to 2 tries, retry after 1 day", false, true],
  ["quote", "request_quote", "Quote follow up", "Check in with people who were sent a quote and haven't replied.", "After 2 days, up to 2 tries, by text", false, false],
  ["winback", "waving_hand", "Win back quiet customers", "Message customers you haven't heard from in a while. Only those who agreed to marketing messages get one.", "After 30 days without contact, by text", false, true],
];
const MADE_FOR = {
  salon: ["Beauty & Salon", [["Rebooking reminder", "Remind customers it is time to rebook."], ["Aftercare check in", "Thank clients and invite questions the day after a visit."],
    ["Membership renewal reminder", "Tell members before their membership renews."], ["Long gap check in", "Check in with customers who have not visited for four months."]]],
  hvac: ["HVAC", [["Seasonal tune up reminder", "Remind past customers before heating and cooling seasons."], ["Emergency intake", "Alert the team at once for emergency jobs such as no heat."],
    ["Agreement renewal reminder", "Remind customers 30 days before an agreement renews."], ["Job completed check", "Check the customer is happy once the job is done."]]],
};
const ALSO = [["Review request", "Two days after a completed visit, ask for a review. Needs a review link in Settings; nothing is sent without one."],
  ["Visit feedback request", "Ask customers how their visit went the day after."]];
const STATES = [["list", "Usual choices"], ["change", "Change one"], ["off", "All off"], ["report", "Daily report on"], ["saving", "Saving"], ["saved", "Saved"], ["refused", "Refused"]];
const HOURS = Array.from({ length: 24 }, (_, h) => [h, `${h % 12 || 12}:00 ${h < 12 ? "AM" : "PM"}`]);

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, v]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} aria-pressed={value === k} onClick={() => onChange(k)}>{v}</Button>)}
    </div>
  );
}

function Row({ row, on, onToggle, onChange, problem }) {
  const [key, icon, name, text, choice, preferred] = row;
  return (
    <Item size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
      <ItemMedia className="tw:size-9 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></ItemMedia>
      <ItemContent className="tw:min-w-0 tw:gap-0.5">
        <ItemTitle className="tw:flex-wrap">{name}{preferred && <StatusBadge tone="success">Usual for this business</StatusBadge>}{problem && <StatusBadge tone="danger">Needs attention</StatusBadge>}</ItemTitle>
        <ItemDescription className="tw:line-clamp-none">{text}</ItemDescription>
        {on && choice && <p className="tw:m-0 tw:text-[13px] tw:text-foreground">{choice}{onChange && <>{" "}<Button variant="link" className="tw:h-auto tw:p-0 tw:text-[13px]" onClick={() => onChange(key)}>Change</Button></>}</p>}
        {problem && <p className="tw:m-0 tw:text-[13px] tw:text-destructive">{problem}</p>}
      </ItemContent>
      <ItemActions><Switch checked={on} onCheckedChange={onToggle} aria-label={name} /></ItemActions>
    </Item>
  );
}

function Group({ title, hint, rows, state, onChange }) {
  return (
    <section className="tw:flex tw:flex-col tw:gap-1">
      <h3 className="tw:m-0 tw:text-sm tw:font-semibold">{title}</h3>
      {hint && <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{hint}</p>}
      <ItemGroup className="tw:gap-0">
        {rows.map((r) => <Row key={r[0]} row={r} on={state !== "off" && r[6] !== false} onToggle={() => {}} onChange={onChange}
          problem="" />)}
      </ItemGroup>
    </section>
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
  const [industry, setIndustry] = useState("salon");
  const [state, setState] = useState("list");
  const [label, made] = MADE_FOR[industry];
  const all = VISITS.length + CALLS.length + made.length + ALSO.length;
  const onCount = state === "off" ? 0 : VISITS.length + CALLS.filter((r) => r[6]).length + made.length;
  const busy = state === "saving";
  const madeRows = made.map(([n, t], i) => [`m${i}`, "auto_awesome", n, t, "", false, true]);
  const alsoRows = ALSO.map(([n, t], i) => [`a${i}`, "auto_awesome", n, t, "", false, false]);
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-xs tw:text-muted-foreground">Mockup controls (not part of the screen)</span>
        <Switcher value={industry} onChange={setIndustry} options={[["salon", "Beauty & Salon"], ["hvac", "HVAC"]]} label="Industry" />
        <Switcher value={state} onChange={setState} options={STATES} label="State" />
      </div>

      <div>
        <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Step 8 of 12</p>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">Automations</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">What Zella Voice does on its own for this business, and when.</p>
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
          <CardDescription>The usual ones for {label} are on. They are saved paused and start when the business goes live.</CardDescription>
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-6">
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button variant="outline" size="sm">Turn all on</Button>
            <Button variant="outline" size="sm">Turn all off</Button>
          </div>
          <Group title="Before and after visits" rows={VISITS} state={state} onChange={() => setState("change")} />
          <Group title="Calls and leads" rows={CALLS} state={state} onChange={() => setState("change")} />
          <Group title={`Made for ${label}`} hint="These follow the business's own records and customers, such as a status change or a service coming due." rows={madeRows} state={state} />
          <Group title="Also available" rows={alsoRows} state={state} />
        </CardContent>
        <CardFooter className="tw:border-t tw:border-border tw:text-[13px] tw:text-muted-foreground">
          Texts and calls follow each customer's consent and the contact hours in the rules. Nothing is sent while the business is still being set up.
        </CardFooter>
      </Card>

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
