// Create a business, the automations step by the business's plan (owner approved mock-up create-automations, 15 Dec
// 2026: "yes build it"; D-311). Built from the owner's shadcn UI Kit, as the mock-up: List 3 (a switch list with icon
// tiles and a live count) grouped by the price list's packs, a Sheet to change one automation's timing, channel and how
// the owner hears, a card for two way AI texting (AiTextingCard.jsx), a row for call recordings and transcripts by plan, and a card for the daily report.
// The plan decides what can be switched on: the database answers what the plan in effect includes
// (zella_setup_automation_plan, through owner-provision-business setup_automation_plan) and refuses anything else on
// save (sql/zella_automation_plan_rules.sql); this screen never offers it on. The timing and channel choices are the
// CRM's own list (automationOptions.js). Nothing is saved here: the wizard's Save and continue saves the step.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldError, FieldGroup, FieldLabel, FieldLegend, FieldSet } from "@/components/ui/field";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemMedia, ItemTitle } from "@/components/ui/item";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { NOTIFY_OPTIONS } from "../automationCatalog";
import { AUTOMATION_OPTIONS, MAX_REMINDER_TIMES, hoursList, reminderChip, toggleReminderTime } from "../automationOptions";
import { wallClock } from "../lib/time.js";
import { callOwnerFunction } from "./api";
import { REPORT_ROLES } from "./options";
import { termFor } from "./setupData";
import { allowed, dollars, keptOn, packOf, packWords, recordingState, recordingTag, summary } from "./automationPlan.js";

const ICONS = {
  appointment_reminder: "notifications_active", appointment_confirmation: "event_available", no_show_follow_up: "event_busy",
  missed_call_follow_up: "phone_missed", new_lead_callback: "person_add", post_appointment_follow_up: "rate_review",
  quote_follow_up: "request_quote", lead_reactivation: "waving_hand", waitlist_offer: "hourglass_top", staff_unavailable: "person_off",
};
const words = (t) => String(t).replace(/ & /g, " and ");
// the step's own words for each kind (the approved mock-up; the business's word for an appointment): honest about what
// each does, never the catalog's shorter lines
const TEXT = (word) => {
  const appt = word.toLowerCase();
  return [
    { type: "appointment_reminder", title: `${word} reminders`, description: `Remind customers before their ${appt}.` },
    { type: "appointment_confirmation", title: "Confirmation and check in", description: `Ask customers to confirm their ${appt}.` },
    { type: "no_show_follow_up", title: "No show follow up", description: `Contact customers who miss their ${appt} and offer to rebook.` },
    { type: "post_appointment_follow_up", title: `Follow up after the ${appt}`, description: "Thank customers and ask for feedback." },
    { type: "missed_call_follow_up", title: "Missed call recovery", description: "Call back callers who didn't get through, unless the call was already handled or the business's contact rules say no." },
    { type: "new_lead_callback", title: "New lead callback", description: "Call new leads from Meta, the website and other sources." },
    { type: "lead_reactivation", title: "Win back quiet customers", description: "Message customers you haven't heard from in a while. Only those who agreed to marketing messages get one." },
    { type: "quote_follow_up", title: "Quote follow up", description: "Check in with people who were sent a quote and haven't replied." },
    { type: "waitlist_offer", title: "Waitlist offers", description: `When ${/^[aeiou]/i.test(appt) ? "an" : "a"} ${appt} opens up, offer it to people waiting.` },
    { type: "staff_unavailable", title: "Team member unavailable", description: `Tell customers and offer another time when their ${appt} can't go ahead.` },
  ];
};
const tile = "tw:size-9 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-[var(--zella-subtle)]";

// one automation row (List 3): its switch, what it does and, when on, its choices in words with Change
// running: on when the step loaded though the plan doesn't include it; it stays on (and can be switched off) as the
// database keeps it (CodeAnt on #846)
function Row({ row, onToggle, onChange, problem }) {
  const locked = !row.allowed && !row.running;
  return (
    <Item size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
      <ItemMedia className={tile}><Icon name={row.icon} /></ItemMedia>
      <ItemContent className="tw:min-w-0 tw:gap-0.5">
        <ItemTitle className="tw:flex-wrap">{row.name}{!row.allowed && row.running && <StatusBadge tone="warning">Still on, not in the plan</StatusBadge>}{problem && <StatusBadge tone="danger">Needs attention</StatusBadge>}</ItemTitle>
        <ItemDescription className="tw:line-clamp-none">{row.description}</ItemDescription>
        {row.enabled && !locked && (
          <p className="tw:m-0 tw:text-[13px] tw:text-foreground">
            {row.summary}{row.summary ? " " : ""}
            <Button type="button" variant="link" className="tw:h-auto tw:p-0 tw:text-[13px]" onClick={onChange} aria-label={`Change ${row.name}`}>Change</Button>
          </p>
        )}
        {problem && <p className="tw:m-0 tw:text-[13px] tw:text-destructive">{problem}</p>}
      </ItemContent>
      <ItemActions><Switch checked={row.enabled && !locked} disabled={locked} aria-label={row.name} onCheckedChange={onToggle} /></ItemActions>
    </Item>
  );
}

// one automation's choices (the CRM's own option list) and how the owner hears, in a Sheet
function ChangeSheet({ row, onDone, onClose }) {
  const [settings, setSettings] = useState(row.settings ?? {});
  const [notify, setNotify] = useState(row.notify ?? "both");
  const fields = row.type ? AUTOMATION_OPTIONS[row.type] ?? [] : [];
  const set = (k, v) => setSettings((s) => ({ ...s, [k]: v }));
  return (
    <Sheet open onOpenChange={(o) => { if (!o) onClose(); }}>
      <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-md">
        <form className="tw:flex tw:min-h-full tw:flex-col" onSubmit={(e) => { e.preventDefault(); onDone({ settings: { ...settings, notify_via: notify }, notify }); }}>
          <SheetHeader>
            <SheetTitle>{row.name}</SheetTitle>
            <SheetDescription>{row.description}{row.type === "appointment_reminder" ? " Sent by text, or by email when the customer prefers email." : ""}</SheetDescription>
          </SheetHeader>
          <FieldGroup className="tw:px-4">
            {fields.map((f) => {
              const id = `au-${row.key}-${f.key}`;
              if (f.kind === "chips") {
                const picked = hoursList(settings[f.key], []);
                return (
                  <FieldSet key={f.key}>
                    <FieldLegend variant="label">{f.label}</FieldLegend>
                    <FieldDescription>Up to {MAX_REMINDER_TIMES} times. Reminders go out between 7:00 AM and 9:00 PM, the customer's time.</FieldDescription>
                    <div className="tw:grid tw:grid-cols-2 tw:gap-2">
                      {f.options.map(([v, label]) => {
                        const chip = reminderChip(picked, v, f.max);
                        return (
                          <label key={v} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-3 tw:text-sm">
                            <Checkbox checked={chip.picked} disabled={chip.disabled} onCheckedChange={(on) => set(f.key, toggleReminderTime(picked, v, on === true, f.max))} />{label}
                          </label>
                        );
                      })}
                    </div>
                  </FieldSet>
                );
              }
              if (f.kind === "check") {
                return (
                  <label key={f.key} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:text-sm">
                    <Checkbox checked={settings[f.key] === true} onCheckedChange={(on) => set(f.key, on === true)} />{f.label}, {f.text.toLowerCase()}
                  </label>
                );
              }
              return (
                <Field key={f.key}>
                  <FieldLabel htmlFor={id}>{f.label}</FieldLabel>
                  <NativeSelect id={id} value={settings[f.key] === undefined ? "" : String(settings[f.key])}
                    onChange={(e) => set(f.key, typeof f.options[0][0] === "number" ? Number(e.target.value) : e.target.value)}>
                    {settings[f.key] === undefined && <NativeSelectOption value="">Choose</NativeSelectOption>}
                    {f.options.map(([v, label]) => <NativeSelectOption key={v} value={String(v)}>{label}</NativeSelectOption>)}
                  </NativeSelect>
                </Field>
              );
            })}
            <Field>
              <FieldLabel htmlFor={`au-${row.key}-notify`}>Tell the owner by</FieldLabel>
              <NativeSelect id={`au-${row.key}-notify`} value={notify} onChange={(e) => setNotify(e.target.value)}>
                {NOTIFY_OPTIONS.map(([v, label]) => <NativeSelectOption key={v} value={v}>{label}</NativeSelectOption>)}
              </NativeSelect>
              <FieldDescription>When this automation needs a person, for example a customer replies.</FieldDescription>
            </Field>
          </FieldGroup>
          <SheetFooter className="tw:mt-auto tw:flex-row tw:justify-end tw:gap-2">
            <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
            <Button type="submit">Keep changes</Button>
          </SheetFooter>
        </form>
      </SheetContent>
    </Sheet>
  );
}

// call recordings and transcripts by plan: switched on in one place, Settings > Legal > Policy configuration (the
// Recording policy panel, D-304), never in this wizard
function Recordings({ rec, planName }) {
  const tag = recordingTag(rec, planName);
  if (!tag) return null;
  // On or Off only as the database answers it (zella_recording_effective); never assumed (CodeAnt on #846)
  const state = recordingState(rec);
  return (
    <Item size="sm" className="tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:bg-card tw:px-4 tw:py-3">
      <ItemMedia className={tile}><Icon name="graphic_eq" /></ItemMedia>
      <ItemContent className="tw:min-w-0 tw:gap-0.5">
        <ItemTitle className="tw:flex-wrap">Call recordings and transcripts<StatusBadge tone={tag.tone}>{tag.text}</StatusBadge><StatusBadge tone={state.tone}>{state.text}</StatusBadge></ItemTitle>
        <ItemDescription className="tw:line-clamp-none">{rec?.on === true
          ? "Calls to this business are recorded now. A Zella Voice owner changes it in Settings, Legal, Policy configuration."
          : "Recording stays off until counsel approves the wording callers hear and deletion at the voice provider is switched on. A Zella Voice owner switches it on for each business in Settings, Legal, Policy configuration."}</ItemDescription>
      </ItemContent>
      <ItemActions><Button variant="outline" size="sm" asChild><a href="/settings/legal/policy">Open recording policy</a></Button></ItemActions>
    </Item>
  );
}

// the daily report: sent once a day at the hour chosen (business time), never an assumed one
export function DailyReportCard({ value, onChange, timezone, showErrors }) {
  const set = (patch) => onChange({ ...value, ...patch });
  const needsHour = value.enabled && value.hour === "";
  const needsRole = value.enabled && !value.roles.length;
  return (
    <Card>
      <CardHeader>
        <CardTitle><h3 className="tw:m-0 tw:text-base tw:font-semibold">Daily report</h3></CardTitle>
        <CardDescription>A summary of calls, bookings and follow ups, in the CRM once a day.</CardDescription>
        <CardAction><Switch checked={value.enabled} aria-label="Daily report" onCheckedChange={(enabled) => set({ enabled })} /></CardAction>
      </CardHeader>
      {value.enabled && (
        <CardContent>
          <FieldGroup className="tw:grid tw:gap-4 tw:md:grid-cols-2">
            <Field data-invalid={(showErrors && needsHour) || undefined}>
              <FieldLabel htmlFor="au-report-hour">Sent at</FieldLabel>
              <NativeSelect id="au-report-hour" value={value.hour} aria-invalid={showErrors && needsHour} onChange={(e) => set({ hour: e.target.value })}>
                <NativeSelectOption value="">Choose a time</NativeSelectOption>
                {Array.from({ length: 24 }, (_, h) => <NativeSelectOption key={h} value={String(h)}>{wallClock(`${h}:00`)}</NativeSelectOption>)}
              </NativeSelect>
              {showErrors && needsHour ? <FieldError>Choose the time the daily report is sent.</FieldError> : <FieldDescription>The business's own time{timezone ? ` (${timezone})` : ""}.</FieldDescription>}
            </Field>
            <Field>
              <FieldLabel htmlFor="au-report-period">Covering</FieldLabel>
              <NativeSelect id="au-report-period" value={value.period} onChange={(e) => set({ period: e.target.value })}>
                <NativeSelectOption value="yesterday">The day before</NativeSelectOption>
                <NativeSelectOption value="last_24_hours">The last 24 hours</NativeSelectOption>
              </NativeSelect>
            </Field>
            <FieldSet className="tw:md:col-span-2" data-invalid={(showErrors && needsRole) || undefined}>
              <FieldLegend variant="label">Who gets it</FieldLegend>
              <div className="tw:flex tw:flex-wrap tw:gap-2">
                {REPORT_ROLES.map(([role, label]) => (
                  <label key={role} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-3 tw:text-sm">
                    <Checkbox checked={value.roles.includes(role)} onCheckedChange={(on) => set({ roles: on === true ? [...value.roles, role] : value.roles.filter((r) => r !== role) })} />{label}
                  </label>
                ))}
              </div>
              {showErrors && needsRole && <FieldError>Choose who receives it.</FieldError>}
            </FieldSet>
          </FieldGroup>
        </CardContent>
      )}
    </Card>
  );
}

// value: the wizard's automations ({ [kind]: { enabled, settings } }); rules: the industry's own ([{ name, description,
// enabled, notifyVia }]); report: the daily report; onPlan(info): the plan answer, so the save sends only what the plan
// includes; refused: { automation, message } from the last save; onGoTo(stepKey): open another step
export function AutomationsPlanStep({ businessId, value, onChange, rules = [], onRules, report, onReport, terminology, industryName, timezone, showErrors, onPlan, refused, onGoTo, texting }) {
  const [state, setState] = useState({ status: "loading", info: null, error: "" });
  const [tries, setTries] = useState(0);
  const [editing, setEditing] = useState(null);
  const onPlanRef = useRef(onPlan);
  useEffect(() => { onPlanRef.current = onPlan; }, [onPlan]);
  useEffect(() => {
    if (!businessId) return undefined;
    let live = true;
    setState({ status: "loading", info: null, error: "" });
    callOwnerFunction("setup_automation_plan", { businessId }).then(
      (info) => { if (live) { setState({ status: "ready", info, error: "" }); onPlanRef.current?.(info); } },
      (err) => { if (live) { setState({ status: "error", info: null, error: err?.message || "The plan couldn't be read." }); onPlanRef.current?.(null); } });
    return () => { live = false; };
  }, [businessId, tries]);

  const appt = termFor(terminology, "appointment");
  const info = state.info;
  const planName = info?.plan?.name ?? "";
  const std = TEXT(appt).filter(({ type }) => value[type] && packOf(info, type) !== "not_listed").map(({ type, title, description }) => ({
    key: type, type, icon: ICONS[type] ?? "bolt", name: words(title), description,
    enabled: Boolean(value[type]?.enabled), settings: value[type]?.settings ?? {}, notify: value[type]?.settings?.notify_via ?? "both",
    summary: summary(type, value[type]?.settings), allowed: allowed(info, type), running: keptOn(value[type]), pack: packOf(info, type),
  }));
  const own = rules.filter((r) => packOf(info, r.name) !== "not_listed").map((r) => ({
    key: `rule:${r.name}`, rule: r.name, icon: "auto_awesome", name: words(r.name), description: r.description ?? "",
    enabled: Boolean(r.enabled), notify: r.notifyVia || "both", summary: "", allowed: allowed(info, r.name), running: keptOn(r), pack: packOf(info, r.name),
  }));
  const rows = [...std, ...own];
  const setRow = (row, patch) => {
    if (row.type) onChange({ ...value, [row.type]: { ...value[row.type], ...patch } });
    else onRules?.(rules.map((r) => (r.name === row.rule ? { ...r, ...("enabled" in patch ? { enabled: patch.enabled } : {}), ...(patch.notifyVia ? { notifyVia: patch.notifyVia } : {}) } : r)));
  };
  const setAll = (enabled) => {
    // one still running that the plan doesn't include can be switched off, never back on
    const can = (key, item) => allowed(info, key) || (!enabled && keptOn(item));
    onChange(Object.fromEntries(Object.entries(value).map(([type, item]) => [type, can(type, item) ? { ...item, enabled } : item])));
    onRules?.(rules.map((r) => (can(r.name, r) ? { ...r, enabled } : r)));
  };
  const problemFor = (row) => (refused && (refused.automation === row.type || refused.automation === row.rule || refused.automation === row.name) ? refused.message : "");

  if (state.status === "loading") {
    return (
      <Card aria-busy="true" aria-label="Loading the automations">
        <CardHeader><Skeleton className="tw:h-5 tw:w-40" /><Skeleton className="tw:h-4 tw:w-80 tw:max-w-full" /></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">{[0, 1, 2, 3].map((i) => <Skeleton key={i} className="tw:h-14 tw:w-full" />)}</CardContent>
      </Card>
    );
  }
  if (state.status === "error") {
    return (
      <Alert variant="destructive" className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
        <Icon name="error" /><AlertTitle>We couldn't read what the plan includes</AlertTitle>
        <AlertDescription>
          <p className="tw:m-0">{state.error} Nothing was changed.</p>
          <Button type="button" variant="outline" className="tw:mt-2" onClick={() => setTries((t) => t + 1)}>Try again</Button>
        </AlertDescription>
      </Alert>
    );
  }

  const groups = [];
  for (const pack of info?.packs ?? []) {
    const inPack = rows.filter((r) => r.pack === pack.code);
    if (inPack.length) groups.push({ key: pack.code, title: pack.name, ...packWords(pack, info?.plan), rows: inPack });
  }
  const ownRows = rows.filter((r) => r.pack === null);
  if (ownRows.length) groups.push({ key: "own", title: `Made for ${industryName || "this business"}`, tag: info?.plan ? { tone: "success", text: "Included in every plan" } : null,
    hint: "These follow this business's own records and customers, such as a status change or a service coming due.", rows: ownRows });
  const usable = rows.filter((r) => r.allowed || r.running);
  const onCount = usable.filter((r) => r.enabled).length;
  const plan = info?.plan;
  const runs = plan ? (plan.unlimitedRuns ? "no limit on automation runs" : plan.automationRuns ? `up to ${Number(plan.automationRuns).toLocaleString("en-US")} automation runs a month` : "") : "";

  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      {!plan && (
        <Alert>
          <Icon name="info" /><AlertTitle>Choose the plan first</AlertTitle>
          <AlertDescription>
            <p className="tw:m-0">Only the automations every plan includes can be switched on until the business has a plan.</p>
            <Button type="button" variant="outline" className="tw:mt-2" onClick={() => onGoTo?.("plan")}>Open Plan and pricing</Button>
          </AlertDescription>
        </Alert>
      )}
      <Card>
        <CardHeader>
          <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><h3 className="tw:m-0 tw:text-base tw:font-semibold">Automations</h3><StatusBadge>{onCount} of {usable.length} on</StatusBadge></CardTitle>
          <CardDescription>
            {plan ? `Plan: ${plan.name}${plan.priceCents ? `, ${dollars(plan.priceCents)} a ${plan.interval === "yearly" ? "year" : "month"}` : ""}${runs ? `, ${runs}` : ""}. ` : ""}
            {industryName ? `The usual ones for ${industryName} are on. ` : ""}They are saved paused and start when the business goes live.
          </CardDescription>
          {plan && <CardAction><Button type="button" variant="link" className="tw:h-auto tw:p-0" onClick={() => onGoTo?.("plan")}>Change plan</Button></CardAction>}
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-6">
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button type="button" variant="outline" size="sm" onClick={() => setAll(true)}>Turn all on</Button>
            <Button type="button" variant="outline" size="sm" onClick={() => setAll(false)}>Turn all off</Button>
          </div>
          {groups.map((g) => (
            <section key={g.key} className="tw:flex tw:flex-col tw:gap-1" aria-label={g.title}>
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                <h4 className="tw:m-0 tw:text-sm tw:font-semibold">{g.title}</h4>{g.tag && <StatusBadge tone={g.tag.tone}>{g.tag.text}</StatusBadge>}
              </div>
              {g.hint && <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{g.hint}</p>}
              <ItemGroup className="tw:gap-0">
                {g.rows.map((r) => <Row key={r.key} row={r} problem={problemFor(r)} onToggle={(on) => setRow(r, { enabled: on })} onChange={() => setEditing(r)} />)}
              </ItemGroup>
            </section>
          ))}
        </CardContent>
        <CardFooter className="tw:border-t tw:border-border tw:text-[13px] tw:text-muted-foreground">
          Texts and calls follow each customer's consent and the contact hours in the rules. Nothing is sent while the business is still being set up.
        </CardFooter>
      </Card>

      {/* two way AI texting (owner, 15 Dec 2026): its own card, read and save (AiTextingCard.jsx) */}
      {texting?.(planName)}

      {plan && <Recordings rec={info?.recordings} planName={planName} />}

      <DailyReportCard value={report} onChange={onReport} timezone={timezone} showErrors={showErrors} />

      {editing && (
        <ChangeSheet row={editing} onClose={() => setEditing(null)}
          onDone={({ settings, notify }) => { if (editing.type) setRow(editing, { settings }); else setRow(editing, { notifyVia: notify }); setEditing(null); }} />
      )}
    </div>
  );
}
