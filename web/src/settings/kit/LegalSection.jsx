// Settings, Legal (owner, 20 Dec 2026: one Legal page): each document with its versions, its status (draft, in
// review, published, retired) and its next step on one screen, then call recording and its consent wording. Read
// with legal_list; drafts saved with legal_save and moved with legal_transition (legal.manage, checked again by the
// server; publishing asks the admin to confirm the text was reviewed and to type PUBLISH). Businesses accept a version
// themselves; nobody is ever marked as having accepted anything.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { cn } from "@/lib/utils";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { Confirm, useAsync, useForm, when } from "../SettingsKit";
import { fromZoneInputKeeping, toZoneInput, viewerZone, zoneName } from "../../lib/time";
import RecordingPolicy from "../panels/RecordingPolicy";
import { Loaded, SettingsCard, SettingsField, TAP } from "./SettingsParts.jsx";
import { can } from "./canDo.js";
import { LEGAL_KINDS, LEGAL_LABELS, LEGAL_STEPS, NEXT_STEPS, legalAcceptanceText, legalSummary } from "./legal.js";

const call = (action, payload) => callOwnerFunction(action, payload);
// datetime-local fields on the viewer's own clock (AA23); each editor keeps the zone it was opened in
const localInput = (v, zone) => toZoneInput(v, zone);
const fromLocalKeeping = (v, zone, original) => fromZoneInputKeeping(v, zone, original);
const yourClock = (zone) => `In your time zone, ${zoneName(zone)}.`;

export default function LegalSection({ me }) {
  const state = useAsync(() => call("legal_list"), []);
  const [edit, setEdit] = useState(null);
  const [move, setMove] = useState(null);
  // each opened draft is a new editor (keyed by seq): useForm seeds only once, so a reused one would keep the first draft
  const opened = useRef(0);
  const manage = can(me, "legal.manage");
  const startNew = (kind = "terms") => setEdit({ seq: ++opened.current, zone: viewerZone(), kind, version: "1.0", title: LEGAL_LABELS[kind], body: "", requiresAcceptance: true, effectiveAt: "" });
  const editDraft = (x) => { const zone = viewerZone(); setEdit({ seq: ++opened.current, zone, id: x.id, kind: x.kind, version: x.version, title: x.title, body: x.body, requiresAcceptance: x.requires_acceptance, effectiveAt: localInput(x.effective_at, zone), original: x.effective_at }); };
  return (
    <>
      <Loaded state={state}>{(d) => {
        const sum = legalSummary(d.docs);
        return (
          <>
            <Alert><Icon name="gavel" size="sm" />
              <AlertTitle>{sum.published ? `${sum.published} published` : "Nothing is published yet"}{sum.waiting ? `, ${sum.waiting} waiting for review` : ""}</AlertTitle>
              <AlertDescription>Publishing asks you to confirm the text was reviewed, for example by your lawyer. Businesses accept a version themselves; no one is marked as accepted automatically.
                {!manage && " Your admin role can see the documents but not change them."}</AlertDescription></Alert>
            {edit && <LegalEditor key={edit.seq} edit={edit} onClose={() => setEdit(null)} onSaved={() => { setEdit(null); state.reload(); }} />}
            {LEGAL_KINDS.filter((k) => d.docs.some((x) => x.kind === k)).map((kind) => (
              <SettingsCard key={kind} title={LEGAL_LABELS[kind]} description={legalAcceptanceText(d.docs, kind)}>
                {d.docs.filter((x) => x.kind === kind).map((x) => (
                  <SettingsField key={x.id} label={`Version ${x.version}`} description={`${x.title}. Changed ${when(x.updated_at ?? x.created_at)}.${x.effective_at ? ` In effect from ${when(x.effective_at)}.` : ""} ${x.requires_acceptance ? `Accepted by ${x.acceptances} ${x.acceptances === 1 ? "business" : "businesses"}.` : ""}`}>
                    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
                      <Steps at={x.status} />
                      {manage && (
                        <div className="tw:flex tw:flex-wrap tw:gap-1">
                          {x.status === "draft" && <Button type="button" variant="ghost" size="sm" className={TAP} onClick={() => editDraft(x)}>Edit</Button>}
                          {(NEXT_STEPS[x.status] ?? []).map(([to, label]) => (
                            <Button key={to} type="button" variant={to === "published" ? "default" : "outline"} size="sm" className={TAP} onClick={() => setMove({ doc: x, to, label })}>{label}</Button>
                          ))}
                        </div>
                      )}
                    </div>
                  </SettingsField>
                ))}
              </SettingsCard>
            ))}
            {LEGAL_KINDS.some((k) => !d.docs.some((x) => x.kind === k)) && (
              <SettingsCard title="Not written yet" description="Each starts as a draft.">
                {LEGAL_KINDS.filter((k) => !d.docs.some((x) => x.kind === k)).map((k) => (
                  <SettingsField key={k} inline label={LEGAL_LABELS[k]}>
                    {manage ? <Button type="button" variant="outline" size="sm" className={TAP} onClick={() => startNew(k)}>Start a draft</Button> : <span className="tw:text-sm tw:text-muted-foreground">None</span>}
                  </SettingsField>
                ))}
              </SettingsCard>
            )}
            {manage && <div><Button type="button" variant="outline" className={TAP} onClick={() => startNew()}><Icon name="add" size="sm" /> New version of a document</Button></div>}
          </>
        );
      }}</Loaded>
      <SettingsCard title="Call recording and consent" description="What the AI receptionist says before a call is recorded, in English and Spanish. Recording stays off for every business until a Zella Voice owner records legal approval of the wording.">
        <div className="tw:py-2"><RecordingPolicy me={me} /></div>
      </SettingsCard>
      {move && <Confirm title={`${move.label}: ${LEGAL_LABELS[move.doc.kind]} ${move.doc.version}?`} confirmLabel={move.label} word={move.to === "published" ? "PUBLISH" : undefined}
        onClose={() => setMove(null)} onConfirm={async () => { await call("legal_transition", { id: move.doc.id, to: move.to, confirmReviewed: move.to === "published" }); state.reload(); }}>
        {move.to === "published" ? "Confirm the text has been reviewed (for example by your lawyer). Businesses will see it; if acceptance is required they'll be asked to accept it themselves. Publishing retires the version before it." : "The status changes and the change is in the audit log."}
      </Confirm>}
    </>
  );
}

function Steps({ at }) {
  return (
    <ol className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-1 tw:p-0 tw:text-xs" aria-label="Status">
      {LEGAL_STEPS.map(([key, label], i) => (
        <li key={key} aria-current={key === at ? "step" : undefined}
          className={cn("tw:list-none tw:rounded-full tw:px-2 tw:py-0.5", key === at ? "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)]" : "tw:text-muted-foreground")}>
          {i > 0 && <span aria-hidden="true" className="tw:mr-1">›</span>}{label}
        </li>
      ))}
    </ol>
  );
}

function LegalEditor({ edit, onClose, onSaved }) {
  const form = useForm(edit);
  const v = form.values;
  // it opens above the documents, away from the button that opened it: focus moves to its heading, in view
  const heading = useRef(null);
  useEffect(() => { heading.current?.focus(); heading.current?.scrollIntoView?.({ block: "start" }); }, [edit]);
  return (
    <Card>
      <CardHeader><CardTitle><h2 ref={heading} tabIndex={-1} className="tw:m-0 tw:text-base tw:font-semibold">{edit.id ? "Edit draft" : "New draft"}</h2></CardTitle></CardHeader>
      <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
        <div className="tw:grid tw:gap-2"><Label htmlFor="lg-kind">Document</Label>
          <NativeSelect id="lg-kind" className={TAP} value={v.kind} disabled={Boolean(edit.id)} onChange={(e) => form.setValues({ ...v, kind: e.target.value, title: LEGAL_LABELS[e.target.value] })}>
            {LEGAL_KINDS.map((k) => <NativeSelectOption key={k} value={k}>{LEGAL_LABELS[k]}</NativeSelectOption>)}</NativeSelect></div>
        <div className="tw:grid tw:gap-2"><Label htmlFor="lg-ver">Version</Label><Input id="lg-ver" className={TAP} value={v.version} onChange={form.set("version")} disabled={Boolean(edit.id)} /></div>
        <div className="tw:grid tw:gap-2"><Label htmlFor="lg-title">Title</Label><Input id="lg-title" className={TAP} value={v.title} onChange={form.set("title")} /></div>
        <div className="tw:grid tw:gap-2"><Label htmlFor="lg-eff">In effect from</Label><Input id="lg-eff" type="datetime-local" className={TAP} value={v.effectiveAt} onChange={form.set("effectiveAt")} />
          <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{yourClock(edit.zone)}</p></div>
        <div className={`tw:flex tw:items-center tw:gap-2 tw:sm:col-span-2 ${TAP}`}>
          <Checkbox id="lg-acc" checked={v.requiresAcceptance} onCheckedChange={(c) => form.set("requiresAcceptance")(c === true)} />
          <Label htmlFor="lg-acc">Business owners must accept this version</Label></div>
        <div className="tw:grid tw:gap-2 tw:sm:col-span-2"><Label htmlFor="lg-body">Text</Label><Textarea id="lg-body" rows={14} value={v.body} onChange={form.set("body")} /></div>
      </CardContent>
      <CardFooter className="tw:flex-wrap tw:gap-2">
        <p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:text-xs tw:text-muted-foreground">{form.status.error ? <span role="alert" className="tw:text-destructive">{form.status.error}</span> : "A draft is seen only by admins until it is published."}</p>
        <Button type="button" variant="ghost" className={TAP} onClick={() => { form.cancel(); onClose(); }}>Cancel</Button>
        <Button type="button" className={TAP} disabled={form.busy} onClick={() => form.save(async (x) => {
          const { zone, original, seq: _seq, ...rest } = x;   // seq only keys the editor
          await call("legal_save", { ...rest, effectiveAt: fromLocalKeeping(rest.effectiveAt, zone, original) });
          onSaved();
        })}>{form.busy ? "Saving…" : "Save draft"}</Button>
      </CardFooter>
    </Card>
  );
}
