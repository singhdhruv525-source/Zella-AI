// The Operations page's building blocks in the UI Kit (owner, 20 Dec 2026): the same props as admin/adminOps.jsx's
// Panel, DataTable, Facts, Filters, Select, Search, Pager, Metric, AlertList, NotAvailable and ErrorNote, drawn with
// the kit's card, table, button and badge, so the reviewed views keep their reads and rules and only change their look.
import { useEffect, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Textarea } from "@/components/ui/textarea";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { humanize } from "../../copy/labels";
import { friendlyError } from "../adminOps";
import { formatCount } from "../../lib/format.js";
import { PAGE, TAP } from "./opsWords.js";

export function Pill({ tone = "neutral", children }) {
  const word = typeof children === "string" ? humanize(children) : children;
  return <StatusBadge tone={["success", "warning", "danger", "info"].includes(tone) ? tone : "neutral"}>{word}</StatusBadge>;
}

export const Muted = ({ children, ...rest }) => <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" {...rest}>{children}</p>;

export function Panel({ title, description, action, children, id }) {
  return (
    <Card id={id} className="tw:gap-3">
      {(title || action || description) && (
        <CardHeader>
          {title && <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>}
          {description && <CardDescription>{description}</CardDescription>}
          {action && <CardAction>{action}</CardAction>}
        </CardHeader>
      )}
      <CardContent className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3">{children}</CardContent>
    </Card>
  );
}

export function ErrorNote({ error, onRetry }) {
  if (!error) return null;
  return (
    <Alert variant="destructive" role="alert">
      <Icon name="error" size="sm" />
      <AlertDescription className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
        <span>{error}</span>
        {onRetry && <Button type="button" variant="outline" size="sm" className={TAP} onClick={onRetry}>Try again</Button>}
      </AlertDescription>
    </Alert>
  );
}

// Something the platform can't do yet, said plainly instead of a control that does nothing
export function NotAvailable({ title, children }) {
  return (
    <Alert>
      <Icon name="info" size="sm" />
      <AlertTitle>{title}</AlertTitle>
      {children && <AlertDescription>{children}</AlertDescription>}
    </Alert>
  );
}

export function Filters({ children }) {
  return <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-3">{children}</div>;
}

export function Select({ label, value, onChange, options, any = "All", disabled = false }) {
  const id = `ops-${label.toLowerCase().replace(/[^a-z]+/g, "-")}`;
  return (
    <div className="tw:grid tw:gap-1">
      <Label htmlFor={id} className="tw:text-sm">{label}</Label>
      <NativeSelect id={id} value={value ?? ""} disabled={disabled} onChange={(e) => onChange(e.target.value || null)}>
        {any !== null && <NativeSelectOption value="">{any}</NativeSelectOption>}
        {options.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
      </NativeSelect>
    </div>
  );
}

export function Search({ label = "Search", value, onChange, placeholder }) {
  const [text, setText] = useState(value ?? "");
  // a value the page changes (cleared filters, a new search) replaces the typed words, so the debounce below never
  // sends the old words back
  const [seen, setSeen] = useState(value);
  if (value !== seen) { setSeen(value); setText(value ?? ""); }
  useEffect(() => { const t = setTimeout(() => { if (text !== (value ?? "")) onChange(text); }, 350); return () => clearTimeout(t); }, [text, value, onChange]);
  return (
    <div className="tw:grid tw:min-w-[220px] tw:gap-1">
      <Label htmlFor="ops-search" className="tw:text-sm">{label}</Label>
      <Input id="ops-search" type="search" className={TAP} value={text} placeholder={placeholder} onChange={(e) => setText(e.target.value)} />
    </div>
  );
}

export function Pager({ total, offset = 0, onChange, pageSize = PAGE }) {
  if (!total) return null;
  if (total <= pageSize && offset === 0) return <Muted>{formatCount(total)} shown</Muted>;
  const last = Math.min(offset + pageSize, total);
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
      <Muted>{offset >= total ? `Nothing on this page, ${formatCount(total)} in all` : `Showing ${formatCount(offset + 1)} to ${formatCount(last)} of ${formatCount(total)}`}</Muted>
      <span className="tw:flex tw:gap-2">
        <Button type="button" variant="outline" size="sm" className={TAP} disabled={offset === 0} onClick={() => onChange(Math.max(0, offset - pageSize))}>Previous</Button>
        <Button type="button" variant="outline" size="sm" className={TAP} disabled={last >= total} onClick={() => onChange(offset + pageSize)}>Next</Button>
      </span>
    </div>
  );
}

// columns: [header, (row) => cell, align]; onRow opens the row (keyboard: Enter or Space, with a visible focus ring)
export function DataTable({ columns, rows, empty, onRow, loading, error, rowKey = (r) => r.id }) {
  if (error) return <Muted role="status">Results are unavailable. Try again.</Muted>;
  if (loading) return <Muted role="status">Loading</Muted>;
  if (!rows?.length) return <Muted>{empty}</Muted>;
  return (
    <div className="tw:overflow-x-auto">
      <Table>
        <TableHeader><TableRow>{columns.map(([h, , align], i) => <TableHead key={i} className={align === "num" ? "tw:text-right" : ""}>{h}</TableHead>)}</TableRow></TableHeader>
        <TableBody>
          {rows.map((r) => (
            <TableRow key={rowKey(r)} className={onRow ? "tw:cursor-pointer tw:focus-visible:outline-2 tw:focus-visible:outline-[var(--zella-primary)] tw:focus-visible:-outline-offset-2" : undefined} onClick={onRow ? () => onRow(r) : undefined}
              tabIndex={onRow ? 0 : undefined} onKeyDown={onRow ? (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); onRow(r); } } : undefined}>
              {columns.map(([, cell, align], i) => <TableCell key={i} className={`tw:whitespace-normal ${align === "num" ? "tw:text-right" : ""}`}>{cell(r)}</TableCell>)}
            </TableRow>
          ))}
        </TableBody>
      </Table>
    </div>
  );
}

export function Facts({ rows, empty = "Not set" }) {
  return (
    <dl className="tw:m-0 tw:grid tw:gap-x-4 tw:gap-y-2 tw:text-sm tw:sm:grid-cols-[minmax(120px,auto)_1fr]">
      {rows.filter(Boolean).map(([k, v]) => (
        <div key={k} className="tw:contents">
          <dt className="tw:text-muted-foreground">{k}</dt>
          <dd className="tw:m-0 tw:min-w-0 tw:[overflow-wrap:anywhere]">{v === null || v === undefined || v === "" ? <span className="tw:text-muted-foreground">{empty}</span> : v}</dd>
        </div>
      ))}
    </dl>
  );
}

export function Metric({ label, value, note, tone }) {
  return (
    <Card className="tw:gap-1 tw:py-4"><CardContent className="tw:px-4">
      <div className="tw:flex tw:items-center tw:gap-1.5 tw:text-sm tw:text-muted-foreground">
        {tone && <span aria-hidden="true" className={`tw:inline-block tw:size-2 tw:rounded-full ${tone === "danger" ? "tw:bg-[var(--zella-danger)]" : "tw:bg-[var(--zella-warning)]"}`} />}{label}
      </div>
      <div className="tw:text-2xl tw:font-semibold">{value}</div>
      {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
    </CardContent></Card>
  );
}

export function AlertList({ alerts, error, onOpen, empty = "Nothing needs attention." }) {
  if (!alerts && error) return <Muted>Alerts are unavailable. Try again.</Muted>;
  if (!alerts) return <Muted role="status">Loading</Muted>;
  if (!alerts.length) return <Muted><Icon name="check_circle" size="sm" /> {empty}</Muted>;
  return (
    <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
      {alerts.map((a, i) => (
        <li key={a.alert_id ?? `${a.kind ?? a.title}-${i}`} className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3">
          <div className="tw:min-w-0">
            <div className="tw:flex tw:items-center tw:gap-2 tw:font-medium"><Pill tone={a.severity === "urgent" ? "danger" : "warning"}>{a.severity === "urgent" ? "Urgent" : "Warning"}</Pill>{a.title}</div>
            <div className="tw:text-sm tw:text-muted-foreground">{a.detail}</div>
          </div>
          {onOpen && a.link && <Button type="button" variant="outline" size="sm" className={TAP} onClick={() => onOpen(a)}>Open</Button>}
        </li>
      ))}
    </ul>
  );
}

// headings inside a side sheet
export const SubHead = ({ children }) => <h3 className="tw:m-0 tw:mt-2 tw:text-sm tw:font-semibold">{children}</h3>;

// a short time line (runs, changes)
export function Timeline({ items }) {
  return (
    <ol className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:pl-5 tw:text-sm">
      {items.map(([key, head, sub]) => <li key={key}><div className="tw:font-medium">{head}</div>{sub && <div className="tw:text-muted-foreground">{sub}</div>}</li>)}
    </ol>
  );
}

// A reason before a recorded change (the kit form of ui/ConfirmPopup's ReasonConfirm: the same 3 to 300 characters and
// the same words). onConfirm(reason) runs it; a refusal stays in the dialog in words and nothing is closed.
export function ReasonDialog({ title, description, children, confirmLabel, danger = false, onClose, onConfirm }) {
  const [reason, setReason] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  async function confirm() {
    if (reason.trim().length < 3) { setError("Give a short reason (it goes in the audit log)."); return; }
    setBusy(true);
    try { await onConfirm(reason.trim()); onClose(); } catch (e) { setError(friendlyError(e) || "Something went wrong."); } finally { setBusy(false); }
  }
  return (
    <Dialog open onOpenChange={(o) => !o && !busy && onClose()}>
      <DialogContent>
        <DialogHeader><DialogTitle>{title}</DialogTitle>{description && <DialogDescription>{description}</DialogDescription>}</DialogHeader>
        {children && <div className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">{children}</div>}
        <div className="tw:grid tw:gap-2">
          <Label htmlFor="ops-reason">Reason</Label>
          <Textarea id="ops-reason" rows={2} maxLength={300} value={reason} onChange={(e) => { setReason(e.target.value); setError(""); }}
            aria-invalid={error ? true : undefined} aria-describedby={error ? "ops-reason-error" : "ops-reason-hint"} placeholder="Why you're doing this" />
          <span id="ops-reason-hint" className="tw:text-xs tw:text-muted-foreground">It goes in the audit log with your name.</span>
          {error && <p id="ops-reason-error" role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
        </div>
        <DialogFooter>
          <Button type="button" variant="outline" className={TAP} disabled={busy} onClick={onClose}>Go back</Button>
          <Button type="button" variant={danger ? "destructive" : "default"} className={TAP} disabled={busy} onClick={confirm}>{busy ? "Working" : confirmLabel}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

// a side sheet for one automation, run or template
export function Side({ title, description, onClose, children }) {
  return (
    <Sheet open onOpenChange={(o) => !o && onClose()}>
      <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-xl">
        <SheetHeader><SheetTitle>{title}</SheetTitle>{description && <SheetDescription>{description}</SheetDescription>}</SheetHeader>
        <div className="tw:flex tw:flex-col tw:gap-4 tw:px-4 tw:pb-6">{children}</div>
      </SheetContent>
    </Sheet>
  );
}
