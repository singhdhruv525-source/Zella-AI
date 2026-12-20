// The Industries pages' dialogs and the safety lines card (owner approved mock-up of 20 Dec 2026; owner's answers: a
// Zella Voice owner changes launch status and safety lines, each with a reason, and a regulated industry also needs the
// legal review tick). The database decides who may (an owner) and refuses a stale change; these only collect the input
// and say the answer in words.
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";
import { callOwnerFunction } from "../../wizard/api";
import { friendlyError } from "../adminOps.jsx";
import { launchChoices, launchWords, safetyCount, safetyWords } from "./industries.js";

const REASON_MIN = 10, REASON_MAX = 500;
const reasonProblem = (r) => (r.trim().length < REASON_MIN || r.trim().length > REASON_MAX ? `Give a reason of ${REASON_MIN} to ${REASON_MAX} characters.` : "");

export function NewIndustryDialog({ industries, onClose, onCreated }) {
  const [f, setF] = useState({ name: "", description: "", copyFromId: "" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const create = async (e) => {
    e.preventDefault();
    setBusy(true); setError("");
    try { onCreated(await callOwnerFunction("industry_create", f)); }
    catch (err) { setError(friendlyError(err)); }
    finally { setBusy(false); }
  };
  return (
    <Dialog open onOpenChange={(o) => { if (!o && !busy) onClose(); }}>
      <DialogContent className="zv tw:sm:max-w-lg">
        <form onSubmit={create} className="tw:flex tw:flex-col tw:gap-4">
          <DialogHeader><DialogTitle>New industry</DialogTitle>
            <DialogDescription>Start from an existing industry's words and modules, then adjust them. A new industry starts not launched and sensitive.</DialogDescription></DialogHeader>
          <fieldset disabled={busy} className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:border-0 tw:p-0">
            <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ni-name">Industry name</Label>
              <Input id="ni-name" required value={f.name} placeholder="For example Cleaning Services" onChange={(e) => setF({ ...f, name: e.target.value })} className="tw:min-h-[var(--zella-tap-min)]" /></div>
            <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ni-copy">Copy setup from</Label>
              <NativeSelect id="ni-copy" value={f.copyFromId} onChange={(e) => setF({ ...f, copyFromId: e.target.value })}>
                <NativeSelectOption value="">Start empty</NativeSelectOption>
                {industries.map((i) => <NativeSelectOption key={i.id} value={i.id}>{i.name}</NativeSelectOption>)}
              </NativeSelect></div>
            <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ni-desc">Description</Label>
              <Input id="ni-desc" value={f.description} onChange={(e) => setF({ ...f, description: e.target.value })} className="tw:min-h-[var(--zella-tap-min)]" /></div>
          </fieldset>
          {error && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{error}</p>}
          <DialogFooter>
            <Button type="button" variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={busy} onClick={onClose}>Cancel</Button>
            <Button type="submit" className="tw:min-h-[var(--zella-tap-min)]" disabled={busy || !f.name.trim()}>{busy ? "Creating" : "Create industry"}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}

export function LaunchDialog({ industry, onClose, onDone }) {
  const c = launchChoices(industry);
  const [to, setTo] = useState(c.current ?? "not_launched");
  const [legal, setLegal] = useState(false);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const legalNeeded = c.needsLegal(to);
  const unchanged = to === c.current;
  const submit = async () => {
    const r = reasonProblem(reason);
    if (r) return setError(r);
    if (legalNeeded && !legal) return setError(`Tick that legal review is done for ${industry.name}.`);
    setBusy(true); setError("");
    try {
      const d = await callOwnerFunction("industry_status_set", { industryId: industry.id, launchState: to, expectedLaunchState: c.current, reason: reason.trim(), legalReview: legal });
      onDone(d?.launch_state ?? to);
    } catch (e) { setError(friendlyError(e)); }
    finally { setBusy(false); }
  };
  return (
    <Dialog open onOpenChange={(o) => { if (!o && !busy) onClose(); }}>
      <DialogContent className="zv tw:sm:max-w-lg">
        <DialogHeader><DialogTitle>Change {industry.name}'s launch status</DialogTitle>
          <DialogDescription>Now: {launchWords(c.current).word}. Only a Zella Voice owner changes this. Recorded in Audit logs with your reason. Businesses already in it keep working.</DialogDescription></DialogHeader>
        <fieldset disabled={busy} className="tw:m-0 tw:flex tw:flex-col tw:gap-4 tw:border-0 tw:p-0">
          <RadioGroup value={to} onValueChange={setTo} aria-label="Launch status" className="tw:gap-0">
            {c.choices.map((x) => (
              <label key={x.value} htmlFor={`ls-${x.value}`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:py-2">
                <RadioGroupItem id={`ls-${x.value}`} value={x.value} className="tw:mt-1" />
                <span><span className="tw:font-medium">{x.label}{x.value === c.current ? " (now)" : ""}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{x.detail}</span></span>
              </label>
            ))}
          </RadioGroup>
          {legalNeeded && (
            <label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:gap-3 tw:text-sm">
              <Checkbox className="tw:mt-0.5" checked={legal} onCheckedChange={(v) => setLegal(v === true)} />
              <span>Legal review of calling, texting and recording for {industry.name} is done. (Needed for a regulated industry.)</span>
            </label>
          )}
          <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ls-why">Reason</Label>
            <Textarea id="ls-why" rows={2} maxLength={REASON_MAX} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Why the status changes" /></div>
        </fieldset>
        {error && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{error}</p>}
        <DialogFooter>
          <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={busy} onClick={onClose}>Cancel</Button>
          <Button className="tw:min-h-[var(--zella-tap-min)]" disabled={busy || unchanged} onClick={submit}>{busy ? "Changing" : `Change to ${launchWords(to).word}`}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

// Safety lines: what the AI receptionist must never say or do in this industry. Everyone who opens the page reads
// them; only a Zella Voice owner saves them (the database checks), with a reason, and for a regulated industry the
// legal review tick. A save over lines someone else changed meanwhile is refused (the version read is sent back).
export function SafetyLines({ industry, owner }) {
  const [read, setRead] = useState({ loading: true });
  const [tick, setTick] = useState(0);
  const [lines, setLines] = useState("");
  const [legal, setLegal] = useState(false);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState({ text: "", bad: false });
  useEffect(() => {
    let live = true;
    callOwnerFunction("industry_safety_get", { industryId: industry.id })
      .then((d) => { if (!live) return; if (typeof d?.lines !== "string") throw new Error("unreadable"); setRead({ data: d }); setLines(d.lines); })
      .catch((e) => live && setRead({ error: e?.status === 403 ? "Safety lines aren't readable with your role." : "Safety lines couldn't be read just now. Nothing was changed." }));
    return () => { live = false; };
  }, [industry.id, tick]);
  const d = read.data;
  const canEdit = owner && d?.can_edit !== false;
  const changed = d && lines !== d.lines;
  const save = async () => {
    if (!lines.trim()) return setMsg({ text: "Safety lines can't be empty.", bad: true });
    const r = reasonProblem(reason);
    if (r) return setMsg({ text: r, bad: true });
    if (industry.regulated && !legal) return setMsg({ text: `Tick that legal review is done for ${industry.name}.`, bad: true });
    setBusy(true); setMsg({ text: "", bad: false });
    try {
      await callOwnerFunction("industry_safety_save", { industryId: industry.id, lines, expectedMd5: d.md5 ?? null, reason: reason.trim(), legalReview: legal });
      setMsg({ text: `Saved. Every ${industry.name} business's next call uses them. Recorded in Audit logs.`, bad: false });
      setReason(""); setLegal(false); setTick((t) => t + 1);
    } catch (e) { setMsg({ text: friendlyError(e), bad: true }); }
    finally { setBusy(false); }
  };
  return (
    <Card>
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Safety lines</h2></CardTitle>
        <CardDescription>What the AI receptionist must never say or do in {industry.name}. Every call uses them.{d ? ` ${safetyWords(safetyCount(d.lines))}.` : ""} Only a Zella Voice owner changes them.</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {read.loading ? <Skeleton className="tw:h-40 tw:w-full" /> : read.error ? (
          <div className="tw:flex tw:flex-col tw:gap-2 tw:text-sm"><p className="tw:m-0">{read.error}</p>
            <div><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => { setRead({ loading: true }); setTick((t) => t + 1); }}>Try again</Button></div></div>
        ) : canEdit ? (
          <fieldset disabled={busy} className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:border-0 tw:p-0">
            <Textarea aria-label={`${industry.name} safety lines`} rows={9} maxLength={4000} value={lines} onChange={(e) => { setLines(e.target.value); setMsg({ text: "", bad: false }); }} />
            {changed && (
              <>
                {industry.regulated && (
                  <label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:gap-3 tw:text-sm">
                    <Checkbox className="tw:mt-0.5" checked={legal} onCheckedChange={(v) => setLegal(v === true)} />
                    <span>Legal review of these lines is done. (Needed for a regulated industry.)</span>
                  </label>
                )}
                <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="sl-why">Reason</Label>
                  <Input id="sl-why" maxLength={REASON_MAX} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Why these lines change" className="tw:min-h-[var(--zella-tap-min)]" /></div>
                <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Saving reaches every {industry.name} business's next call. Recorded in Audit logs with the lines before and after.</p>
                <div className="tw:flex tw:gap-2">
                  <Button className="tw:min-h-[var(--zella-tap-min)]" onClick={save}>{busy ? "Saving" : "Save safety lines"}</Button>
                  <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => { setLines(d.lines); setMsg({ text: "", bad: false }); }}>Discard</Button>
                </div>
              </>
            )}
          </fieldset>
        ) : (
          d.lines.trim() ? <pre className="tw:m-0 tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:font-[family-name:var(--zella-font)] tw:text-sm">{d.lines}</pre>
            : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No safety lines yet.</p>
        )}
        {msg.text && <p role={msg.bad ? "alert" : "status"} className={`tw:m-0 tw:text-sm ${msg.bad ? "tw:text-destructive" : ""}`}>{msg.text}</p>}
      </CardContent>
    </Card>
  );
}
