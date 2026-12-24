// Small pieces the Settings page's tabs share: the UI Kit's Settings card with Save in its footer, a row with the label on the left and the control on the right, facts and links.
import { useState } from "react";
import { cn } from "@/lib/utils";
import { AlertDialog, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { Dot, H, MUTED, NOTE, Tag } from "../../siva/parts";
import { useStopped } from "../../paymentStopContext";
import { Problem, WriteButton } from "../../staff/parts";
import { Panel } from "../../tasks/TaskPanel";

export { Dot, H, MUTED, NOTE, Panel, Problem, Tag, WriteButton };
export const WIDE = "tw:h-11 tw:w-full", FORM = "tw:flex tw:flex-col tw:gap-4 tw:[&_[data-slot=native-select-wrapper]]:w-full", HEAD = cn("tw:h-11 tw:text-xs", MUTED);
const Plain = ({ children }) => <span className="tw:inline-flex tw:items-center tw:rounded-full tw:bg-[var(--zella-alt)] tw:px-2 tw:py-0.5 tw:text-xs tw:font-medium">{children}</span>;
export const Status = ({ tint, children }) => (tint ? <Tag tint={tint}>{children}</Tag> : <Plain>{children}</Plain>);
export const Act = ({ label, icon, children, ...p }) => <CardAction className="tw:-mt-2.5 tw:-me-3"><Button type="button" variant="ghost" aria-label={label} className={cn(H, "tw:px-3")} {...p}>{icon && <Icon name={icon} size="sm" />}{children}</Button></CardAction>;

// form: the useForm of SettingsKit (unsaved changes are protected when leaving); onSave: what Save does
export function Box({ title, sub, action, form, onSave, ready = true, className, children }) {
  const stopped = useStopped();
  const card = (
    <Card className={cn("tw:gap-4", form && "tw:pb-0", className)}>
      <CardHeader><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>{sub && <CardDescription>{sub}</CardDescription>}{action}</CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">{children}</CardContent>
      {form && <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-end tw:gap-2 tw:rounded-b-xl tw:border-t tw:border-border tw:bg-muted tw:px-6 tw:py-4">
        <span className="tw:me-auto tw:min-w-0 tw:text-sm">{form.status.error ? <span role="alert" className="tw:text-destructive">{form.status.error}</span> : form.status.text && !form.dirty ? <span role="status" className={MUTED}>{form.status.text}</span> : null}</span>
        <Button type="button" variant="ghost" className={H} disabled={!form.dirty || form.busy} onClick={form.cancel}>Cancel</Button><WriteButton type="submit" disabled={!form.dirty || form.busy || !ready}>{form.busy ? "Saving…" : "Save changes"}</WriteButton></div>}
    </Card>
  );
  return form ? <form noValidate onSubmit={(e) => { e.preventDefault(); if (form.dirty && !form.busy && ready && !stopped) onSave(); }}>{card}</form> : card;
}
export const Row = ({ id, label, note, children }) => <div className="tw:grid tw:items-center tw:gap-2 tw:border-b tw:border-border tw:pb-4 tw:last:border-0 tw:last:pb-2 tw:md:grid-cols-[200px_minmax(0,1fr)] tw:md:gap-6 tw:[&_[data-slot=native-select-wrapper]]:w-full"><div>{id ? <Label htmlFor={id}>{label}</Label> : <span className="tw:text-sm tw:font-medium">{label}</span>}{note && <p id={id && `${id}n`} className={cn(NOTE, "tw:pt-1")}>{note}</p>}</div>{children}</div>;
export const Rows = ({ children }) => <ul className="tw:m-0 tw:-my-2 tw:list-none tw:divide-y tw:divide-border tw:p-0">{children}</ul>;
export const Item = ({ icon, tint, title, note, stack, children }) => <li className={cn("tw:flex tw:min-h-14 tw:items-center tw:gap-3 tw:py-3 tw:text-sm", stack && "tw:max-sm:flex-wrap")}>{icon && <Dot icon={icon} tint={tint} />}<span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium tw:break-words">{title}</span>{note && <span className={cn(NOTE, "tw:block tw:pt-0.5 tw:break-words")}>{note}</span>}</span>{stack ? <span className="tw:flex tw:items-center tw:gap-3 tw:max-sm:w-full tw:max-sm:justify-between tw:max-sm:ps-12">{children}</span> : children}</li>;
export const Facts = ({ rows }) => <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:text-sm">{rows.map(([l, v]) => <div key={l} className="tw:flex tw:justify-between tw:gap-4"><dt className={MUTED}>{l}</dt><dd className="tw:m-0 tw:min-w-0 tw:text-end tw:break-words tw:tabular-nums">{v || "–"}</dd></div>)}</dl>;
export const Flip = ({ label, note, ...p }) => <Label className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:justify-between tw:gap-4 tw:font-normal"><span>{label}{note && <span className={cn(NOTE, "tw:block tw:pt-1")}>{note}</span>}</span><Switch {...p} /></Label>;
export const Bubble = ({ mine, children }) => <p className={cn("tw:m-0 tw:max-w-[88%] tw:rounded-2xl tw:px-4 tw:py-2.5 tw:text-sm tw:leading-relaxed", mine ? "tw:self-end tw:rounded-br-sm tw:bg-primary tw:text-primary-foreground" : "tw:self-start tw:rounded-bl-sm tw:bg-muted")}>{children}</p>;
export const Menu = ({ label, items }) => { const shown = items.filter(Boolean); return shown.length ? <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button type="button" variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={label}><Icon name="more_horiz" size="sm" /></Button></DropdownMenuTrigger><DropdownMenuContent align="end">{shown.map(([l, go, off]) => <DropdownMenuItem key={l} disabled={off} variant={/^(Delete|Remove)/.test(l) ? "destructive" : "default"} className={H} onSelect={go}>{l}</DropdownMenuItem>)}</DropdownMenuContent></DropdownMenu> : null; };
// pages behind this tab: real links, so they open in a new tab too
export const Links = ({ title, ctx, items, wide }) => { const shown = items.filter(Boolean); return shown.length ? <Box title={title}><ul className={cn("tw:m-0 tw:-mx-3 tw:-my-1 tw:list-none tw:p-0", wide && "tw:grid tw:gap-x-6 tw:sm:grid-cols-2")}>{shown.map(([l, to]) => <li key={to}><Button asChild variant="ghost" className={cn(H, "tw:w-full tw:justify-between tw:px-3 tw:font-normal")}><a href={`${ctx.base}/${to}`} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.button) return; e.preventDefault(); ctx.onGo(to); }}>{l}<Icon name="chevron_right" size="sm" /></a></Button></li>)}</ul></Box> : null; };
// what a card shows until its own read answers; the last answer stays on screen while it is read again
export const Loaded = ({ load, what, rows = 2, children }) => (load.data !== null && load.data !== undefined ? children(load.data) : load.error ? <StateView state="error" title={`${what} didn't load`} detail={load.error} onRetry={load.reload} retrying={load.loading} /> : <StateView state="loading" rows={rows} />);
export const Two = ({ left, right }) => <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">{left}</div><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">{right}</div></div>;

// a side sheet with a form: work() saves and answers what to say, or throws in words
export function FormPanel({ title, description, verb = "Save", check, work, onClose, onDone, id, children }) {
  const [busy, setBusy] = useState(false), [problem, setProblem] = useState(""), stopped = useStopped();
  async function save(e) {
    e.preventDefault(); if (busy || stopped) return; const wrong = check?.(); if (wrong) return setProblem(wrong);
    setBusy(true); setProblem(""); try { onDone(await work()); } catch (x) { setBusy(false); setProblem(x.message); }
  }
  return <Panel title={title} description={description} busy={busy} onClose={onClose} footer={<><Button type="button" variant="outline" className={H} disabled={busy} onClick={onClose}>Cancel</Button><WriteButton type="submit" form={id} disabled={busy}>{busy ? "Saving…" : verb}</WriteButton></>}><form id={id} noValidate onSubmit={save} onChange={() => setProblem("")} className={FORM}>{children}<Problem>{problem}</Problem></form></Panel>;
}
export function Confirm({ title, verb, work, onClose, onDone, children }) {
  const [busy, setBusy] = useState(false), [problem, setProblem] = useState(""), stopped = useStopped();
  async function go() { if (stopped) return; setBusy(true); setProblem(""); try { onDone(await work()); } catch (x) { setBusy(false); setProblem(x.message); } }
  return <AlertDialog open onOpenChange={(o) => !o && !busy && onClose()}><AlertDialogContent className="zv"><AlertDialogHeader><AlertDialogTitle>{title}</AlertDialogTitle><AlertDialogDescription>{children}</AlertDialogDescription></AlertDialogHeader><Problem>{problem}</Problem><AlertDialogFooter><AlertDialogCancel className={H} disabled={busy}>Cancel</AlertDialogCancel><WriteButton variant="destructive" disabled={busy} onClick={go}>{busy ? "Working…" : verb}</WriteButton></AlertDialogFooter></AlertDialogContent></AlertDialog>;
}
