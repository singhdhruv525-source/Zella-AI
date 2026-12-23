// The parts of the admin Settings page, ported by hand from the owner's UI Kit dashboard page pages/settings (owner,
// 20 Dec 2026: "there is a setting page in shadcnui kit use that"): its layout (max-w-5xl, a heading, a side menu on
// the left, sticky on wide screens and a scrolling row on phones), its SidebarNav (ghost buttons, the active one
// muted), and its settings section parts: SettingsCard, SettingsField (label and description beside the control) and
// SettingsFooter (Reset and Save changes, both off until something changes). The kit's react-hook-form and zod are
// not used: every value is checked by the server (owner-provision-business), which is what saves it.
import { useEffect, useRef } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button, buttonVariants } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput, InputGroupText } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";
import { Icon } from "@/Icon";
import { SECTIONS, sectionPath } from "./settingsNav.js";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";
// a switch is smaller than a tap: an invisible layer around it makes its touch area 44px (UX-17), as the wizard's are
export const SWITCH_TAP = "tw:relative tw:after:absolute tw:after:top-1/2 tw:after:left-1/2 tw:after:min-h-[var(--zella-tap-min)] tw:after:min-w-[var(--zella-tap-min)] tw:after:-translate-x-1/2 tw:after:-translate-y-1/2 tw:after:content-['']";

// The side menu. On phones it is one row that scrolls sideways; the active item is scrolled into view.
export function SettingsNav({ active, go }) {
  const current = useRef(null);
  useEffect(() => { current.current?.scrollIntoView?.({ block: "nearest", inline: "nearest" }); }, [active]);
  return (
    <nav aria-label="Settings" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:pb-1 tw:lg:flex-col tw:lg:overflow-visible tw:lg:pb-0">
      {SECTIONS.map(([k, title, icon]) => (
        <a key={k} href={sectionPath(k)} ref={active === k ? current : undefined} aria-current={active === k ? "page" : undefined}
          onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.button) return; e.preventDefault(); go(sectionPath(k)); }}
          className={cn(buttonVariants({ variant: "ghost" }), TAP, "tw:shrink-0 tw:justify-start tw:text-muted-foreground tw:no-underline tw:hover:text-foreground",
            active === k && "tw:bg-muted tw:text-foreground tw:hover:bg-muted")}>
          <Icon name={icon} size="sm" />{title}
        </a>
      ))}
    </nav>
  );
}

export function SettingsLayout({ active, go, description, extra, children }) {
  return (
    <section className="zv tw:mx-auto tw:w-full tw:max-w-5xl tw:space-y-4" aria-labelledby="settings-title">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 id="settings-title" className="tw:m-0 tw:text-lg tw:font-semibold tw:tracking-tight">Settings</h1>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{description}</p>
        </div>
        {extra}
      </div>
      <div className="tw:flex tw:flex-col tw:gap-4 tw:lg:flex-row tw:lg:items-start">
        <aside className="tw:min-w-0 tw:lg:sticky tw:lg:top-16 tw:lg:w-48 tw:lg:shrink-0"><SettingsNav active={active} go={go} /></aside>
        <div className="tw:min-w-0 tw:flex-1 tw:space-y-4">{children}</div>
      </div>
    </section>
  );
}

// A settings card: title and description, rows separated by dividers, an optional footer.
export function SettingsCard({ title, description, action, footer, children, contentClassName }) {
  return (
    <Card className="tw:@container/card">
      {title && (
        <CardHeader>
          <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>
          {description && <CardDescription>{description}</CardDescription>}
          {action && <CardAction>{action}</CardAction>}
        </CardHeader>
      )}
      <CardContent className={cn("tw:divide-y tw:divide-border", contentClassName)}>{children}</CardContent>
      {footer}
    </Card>
  );
}

// One row: label and description on the left, the control on the right once the card is wide enough; `inline` keeps a
// small control (a switch, a badge) on the right at every width.
export function SettingsField({ id, label, description, inline = false, children }) {
  return (
    <div className={cn("tw:grid tw:gap-3 tw:py-4 tw:first:pt-1 tw:last:pb-1",
      inline ? "tw:grid-cols-[minmax(0,1fr)_auto] tw:items-center tw:gap-6" : "tw:@xl/card:grid-cols-[14rem_minmax(0,1fr)] tw:@xl/card:gap-6")}>
      <div className="tw:grid tw:content-start tw:gap-1">
        {id ? <Label htmlFor={id}>{label}</Label> : <span className="tw:text-sm tw:font-medium">{label}</span>}
        {description && <div className="tw:m-0 tw:text-xs tw:leading-relaxed tw:text-muted-foreground">{description}</div>}
      </div>
      <div className={cn("tw:grid tw:min-w-0 tw:content-start tw:gap-2", inline && "tw:justify-items-end")}>{children}</div>
    </div>
  );
}

// Reset and Save changes, both off until the form has unsaved changes. A refusal from the server shows in place of the
// hint, and the values stay as typed.
export function SettingsFooter({ form, onSave, hint, submitLabel = "Save changes", disabled = false }) {
  const note = form.status.error ? <span role="alert" className="tw:text-destructive">{form.status.error}</span>
    : form.dirty ? "You have unsaved changes." : form.status.text ? <span role="status">{form.status.text}</span> : hint;
  return (
    <CardFooter className="tw:flex-wrap tw:gap-2">
      <p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:text-xs tw:text-muted-foreground">{note}</p>
      <Button type="button" variant="ghost" className={TAP} disabled={!form.dirty || form.busy} onClick={form.cancel}>Reset</Button>
      <Button type="button" className={TAP} disabled={!form.dirty || form.busy || disabled} onClick={onSave}>{form.busy ? "Saving…" : submitLabel}</Button>
    </CardFooter>
  );
}

// A card that edits a form (useForm from SettingsKit: unsaved changes are protected when leaving). readOnly shows the
// values without the footer and with every control off.
export function SettingsFormCard({ form, onSave, readOnly = false, hint, submitLabel, disabled, children, ...card }) {
  return (
    <SettingsCard {...card} footer={!readOnly && <SettingsFooter form={form} onSave={onSave} hint={hint} submitLabel={submitLabel} disabled={disabled} />}>
      <fieldset disabled={readOnly || form.busy} className="tw:m-0 tw:min-w-0 tw:divide-y tw:divide-border tw:border-0 tw:p-0">{children}</fieldset>
    </SettingsCard>
  );
}

// a number with its unit, the way the rules read
export const Amount = ({ id, value, onChange, unit, wide = false, inputMode = "numeric" }) => (
  <InputGroup className={cn(TAP, wide ? "tw:w-64" : "tw:w-48", "tw:max-w-full")}>
    <InputGroupInput id={id} inputMode={inputMode} value={value ?? ""} onChange={onChange} />
    {unit && <InputGroupAddon align="inline-end"><InputGroupText>{unit}</InputGroupText></InputGroupAddon>}
  </InputGroup>
);

export const Value = ({ children }) => <span className="tw:text-sm tw:font-medium">{children}</span>;
export const OnOff = ({ on }) => <StatusBadge tone={on ? "success" : "neutral"}>{on ? "On" : "Off"}</StatusBadge>;

// The note an admin without the permission sees: the values show, nothing can be changed.
export function ReadOnlyNote({ children }) {
  return (
    <Alert><Icon name="visibility" size="sm" /><AlertTitle>You can see these settings but not change them</AlertTitle>
      <AlertDescription>{children}</AlertDescription></Alert>
  );
}

// A read from useAsync (SettingsKit) in the kit's states: loading, an error with Try again, then the content.
export function Loaded({ state, children, rows = 3 }) {
  if (state.error) return <Card><CardContent><StateView state="error" detail={`${state.error} Nothing was changed.`} onRetry={state.reload} retrying={state.loading} /></CardContent></Card>;
  if (state.loading && !state.data) return <StateView state="loading" rows={rows} />;
  return children(state.data);
}

// A row that opens another page.
export function LinkRow({ label, description, to, go, action = "Open" }) {
  return (
    <SettingsField inline label={label} description={description}>
      <Button type="button" variant="outline" size="sm" className={TAP} onClick={() => go(to)}>{action}</Button>
    </SettingsField>
  );
}
