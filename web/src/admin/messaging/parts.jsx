// Small shared pieces of the Messaging page (UI Kit): a card heading, a number tile, a row of filter chips, a pager,
// a reason dialog and a side sheet.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Textarea } from "@/components/ui/textarea";
import { EmptyValue, friendlyError } from "../adminOps.jsx";
import { reasonError } from "./messagingKit.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

export const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;

export function Stat({ label, value, note, tone }) {
  const color = tone === "danger" ? "tw:text-[var(--zella-danger)]" : tone === "warning" ? "tw:text-[var(--zella-warning)]" : "";
  return (
    <Card className="tw:gap-1 tw:py-4">
      <CardContent className="tw:px-4">
        <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
        <div className={`tw:text-2xl tw:font-semibold ${color}`}>{value}</div>
        {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
      </CardContent>
    </Card>
  );
}

export function Chips({ label, chips, value, onChange }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-2">
      {chips.map(([k, t]) => (
        <Button key={k} type="button" variant={value === k ? "secondary" : "ghost"} size="sm" className={TAP} aria-pressed={value === k} onClick={() => onChange(k)}>{t}</Button>
      ))}
    </div>
  );
}

export function Pager({ total, offset, size, onChange }) {
  if (!Number.isSafeInteger(total) || total <= size) return null;
  const n = (v) => v.toLocaleString("en-US");
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">
      <span>{n(offset + 1)} to {n(Math.min(offset + size, total))} of {n(total)}</span>
      <span className="tw:flex tw:gap-2">
        <Button variant="outline" size="sm" className={TAP} disabled={offset === 0} onClick={() => onChange(Math.max(0, offset - size))}>Previous</Button>
        <Button variant="outline" size="sm" className={TAP} disabled={offset + size >= total} onClick={() => onChange(offset + size)}>Next</Button>
      </span>
    </div>
  );
}

// A reason before an action that is recorded (Send again, Save as new version). onConfirm(reason) runs it; a refusal
// stays in the dialog in words and nothing is closed.
export function ReasonDialog({ open, title, children, confirmLabel, onClose, onConfirm }) {
  const [reason, setReason] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  async function confirm() {
    const p = reasonError(reason);
    setError(p);
    if (p) return;
    setBusy(true);
    try { await onConfirm(reason.trim()); setReason(""); onClose(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }
  return (
    <Dialog open={open} onOpenChange={(o) => !o && !busy && onClose()}>
      <DialogContent>
        <DialogHeader><DialogTitle>{title}</DialogTitle>{children && <DialogDescription asChild><div>{children}</div></DialogDescription>}</DialogHeader>
        <div className="tw:grid tw:gap-2">
          <Label htmlFor="msg-reason">Reason</Label>
          <Textarea id="msg-reason" rows={2} maxLength={300} value={reason} onChange={(e) => { setReason(e.target.value); setError(""); }}
            aria-invalid={error ? true : undefined} aria-describedby={error ? "msg-reason-error" : "msg-reason-hint"} placeholder="Why you're doing this" />
          <span id="msg-reason-hint" className="tw:text-xs tw:text-muted-foreground">It goes in the activity log with your name.</span>
          {error && <p id="msg-reason-error" role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
        </div>
        <DialogFooter>
          <Button variant="outline" className={TAP} disabled={busy} onClick={onClose}>Go back</Button>
          <Button className={TAP} disabled={busy} onClick={confirm}>{busy ? "Working" : confirmLabel}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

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

export function Facts({ rows }) {
  return (
    <dl className="tw:m-0 tw:grid tw:gap-2 tw:text-sm tw:sm:grid-cols-[minmax(120px,auto)_1fr]">
      {rows.filter(Boolean).map(([k, v]) => (
        <div key={k} className="tw:contents">
          <dt className="tw:text-muted-foreground">{k}</dt>
          <dd className="tw:m-0 tw:min-w-0 tw:break-words">{v === null || v === undefined || v === "" ? <EmptyValue /> : v}</dd>
        </div>
      ))}
    </dl>
  );
}
