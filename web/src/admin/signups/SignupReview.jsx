// One signup's review (/signups/<id>), from the owner approved mock-up (21 Dec 2026, KitSignupAdmin) and the shadcn UI
// Kit's detail patterns: section cards on the left, a sticky decision card on the right, side panels (sheet1) to ask for
// changes or decline, and a dialog with the authenticator code to approve (dashboard-modal26: a six digit code; the kit
// has no code slot component here, so one numeric field). Every decision needs a code from the authenticator app
// entered just now: the server refuses one older than 5 minutes (FRESH_CODE_REQUIRED). Approving needs the AI model for
// this business (D-337) from the server's approved list. Reading needs businesses.view; deciding a Zella Voice owner.
import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Skeleton } from "@/components/ui/skeleton";
import { Spinner } from "@/components/ui/spinner";
import { Textarea } from "@/components/ui/textarea";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { viewerZone } from "../../lib/time";
import { EMPTY } from "../../lib/format";
import { usTime } from "../../signup/signupModel";
import {
  APPROVE_CHECKS, NOTE_MAX, changeOptions, changesProblem, checksDone, codeOf, declineOptions, declineProblem, decidedElsewhere, jobRows, modelLabel,
  modelOptions, money, needsFreshCode, planWords, refundWords, signupRefusal, statusBadge, stepBadge, validCode, waitBadge,
  AUTO_BADGE, ID_CHECK_BADGE, holdBadge, holdLine,
} from "./signups.js";
import { decideSignup, getSignup } from "./signupsApi.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const dash = (v) => (v === null || v === undefined || v === "" ? EMPTY : v);
const ID_WORDS = { pending_review: ["warning", "Waiting on the Verification desk"], verified: ["success", "Verified"], rejected: ["danger", "Rejected, a new photo asked"] };
const PHONE_WORDS = { new: "A new local number", keep: "Keep my number and forward calls" };
const CARRIER = { verizon: "Verizon", att: "AT&T", tmobile: "T-Mobile", other: "Another phone company" };

function Section({ title, rows, children }) {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>{title}</CardTitle></CardHeader>
      <CardContent>
        {rows ? (
          <dl className="tw:m-0 tw:grid tw:gap-2 tw:text-sm">
            {rows.map(([k, v]) => <div key={k} className="tw:grid tw:gap-1 tw:sm:grid-cols-[160px_minmax(0,1fr)] tw:sm:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0 tw:break-words">{dash(v)}</dd></div>)}
          </dl>
        ) : null}
        {children}
      </CardContent>
    </Card>
  );
}

// the authenticator code: six digits, typed or pasted (the kit's verification dialog, one field)
function CodeField({ id, value, onChange, disabled }) {
  return (
    <Field>
      <FieldLabel htmlFor={id}>Code from your authenticator app</FieldLabel>
      <Input id={id} value={value} onChange={(e) => onChange(e.target.value.replace(/\D/g, "").slice(0, 6))} disabled={disabled}
        inputMode="numeric" autoComplete="one-time-code" maxLength={6} placeholder="6 digits"
        className="tw:h-14 tw:text-center tw:text-2xl tw:font-semibold tw:tracking-[0.4em]" />
      <FieldDescription>Every decision needs a new code. Codes change every 30 seconds.</FieldDescription>
    </Field>
  );
}

function IdCard({ doc, canOpen }) {
  const [state, setState] = useState({ busy: false, error: "", url: "" });
  if (!doc) return <Section title="Photo ID"><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No photo ID was sent.</p></Section>;
  const [tone, label] = ID_WORDS[doc.status] ?? ["neutral", "Unknown"];
  // the picture opens in a new tab through the Verification desk's one minute link (document_view, recorded)
  async function open() {
    if (state.busy) return;
    setState({ busy: true, error: "", url: "" });
    const tab = window.open("", "_blank");
    try {
      const { url } = await callOwnerFunction("document_view", { documentId: doc.id });
      if (tab) { tab.opener = null; tab.location.href = url; setState({ busy: false, error: "", url: "" }); } else setState({ busy: false, error: "", url });
    } catch (e) {
      tab?.close();
      setState({ busy: false, error: e?.message || "We couldn't open the photo. Try again.", url: "" });
    }
  }
  return (
    <Card className="tw:gap-3">
      <CardHeader>
        <CardTitle>Photo ID</CardTitle>
        <CardDescription>Sent {usTime(doc.uploaded_at, viewerZone()) ?? EMPTY}. It opens for a minute, and each opening is recorded.</CardDescription>
        {canOpen ? <CardAction><Button variant="outline" className={TAP} onClick={open} disabled={state.busy}><Icon name="open_in_new" size="sm" />{state.busy ? "Opening" : "Open"}</Button></CardAction> : null}
      </CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        <span><StatusBadge tone={tone}>{label}</StatusBadge></span>
        {doc.note ? <p className="tw:m-0 tw:text-muted-foreground">Note: {doc.note}</p> : null}
        {canOpen ? null : <p className="tw:m-0 tw:text-muted-foreground">Opening the photo needs the same access as the Verification desk (managing businesses).</p>}
        {state.url ? <a href={state.url} target="_blank" rel="noreferrer noopener" className="tw:underline">Open the photo</a> : null}
        {state.error ? <p role="alert" className="tw:m-0 tw:text-[var(--zella-danger)]">{state.error}</p> : null}
      </CardContent>
    </Card>
  );
}

function ProvisionPanel({ name, job, decision, models }) {
  const rows = jobRows(job);
  const done = rows.filter((r) => r.state === "done").length;
  const model = job?.ai_model_default ? modelLabel(models, "default") : modelLabel(models, job?.ai_model) || job?.ai_model;
  return (
    <Card className="tw:gap-3">
      <CardHeader>
        <CardTitle>Setting up {name}</CardTitle>
        <CardDescription>Approved {usTime(decision?.decided_at, viewerZone()) ?? ""}. Every step runs on its own, in this order. {done} of {rows.length} done.{model ? ` AI model: ${model}.` : ""}</CardDescription>
        <CardAction><StatusBadge tone={job?.status === "failed" ? "danger" : job?.status === "done" ? "success" : "neutral"}>{job?.status === "failed" ? "Needs you" : job?.status === "done" ? "Done" : job?.status === "running" ? "Working" : "Waiting to start"}</StatusBadge></CardAction>
      </CardHeader>
      <CardContent>
        <ol className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-0">
          {rows.map((r, i) => {
            const b = stepBadge(r.state);
            return (
              <li key={r.key ?? i} className="tw:grid tw:min-h-[var(--zella-tap-min)] tw:grid-cols-[auto_minmax(0,1fr)_auto] tw:items-center tw:gap-3 tw:px-4 tw:py-3">
                <span className="tw:grid tw:size-9 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"><Icon name={r.state === "done" ? "check" : r.icon} size="sm" /></span>
                <span className="tw:min-w-0"><span className="tw:block tw:font-medium">{i + 1}. {r.title}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{r.detail}</span>{r.error ? <span className="tw:mt-1 tw:block tw:text-sm tw:text-[var(--zella-danger)]">{r.error}</span> : null}</span>
                <StatusBadge tone={b.tone}>{r.state === "working" ? <><Spinner />{b.label}</> : b.label}</StatusBadge>
              </li>
            );
          })}
        </ol>
      </CardContent>
      <CardFooter className="tw:text-sm tw:text-muted-foreground">The steps start when setup on approval is turned on. The owner sees "Ava is getting ready" until every step is done.</CardFooter>
    </Card>
  );
}

function Decided({ d, refund, models, job, hold }) {
  const words = d.decision === "approved" && d.automatic
    ? `Approved automatically ${usTime(d.decided_at, viewerZone()) ?? ""}: every check passed. AI model: the platform default. Check the ID photo.`
    : d.decision === "approved"
    ? `Approved${d.by_me ? " by you" : ""} ${usTime(d.decided_at, viewerZone()) ?? ""}, with an authenticator code. AI model: ${job?.ai_model_default ? modelLabel(models, "default") : modelLabel(models, job?.ai_model) || dash(job?.ai_model)}.`
    : d.decision === "declined" ? `Declined${d.by_me ? " by you" : ""} ${usTime(d.decided_at, viewerZone()) ?? ""}.`
      : `Changes asked${d.by_me ? " by you" : ""} ${usTime(d.decided_at, viewerZone()) ?? ""}. The signup waits until the business sends it back.`;
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Decision</CardTitle><CardDescription>{words}</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        {d.reason ? <p className="tw:m-0"><span className="tw:text-muted-foreground">{d.decision === "approved" ? "Note: " : d.decision === "declined" ? "Reason sent: " : "Note sent: "}</span>{d.reason}</p> : null}
        {d.decision === "changes_requested" && Array.isArray(d.changes?.items) ? (
          <ul className="tw:m-0 tw:list-disc tw:pl-5">{d.changes.items.map((x, i) => <li key={i}>{x.words ?? x.code}</li>)}</ul>
        ) : null}
        {d.decision === "declined" ? <p className="tw:m-0">{hold ? holdLine(hold) : refundWords(refund)}</p> : null}
      </CardContent>
    </Card>
  );
}

export function SignupReview({ id, onBack, onOpenBusiness }) {
  const [data, setData] = useState(null);
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(true);
  const [tick, setTick] = useState(0);
  const [notice, setNotice] = useState("");
  const [checks, setChecks] = useState({});
  const [model, setModel] = useState("");
  const [panel, setPanel] = useState(null);   // "approve" | "changes" | "decline"
  const [picked, setPicked] = useState([]);           // the changes ticked (codes from the server's list)
  const [declineCode, setDeclineCode] = useState("");  // the decline reason chosen
  const [text, setText] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const request = useRef(0);

  useEffect(() => {
    const mine = ++request.current;   // loading starts true and reload() sets it again (one review per id: keyed by the page)
    getSignup(id).then((d) => { if (mine === request.current) { setData(d); setError(null); setLoading(false); } })
      .catch((e) => { if (mine === request.current) { setError(e); setLoading(false); } });
  }, [id, tick]);
  const reload = useCallback(() => { setLoading(true); setTick((n) => n + 1); }, []);
  const openPanel = (p) => { setPanel(p); setCode(""); setProblem(""); if (p !== "approve") { setText(""); setPicked([]); setDeclineCode(""); } };
  const close = () => { if (!busy) { setPanel(null); setCode(""); setProblem(""); } };

  async function decide(decision, extra) {
    if (busy) return;
    setBusy(true); setProblem("");
    try {
      const a = await decideSignup({ id, decision, code, ...extra });
      setPanel(null); setCode("");
      setNotice(a?.changed === false ? "This signup already had that decision. Nothing was changed."
        : decision === "approve" ? "Approved. The setup job is waiting to start." : decision === "decline" ? "Declined. The full refund has started." : "Changes asked. The business was told.");
      reload();
    } catch (e) {
      if (needsFreshCode(e)) { setCode(""); setProblem("For this decision, enter a new code from your authenticator app."); }
      else if (decidedElsewhere(e)) { setPanel(null); setNotice(signupRefusal(e)); reload(); }
      else if (e?.mfa) { setCode(""); setProblem(e.message || "That code didn't work. Try the newest one."); }   // the code itself (mfa.js words); nothing was sent
      else setProblem(signupRefusal(e));
    } finally { setBusy(false); }
  }

  const back = (
    <Button variant="ghost" className={`tw:-ml-3 ${TAP}`} onClick={onBack}><Icon name="arrow_back" size="sm" />New signups</Button>
  );
  if (!data) {
    const denied = codeOf(error) === "NOT_ALLOWED", missing = codeOf(error) === "NOT_FOUND";
    return (
      <section className="zv">
        {back}
        {loading && !error ? (
          <div role="status" aria-label="Loading the signup" className="tw:mt-4 tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><Skeleton className="tw:h-64" /><Skeleton className="tw:h-64" /></div>
        ) : (
          <Card className="tw:mt-4"><CardContent>
            {denied ? <StateView state="denied" title="You can't see new signups" detail="Your role doesn't include businesses. Ask a Zella Voice owner if you need it." />
              : missing ? <StateView state="empty" title="This signup isn't here" detail="It may not be sent for review yet, or the link is wrong." />
                : <StateView state="error" title="We couldn't load this signup" detail={signupRefusal(error)} onRetry={reload} retrying={loading} />}
          </CardContent></Card>
        )}
      </section>
    );
  }

  const r = data.row ?? {};
  const st = statusBadge(r.status);
  const wait = waitBadge(r.waiting_minutes);
  const zone = viewerZone();
  const options = modelOptions(data.models);
  const chosenModel = options.find((o) => o.value === model && o.selectable);
  const canDecide = Boolean(data.can_decide) && ["submitted", "changes_requested"].includes(r.status);
  const waitingForChanges = r.status === "changes_requested";
  const p = data.plan ?? {}, pay = data.payment ?? {}, rc = data.receptionist ?? {}, ph = data.phone ?? {};
  const teach = Object.entries(data.teach ?? {});
  const approveBlock = !checksDone(checks) ? "Tick the three checks first." : !chosenModel ? "Choose the AI model for this business." : null;

  return (
    <section className="zv">
      <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div>
          {back}
          <h1 className="tw:mt-1 tw:text-[length:var(--zella-text-page)] tw:font-semibold">{r.business_name}</h1>
          <p className="tw:mt-1 tw:mb-0 tw:text-muted-foreground">Submitted {usTime(r.submitted_at, zone) ?? EMPTY}.{r.industry ? ` ${r.industry}.` : ""}</p>
        </div>
        <span className="tw:flex tw:flex-wrap tw:gap-2">{wait ? <StatusBadge tone={wait.tone}>{wait.label}</StatusBadge> : null}
          {r.automatic ? <StatusBadge tone={AUTO_BADGE.tone}>{AUTO_BADGE.label}</StatusBadge> : null}{r.id_to_check ? <StatusBadge tone={ID_CHECK_BADGE.tone}>{ID_CHECK_BADGE.label}</StatusBadge> : null}
          <StatusBadge tone={st.tone}>{st.label}</StatusBadge></span>
      </div>
      {notice ? <Alert className="tw:mb-4" role="status"><Icon name="info" size="sm" /><AlertTitle>{notice}</AlertTitle></Alert> : null}
      {error ? <div className="tw:mb-4"><StateView state="stale" detail={signupRefusal(error)} onRetry={reload} retrying={loading} /></div> : null}
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
        <div className="tw:grid tw:gap-4">
          {data.job ? <ProvisionPanel name={r.business_name} job={data.job} decision={data.decision} models={data.models} /> : null}
          <Section title="Business" rows={[["Name", r.business_name], ["Industry", r.industry], ["Address", data.business?.address], ["Time zone", data.business?.timezone],
            ["Website", data.business?.website], ["Locations", data.business?.locations === "several" ? "Several" : data.business?.locations ? "One" : null], ["Business phone", r.phone_masked]]}>
            {onOpenBusiness && r.business_id ? <Button variant="link" className={`tw:mt-2 tw:px-0 ${TAP}`} onClick={() => onOpenBusiness(r.business_id)}>Open the business record</Button> : null}
          </Section>
          <Section title="Owner" rows={[["Email", r.email_masked ? `${r.email_masked}, confirmed with a code` : null],
            ["Consents", Object.keys(data.owner?.consents ?? {}).length ? `${Object.keys(data.owner.consents).map((k) => ({ terms: "Terms", privacy: "Privacy", calls: "How calls are handled" }[k] ?? k)).join(", ")}` : null]]} />
          <IdCard doc={data.id_document} canOpen={data.can_open_id === true} />
          <Section title="AI receptionist" rows={[["Name and voice", [rc.name, rc.voice].filter(Boolean).join(", ")],
            ["Languages", Array.isArray(rc.languages) ? rc.languages.map((l) => (l === "es" ? "Spanish" : "English")).join(" and ") : null], ["Greeting", rc.greeting],
            ...teach.map(([k, v]) => [k.charAt(0).toUpperCase() + k.slice(1).replace(/_/g, " "), `${typeof v.items === "number" ? `${v.items} ${v.items === 1 ? "item" : "items"}, ` : ""}${v.confirmed ? "confirmed" : "not confirmed yet"}`])]} />
          <Section title="Plan and payment" rows={[["Plan", [planWords(p), money(p.plan_minor)].filter(Boolean).join(", ")], ["Setup fee", money(p.setup_minor)],
            ["Add-ons", Array.isArray(p.addons) && p.addons.length ? p.addons.map((a) => a.name).join(", ") : null],
            ["Held", pay.hold && pay.hold.state !== "captured" ? holdLine(pay.hold) : null],
            ["Paid", pay.paid_minor ? `${money(pay.paid_minor)}${pay.card_last4 ? `, card ending ${pay.card_last4}` : ""}${pay.paid_at ? `, ${usTime(pay.paid_at, zone)}` : ""}` : "Nothing recorded yet"],
            ["Automatic payment", pay.autopay_agreed_at ? `On, agreed ${usTime(pay.autopay_agreed_at, zone)}` : null]]} />
          <Section title="Phone" rows={[["Choice", PHONE_WORDS[ph.choice]], ["Area code", ph.area_code], ["Their number", ph.number_masked], ["Phone company", CARRIER[ph.carrier]],
            ["Zella Voice number", "Bought only after approval"]]} />
          <Section title="Test call" rows={[["Made", data.test_call?.state === "requested" ? `Asked for${data.test_call.at ? `, ${usTime(data.test_call.at, zone)}` : ""}` : "No"], ["Recommended", "Not required"]]} />
        </div>
        <div className="tw:grid tw:h-fit tw:gap-4 tw:lg:sticky tw:lg:top-24">
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Risk flags</CardTitle></CardHeader>
            <CardContent className="tw:text-sm">
              {Array.isArray(data.risk) && data.risk.length ? <span className="tw:flex tw:flex-wrap tw:gap-1">{data.risk.map((f) => <StatusBadge key={f} tone="warning">{f}</StatusBadge>)}</span> : "None found."}
            </CardContent>
          </Card>
          {pay.hold ? (
            <Card className="tw:gap-3">
              <CardHeader><CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">Card hold{holdBadge({ ...pay.hold, hours_left: r.hold?.hours_left }) ? <StatusBadge tone={holdBadge({ ...pay.hold, hours_left: r.hold?.hours_left }).tone}>{holdBadge({ ...pay.hold, hours_left: r.hold?.hours_left }).label}</StatusBadge> : null}</CardTitle>
                <CardDescription>{holdLine(pay.hold)}</CardDescription></CardHeader>
              <CardContent className="tw:grid tw:gap-1 tw:text-sm">
                <p className="tw:m-0"><span className="tw:text-muted-foreground">Decide by: </span>{usTime(pay.hold.deadline, zone) ?? EMPTY}</p>
                <p className="tw:m-0"><span className="tw:text-muted-foreground">Fraud check by Stripe, the payment service: </span>{pay.hold.fraud_check ?? "Not checked"}</p>
                <p className="tw:m-0"><span className="tw:text-muted-foreground">Card from the United States: </span>{pay.hold.card_us ? "Yes" : "No"}</p>
              </CardContent>
            </Card>
          ) : null}
          {data.auto_check && !data.auto_check.approved && !data.auto_check.switch_off && Array.isArray(data.auto_check.reasons) && data.auto_check.reasons.length ? (
            <Card className="tw:gap-3">
              <CardHeader><CardTitle>Why this waits for a person</CardTitle><CardDescription>Automatic approval checked it at Submit.</CardDescription></CardHeader>
              <CardContent className="tw:text-sm"><ul className="tw:m-0 tw:list-disc tw:pl-5">{data.auto_check.reasons.map((x) => <li key={x}>{x}</li>)}</ul></CardContent>
            </Card>
          ) : null}
          {data.auto_check?.free_email ? <p className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="mail" size="sm" />Free email address. A note only; it doesn't block approval.</p> : null}
          {data.decision && r.status !== "submitted" ? <Decided d={data.decision} refund={data.refund} models={data.models} job={data.job} hold={pay.hold} /> : null}
          {canDecide ? (
            <Card>
              <CardHeader><CardTitle>Decision</CardTitle>
                <CardDescription>{waitingForChanges ? "Waiting for the business to make the changes asked. You can still decline." : "Approving charges the card hold, then starts the setup: the number, Ava, the go live checks. Nothing is bought before you approve. Declining releases the hold."}</CardDescription></CardHeader>
              {waitingForChanges ? null : (
                <>
                  <CardContent className="tw:grid tw:gap-2 tw:text-sm">
                    {APPROVE_CHECKS.map((c) => (
                      <label key={c.key} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3">
                        <Checkbox checked={checks[c.key] === true} onCheckedChange={(v) => setChecks((was) => ({ ...was, [c.key]: v === true }))} />{c.label}
                      </label>
                    ))}
                  </CardContent>
                  <CardContent className="tw:border-t tw:pt-4">
                    <Field>
                      <FieldLabel htmlFor="ai-model">AI model for this business</FieldLabel>
                      <Select value={model} onValueChange={setModel}>
                        <SelectTrigger id="ai-model" className="tw:h-11 tw:w-full" aria-required="true"><SelectValue placeholder="Choose a model" /></SelectTrigger>
                        <SelectContent position="popper">
                          {options.map((o) => (
                            <SelectItem key={o.value} value={o.value} disabled={!o.selectable} className="tw:min-h-[var(--zella-tap-min)]">
                              <span className="tw:grid"><span>{o.label}</span><span className="tw:text-xs tw:text-muted-foreground">{o.badge}</span></span>
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                      <FieldDescription>Ava uses this model to understand callers and decide what to do. Required.</FieldDescription>
                    </Field>
                  </CardContent>
                </>
              )}
              <CardFooter className="tw:grid tw:gap-2">
                {waitingForChanges ? null : <>
                  <Button className={TAP} onClick={() => openPanel("approve")} disabled={Boolean(approveBlock)}><Icon name="check_circle" size="sm" />Approve</Button>
                  {approveBlock ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{approveBlock}</p> : null}
                  <Button variant="outline" className={TAP} onClick={() => openPanel("changes")}><Icon name="edit_note" size="sm" />Ask for changes</Button>
                </>}
                <Button variant="ghost" className={`tw:text-[var(--zella-danger)] ${TAP}`} onClick={() => openPanel("decline")}><Icon name="block" size="sm" />Decline</Button>
              </CardFooter>
            </Card>
          ) : !data.decision || r.status === "submitted" ? (
            <Card className="tw:gap-3"><CardHeader><CardTitle>Decision</CardTitle><CardDescription>Only a Zella Voice owner can approve, ask for changes or decline. You can read this signup.</CardDescription></CardHeader></Card>
          ) : null}
        </div>
      </div>

      <Dialog open={panel === "approve"} onOpenChange={(o) => { if (!o) close(); }}>
        <DialogContent className="tw:sm:max-w-[440px]">
          <DialogHeader>
            <DialogTitle>Approve {r.business_name}?</DialogTitle>
            <DialogDescription>Ava will use {chosenModel?.label ?? "the model you chose"}. Approving starts the setup: the number, Ava and the go live checks. Enter the 6 digit code from your authenticator app.</DialogDescription>
          </DialogHeader>
          <CodeField id="approve-code" value={code} onChange={setCode} disabled={busy} />
          {problem ? <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{problem}</p> : null}
          <DialogFooter className="tw:grid tw:grid-cols-2 tw:gap-2">
            <Button variant="outline" className={TAP} onClick={close} disabled={busy}>Cancel</Button>
            <Button className={TAP} disabled={busy || !validCode(code)} onClick={() => decide("approve", { model, reason: null })}>{busy ? <Spinner /> : null}Approve</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <Sheet open={panel === "changes"} onOpenChange={(o) => { if (!o) close(); }}>
        <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-[480px]">
          <SheetHeader><SheetTitle>Ask {r.business_name} for changes</SheetTitle><SheetDescription>They get an email and see what to fix when they sign in. The signup waits until they send it back.</SheetDescription></SheetHeader>
          <div className="tw:grid tw:gap-4 tw:px-4">
            <fieldset className="tw:m-0 tw:grid tw:gap-1 tw:border-0 tw:p-0 tw:text-sm">
              <legend className="tw:mb-1 tw:font-semibold">What to fix</legend>
              {changeOptions(data.reasons).map((o) => (
                <label key={o.code} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3">
                  <Checkbox checked={picked.includes(o.code)} onCheckedChange={(v) => setPicked((was) => (v === true ? [...new Set([...was, o.code])] : was.filter((x) => x !== o.code)))} />{o.words}
                </label>
              ))}
            </fieldset>
            <Field><FieldLabel htmlFor="chg-msg">Note to the business (optional)</FieldLabel><Textarea id="chg-msg" rows={3} maxLength={NOTE_MAX} value={text} onChange={(e) => setText(e.target.value)} disabled={busy} /><FieldDescription>Up to 500 characters. Shown under the list. Kept in the audit log.</FieldDescription></Field>
            <CodeField id="changes-code" value={code} onChange={setCode} disabled={busy} />
            {problem ? <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{problem}</p> : null}
          </div>
          <SheetFooter className="tw:grid tw:grid-cols-2 tw:gap-2">
            <Button variant="outline" className={TAP} onClick={close} disabled={busy}>Cancel</Button>
            <Button className={TAP} disabled={busy || Boolean(changesProblem(picked, text)) || !validCode(code)}
              onClick={() => decide("changes_requested", { reason: text.trim() || null, changes: picked })}>{busy ? <Spinner /> : null}Send</Button>
          </SheetFooter>
        </SheetContent>
      </Sheet>

      <Sheet open={panel === "decline"} onOpenChange={(o) => { if (!o) close(); }}>
        <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-[480px]">
          <SheetHeader><SheetTitle>Decline {r.business_name}?</SheetTitle><SheetDescription>The signup ends. No number is bought and Ava is never turned on.</SheetDescription></SheetHeader>
          <div className="tw:grid tw:gap-4 tw:px-4">
            <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3 tw:text-sm">
              <div className="tw:font-semibold">{pay.paid_minor ? `Full refund of ${money(pay.paid_minor)} will start` : "Nothing was paid, so nothing is refunded"}</div>
              {pay.paid_minor ? <div className="tw:text-[var(--zella-text-2)]">Everything they paid, the setup fee included{pay.card_last4 ? `, back to the card ending ${pay.card_last4}` : ""}. The subscription ends at once. It usually shows in 5 to 10 business days.</div> : null}
            </div>
            <fieldset className="tw:m-0 tw:grid tw:gap-1 tw:border-0 tw:p-0 tw:text-sm">
              <legend className="tw:mb-1 tw:font-semibold">Reason, sent to the business</legend>
              <RadioGroup value={declineCode} onValueChange={setDeclineCode} aria-label="Reason" className="tw:grid tw:gap-1">
                {declineOptions(data.reasons).map((o) => (
                  <label key={o.code} htmlFor={`dec-${o.code}`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3">
                    <RadioGroupItem id={`dec-${o.code}`} value={o.code} />{o.note_required ? `${o.words} (add a note)` : o.words}
                  </label>
                ))}
              </RadioGroup>
            </fieldset>
            <Field><FieldLabel htmlFor="dec-why">{declineOptions(data.reasons).find((o) => o.code === declineCode)?.note_required ? "Note to the business" : "Note to the business (optional)"}</FieldLabel><Textarea id="dec-why" rows={3} maxLength={NOTE_MAX} value={text} onChange={(e) => setText(e.target.value)} disabled={busy} /><FieldDescription>Up to 500 characters. Emailed with the reason and kept in the audit log.</FieldDescription></Field>
            <CodeField id="decline-code" value={code} onChange={setCode} disabled={busy} />
            {problem ? <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{problem}</p> : null}
          </div>
          <SheetFooter className="tw:grid tw:grid-cols-2 tw:gap-2">
            <Button variant="outline" className={TAP} onClick={close} disabled={busy}>Cancel</Button>
            <Button variant="destructive" className={TAP} disabled={busy || Boolean(declineProblem(data.reasons, declineCode, text)) || !validCode(code)}
              onClick={() => decide("decline", { reason: text.trim() || null, changes: { reason: declineCode } })}>{busy ? <Spinner /> : null}{pay.paid_minor ? "Decline and refund" : "Decline"}</Button>
          </SheetFooter>
        </SheetContent>
      </Sheet>
    </section>
  );
}
