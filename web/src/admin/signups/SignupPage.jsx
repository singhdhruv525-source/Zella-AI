// One signup, opened from Businesses, Signups (/signups/<id>[/<tab>]; owner, 21 Dec 2026, D-348 layout: "opening a
// signup looks the same as the business page"; mock-ups signups2-open*). The business page's own header
// (business/BusinessHeader.jsx) with Approve, Ask for changes and Decline while it waits for review, or Send finish link
// while the business is still signing up, and its tabs: Overview, Signup, Business details, the receptionist and Teach, Phone,
// Billing, Activity and Chat.
// Two reads, each with its own permission, so each part says when it can't be shown: the signup's steps, content,
// chat and activity (zella_admin_signup_draft_get, support.manage: Zella Voice owners and support staff), and the
// review (zella_admin_signup_get, businesses.view; only once the signup was sent for review). The team edits a step
// only while the signup is a draft (can_edit): every save goes through the business's own step function, from the
// version this page opened; the steps only the business can do stay locked; the business checks what the team filled
// in before Submit. Deciding needs a Zella Voice owner and a code from the authenticator app (SignupReview.jsx).
import { useCallback, useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import BusinessHeader from "../../business/BusinessHeader.jsx";
import { navigate } from "../../router";
import { EmptyValue } from "../adminOps.jsx";
import { viewerZone } from "../../lib/time";
import { EMPTY } from "../../lib/format";
import { usTime } from "../../signup/signupModel";
import { ChatThread } from "../supportChat/LiveChat.jsx";
import { addonCodesOf, changedElsewhere, chatChip, draftChips, draftRefusal } from "./drafts.js";
import { codeOf, holdLine, money, planWords, signupRefusal } from "./signups.js";
import { SIGNUP_TABS, beforeSubmit, bucketOf, holdWords, signupHeader, signupPath, signupTabOf, reviewAfterRead, staleProblem, stepsForTab, whereWords } from "./signupsList.js";
import { draftContact, getDraft, removeDraft, saveDraftStep, sendFinishLink } from "./draftsApi.js";
import { getSignup } from "./signupsApi.js";
import { DecisionButtons, DecisionPanels, ReviewMain, ReviewSide, useDecision } from "./SignupReview.jsx";
import { Activity, RemoveDialog, StepRow } from "./SignupSteps.jsx";
import { StaffNotes } from "./SignupNotes.jsx";
import { SettingUp } from "./SettingUp.jsx";
import { RECEPTIONIST } from "../../receptionistName.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const NO_ACCESS = "You don't have access to this";

function NoAccess({ what }) {
  return <Card className="tw:gap-2"><CardHeader><CardTitle>{NO_ACCESS}</CardTitle><CardDescription>{what} is for Zella Voice owners and support staff. Ask a Zella Voice owner if you need it.</CardDescription></CardHeader></Card>;
}

function Rows({ rows }) {
  return (
    <dl className="tw:m-0 tw:grid tw:gap-2 tw:text-sm">
      {rows.map(([k, v]) => <div key={k} className="tw:grid tw:gap-1 tw:sm:grid-cols-[160px_minmax(0,1fr)] tw:sm:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0 tw:break-words">{v === null || v === undefined || v === "" ? EMPTY : v}</dd></div>)}
    </dl>
  );
}

// the steps a tab shows, each with who did it and, while it is a draft, the team's Edit
function StepsCard({ title, description, steps, draft, openKey, setOpenKey, onSave, busy }) {
  return (
    <Card>
      <CardHeader><CardTitle>{title}</CardTitle><CardDescription>{description}</CardDescription></CardHeader>
      <CardContent>
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">
          {steps.map((s) => <StepRow key={s.key} step={s} draft={draft} open={openKey === s.key} onOpen={setOpenKey} onSave={onSave} busy={busy} canEdit={draft.can_edit === true} />)}
        </ul>
      </CardContent>
    </Card>
  );
}

function BeforeSubmit({ steps, sent }) {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Before they can submit</CardTitle><CardDescription>The business must still do these themselves</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        {beforeSubmit(steps).map((t) => <div key={t} className="tw:flex tw:items-center tw:gap-2"><Icon name="radio_button_unchecked" size="sm" className="tw:text-muted-foreground" />{t}</div>)}
        <p className="tw:m-0 tw:mt-2 tw:text-muted-foreground">Send finish link tells them by email while emails are on. They also see it the next time they sign in.{sent ? ` Last sent ${sent}.` : ""}</p>
      </CardContent>
    </Card>
  );
}

function Stat({ label, value, note }) {
  return (
    <Card className="tw:gap-1 tw:px-4 tw:py-3">
      <span className="tw:text-sm tw:text-muted-foreground">{label}</span>
      <strong className="tw:text-lg tw:font-semibold">{value}</strong>
      {note ? <span className="tw:text-xs tw:text-muted-foreground">{note}</span> : null}
    </Card>
  );
}

export function SignupPage({ id, tab, onOpenBusiness, onCrumb }) {
  const current = signupTabOf(tab);
  const [draft, setDraft] = useState(null);
  const [draftError, setDraftError] = useState(null);
  const [review, setReview] = useState(null);
  const [reviewError, setReviewError] = useState(null);
  const [loaded, setLoaded] = useState(false);
  const [openKey, setOpenKey] = useState(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState(null);   // { tone, title, text, reload }
  const [contact, setContact] = useState(null);
  const [removing, setRemoving] = useState(false);
  const [removeError, setRemoveError] = useState("");
  const side = useRef(null);
  const request = useRef(0);
  const shown = useRef(null);   // the review on screen, kept when a refresh fails

  const load = useCallback(async () => {
    const mine = ++request.current;
    const [a, b] = await Promise.allSettled([getDraft(id), getSignup(id)]);
    if (mine !== request.current) return;   // an older read that answered late
    if (a.status === "fulfilled") { setDraft(a.value); setDraftError(null); } else { setDraftError(a.reason); }
    // the review exists only once the signup was sent for review: NOT_FOUND before that is not an error
    // a failed refresh keeps the review on screen and flags it (PR 935, 5006910420)
    const r = reviewAfterRead(shown.current, b);
    setReview(r.review); setReviewError(r.error);
    setLoaded(true);
  }, [id]);
  useEffect(() => { shown.current = review; }, [review]);
  useEffect(() => { load(); }, [load]);
  const d = useDecision({ id, data: review, reload: load });

  const fail = (e) => setNotice({ tone: "danger", title: changedElsewhere(e) ? "This signup changed" : "Not saved", text: draftRefusal(e), reload: changedElsewhere(e) });
  async function save(kind, data) {
    setBusy(true); setNotice(null);
    try {
      await saveDraftStep(id, kind, data, draft.version);
      setOpenKey(null);
      setNotice({ tone: "success", title: "Saved", text: "The business sees this step marked \"Filled in by Zella Voice\" and checks it before Submit." });
      await load();
      return { saved: true };
    } catch (e) {
      // a plan change a chosen add-on doesn't fit: the plan form names it and asks (CodeAnt on PR 935, 5006434663)
      if (kind === "plan" && codeOf(e) === "ADDON_NOT_OFFERED" && addonCodesOf(e).length) return { addonConflict: addonCodesOf(e) };
      fail(e);
      return { saved: false };
    } finally { setBusy(false); }
  }
  async function finishLink() {
    setBusy(true); setNotice(null);
    try { const r = await sendFinishLink(id); setNotice({ tone: "success", title: r?.email_sent ? "Finish link sent" : "Finish link ready", text: r?.words ?? "" }); await load(); }
    catch (e) { fail(e); } finally { setBusy(false); }
  }
  async function showContact() {
    try { setContact(await draftContact(id)); } catch (e) { fail(e); }
  }
  async function remove(reason) {
    setBusy(true); setRemoveError("");
    try { await removeDraft(id, reason, draft.version); setRemoving(false); navigate("/signups?show=removed"); }
    catch (e) { setRemoveError(draftRefusal(e)); } finally { setBusy(false); }
  }
  const select = (slug) => { navigate(signupPath(id, slug), { replace: true }); return true; };
  const back = () => navigate("/signups");

  // the breadcrumb's last part: this signup's name once it has loaded (Platform / Businesses / Signups / <name>)
  const crumbName = draft || review ? ((draft?.row ?? review?.row)?.business_name || "Not named yet") : null;
  useEffect(() => { onCrumb?.(crumbName); }, [crumbName, onCrumb]);
  useEffect(() => () => onCrumb?.(null), [onCrumb]);

  const zone = viewerZone();
  if (!loaded || (!draft && !review)) {
    const denied = codeOf(draftError) === "NOT_ALLOWED" && (!reviewError || codeOf(reviewError) === "NOT_ALLOWED");
    const missing = codeOf(draftError) === "NOT_FOUND";
    return (
      <section className="zv tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-4">
        <Button variant="ghost" className={`tw:-ml-3 tw:w-fit ${TAP}`} onClick={back}><Icon name="arrow_back" size="sm" />Signups</Button>
        {!loaded ? (
          <div role="status" aria-label="Loading the signup" className="tw:grid tw:gap-4"><Skeleton className="tw:h-56" /><Skeleton className="tw:h-40" /></div>
        ) : (
          <Card><CardContent>
            {denied ? <StateView state="denied" title="You can't see this signup" detail="Signups are for Zella Voice owners and support staff. Ask a Zella Voice owner if you need it." />
              : missing ? <StateView state="empty" title="This signup isn't here" detail="The link may be wrong. Go back to Signups to find it." />
                : <StateView state="error" title="We couldn't load this signup" detail={draftRefusal(draftError ?? reviewError)} onRetry={load} />}
          </CardContent></Card>
        )}
      </section>
    );
  }

  // a Refresh that failed while this signup is on screen (CodeAnt on PR 935, 5006111172)
  const stale = staleProblem({ draft, draftError, review, reviewError });
  // the row: the draft's (with its bucket), else the review's
  const row = draft?.row ?? { ...(review?.row ?? {}), bucket: bucketOf(review?.row?.status) };
  const head = signupHeader(row, zone);
  const steps = draft?.steps ?? [];
  const waiting = row.bucket === "waiting";
  const chat = chatChip(row.chat);
  const hold = review?.payment?.hold ?? draft?.hold ?? null;
  const tabs = SIGNUP_TABS.map((t) => ({
    ...t,
    name: t.slug === "signup" && waiting ? `${t.label}, needs a decision` : t.slug === "chat" && chat ? `${t.label}, ${chat.label}` : t.label,
    dot: t.slug === "signup" && waiting ? "warning" : t.slug === "chat" && row.chat?.status === "waiting" ? "danger" : undefined,
  }));
  const menu = [
    { key: "refresh", label: "Refresh", run: () => { load(); } },
    ...(draft ? [{ key: "contact", label: "Show contact details", detail: "Shown only when you ask, and logged", run: showContact }] : []),
    ...(draft?.can_edit ? [{ key: "delete", label: "Delete draft", detail: "Needs a reason; a card hold is released first", danger: true, run: () => { setRemoveError(""); setRemoving(true); } }] : []),
  ];
  const actions = review && d.canDecide ? <DecisionButtons data={review} d={d} />
    : draft?.can_edit ? <Button className={TAP} disabled={busy} onClick={finishLink}><Icon name="send" size="sm" />Send finish link</Button> : null;
  const stepsProps = { draft, openKey, setOpenKey, onSave: save, busy };
  const stepsOf = (t) => stepsForTab(t, steps);
  const sideCard = (
    <div className="tw:grid tw:h-fit tw:min-w-0 tw:gap-4">
      {review ? <ReviewSide data={review} cardRef={side} /> : draft ? <div ref={side}><BeforeSubmit steps={steps} sent={draft.finish_link_sent_at ? usTime(draft.finish_link_sent_at, zone) : ""} /></div> : null}
      <SettingUp id={id} />
      <StaffNotes id={id} />
    </div>
  );
  const editNote = draft?.can_edit ? "Staff edits use the same rules as the business and are logged with your name." : "Read only: the team edits a signup only while the business is still signing up.";

  let body;
  if (current === "overview") {
    const b = draft?.business ?? review?.business ?? {};
    const hw = holdWords({ ...row, hold }, zone);
    body = review ? (
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><ReviewMain data={review} onOpenBusiness={onOpenBusiness} />{sideCard}</div>
    ) : (
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
        <div className="tw:grid tw:h-fit tw:min-w-0 tw:gap-4">
          <Card className="tw:gap-3"><CardHeader><CardTitle>Business information</CardTitle></CardHeader>
            <CardContent><Rows rows={[["Name", row.business_name], ["Industry", row.industry], ["Time zone", b.timezone], ["Website", b.website],
              ["Address", [b.address_line_1, b.city, [b.state, b.postal_code].filter(Boolean).join(" ")].filter(Boolean).join(", ")], ["Business phone", b.phone_masked]]} /></CardContent>
          </Card>
          {sideCard}
        </div>
        <div className="tw:grid tw:h-fit tw:min-w-0 tw:gap-4">
          <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:md:grid-cols-4">
            <Stat label="Where they are" value={head.badges[0].label} note={whereWords(row, zone)} />
            <Stat label="Plan" value={planWords(row.plan) || "Not chosen yet"} />
            <Stat label="Card hold" value={hw?.label ?? <EmptyValue label="No card hold" />} note={hold?.deadline ? `Ends ${usTime(hold.deadline, zone)}` : ""} />
            <Stat label="Help chat" value={chat?.label ?? "No open chat"} />
          </div>
          {draftChips(row, zone).length ? <div className="tw:flex tw:flex-wrap tw:gap-1">{draftChips(row, zone).map((c) => <StatusBadge key={c.label} tone={c.tone}>{c.label}</StatusBadge>)}</div> : null}
          {draft ? <Activity list={draft.activity} /> : <NoAccess what="The activity" />}
        </div>
      </div>
    );
  } else if (current === "signup") {
    const done = steps.filter((s) => s.done).length;
    body = draft ? (
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <StepsCard title="Signup steps" description={`${done} of ${steps.length} done. ${editNote}`} steps={stepsOf("signup")} {...stepsProps} />
        {sideCard}
      </div>
    ) : <NoAccess what="The signup's steps" />;
  } else if (current === "details" || current === "ava" || current === "phone") {
    const title = { details: "Business details", ava: `${RECEPTIONIST} and Teach`, phone: "Phone, notifications and photo ID" }[current];
    body = draft ? <StepsCard title={title} description={editNote} steps={stepsOf(current)} {...stepsProps} /> : <NoAccess what={title} />;
  } else if (current === "billing") {
    const p = review?.plan ?? {};
    body = (
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>Card hold</CardTitle><CardDescription>Nothing is charged until you approve. Declining releases it at once.</CardDescription>
            {hold ? <CardAction><StatusBadge tone={holdWords({ hold }, zone)?.tone ?? "neutral"}>{holdWords({ hold }, zone)?.label ?? "Card hold"}</StatusBadge></CardAction> : null}</CardHeader>
          <CardContent>
            {hold ? <Rows rows={[["Amount held", money(hold.amount_minor)], ["Status", holdLine(hold)], ["Held on", usTime(hold.held_at, zone)], ["Hold ends", usTime(hold.deadline, zone)],
              ["Fraud check by Stripe, the payment service", hold.fraud_check ?? (review ? "Not checked" : null)], ["Card from the United States", hold.card_us === undefined ? null : hold.card_us ? "Yes" : "No"],
              ["Reminder", "Day 4, only if not submitted"], ["Alert to owners", "Day 5, if nobody decided"]]} />
              : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{row.not_paid ? "Not paid yet. Nothing is held on a card." : "No card hold."}</p>}
          </CardContent>
        </Card>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>What approval charges</CardTitle><CardDescription>Taken from the hold when a Zella Voice owner approves</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-2 tw:text-sm">
            {review && typeof p.total_minor === "number" ? (
              <>
                <div className="tw:flex tw:justify-between"><span>{planWords(p) || "The plan"}, first period</span><span className="tw:tabular-nums">{money(p.plan_minor)}</span></div>
                {p.setup_minor ? <div className="tw:flex tw:justify-between"><span>Setup fee</span><span className="tw:tabular-nums">{money(p.setup_minor)}</span></div> : null}
                {(Array.isArray(p.addons) ? p.addons : []).map((a) => <div key={a.name} className="tw:flex tw:justify-between"><span>{a.name}</span><span className="tw:tabular-nums">{money(a.amount_minor)}</span></div>)}
                <div className="tw:flex tw:justify-between tw:border-t tw:pt-2 tw:font-semibold"><span>Total</span><span className="tw:tabular-nums">{money(p.total_minor)}</span></div>
                <p className="tw:m-0 tw:mt-2 tw:text-muted-foreground">The plan then renews one period after approval, so the first period is never charged twice.</p>
              </>
            ) : <p className="tw:m-0 tw:text-muted-foreground">The total shows here once the business has reviewed it and sent the signup for review.</p>}
          </CardContent>
        </Card>
        {draft ? <div className="tw:lg:col-span-2"><StepsCard title="Review and payment" description="Only the business can check the review and authorize the card." steps={stepsOf("billing")} {...stepsProps} /></div> : null}
      </div>
    );
  } else if (current === "activity") {
    body = draft ? <Activity list={draft.activity} /> : <NoAccess what="The activity" />;
  } else {
    body = draft ? (draft.chat?.id ? <ChatThread id={draft.chat.id} /> : (
      <Card className="tw:gap-2"><CardHeader><CardTitle>Help chat</CardTitle><CardDescription>No open chat. When the business opens Zella Voice Help, the chat shows here.</CardDescription></CardHeader></Card>
    )) : <NoAccess what="The Help chat" />;
  }

  const approved = d.approvedNow && row.business_id;
  return (
    <section className="zv tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-4">
      <BusinessHeader name={head.name} view={head} icon="storefront" onBack={back} backLabel="Signups" ariaLabel="Signup sections"
        menu={menu} busy={busy || d.busy} tabs={tabs} current={current} onSelect={select} actions={actions} />
      {stale ? (
        <Alert variant="destructive" role="alert"><Icon name="error" size="sm" /><AlertTitle>Not up to date</AlertTitle>
          <AlertDescription>{stale} <Button variant="outline" size="sm" className={`${TAP} tw:mt-2`} onClick={load}>Try again</Button></AlertDescription></Alert>
      ) : null}
      {d.notice ? (
        <Alert role="status"><Icon name="info" size="sm" /><AlertTitle>{d.notice}</AlertTitle>
          {approved ? <AlertDescription><Button variant="outline" size="sm" className={`${TAP} tw:mt-2`} onClick={() => navigate(`/businesses?approved=${row.business_id}`)}>Open in All businesses</Button></AlertDescription> : null}
        </Alert>
      ) : null}
      {notice ? (
        <Alert variant={notice.tone === "danger" ? "destructive" : "default"}>
          <Icon name={notice.tone === "danger" ? "error" : "check_circle"} size="sm" />
          <AlertTitle>{notice.title}</AlertTitle>
          <AlertDescription>{notice.text}{notice.reload ? <> <Button variant="outline" size="sm" className={`${TAP} tw:mt-2`} onClick={() => { setNotice(null); setOpenKey(null); load(); }}>Reload</Button></> : null}</AlertDescription>
        </Alert>
      ) : null}
      {row.bucket === "approved" && row.business_id ? (
        <Alert><Icon name="storefront" size="sm" /><AlertTitle>This signup is a business now</AlertTitle>
          <AlertDescription>It is in All businesses.{onOpenBusiness ? <> <Button variant="outline" size="sm" className={`${TAP} tw:mt-2`} onClick={() => onOpenBusiness(row.business_id)}>Open in Businesses</Button></> : null}</AlertDescription></Alert>
      ) : null}
      {reviewError ? <StateView state="stale" detail={signupRefusal(reviewError)} onRetry={load} /> : null}
      {contact ? (
        <Card className="tw:gap-2"><CardHeader><CardTitle>Contact details</CardTitle><CardDescription>Shown because you asked; this was logged.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-1 tw:text-sm"><span>{contact.email ?? "No email"}</span><span>{contact.phone ?? "No phone number given"}</span></CardContent></Card>
      ) : null}
      <div role="tabpanel" id={`bd-panel-${current}`} aria-labelledby={`bd-tab-${current}`} className="tw:min-w-0">{body}</div>
      {review ? <DecisionPanels data={review} d={d} /> : null}
      {draft ? <RemoveDialog open={removing} name={row.business_name} held={["held", "ending"].includes(draft.hold?.state)} busy={busy} error={removeError} onCancel={() => setRemoving(false)} onRemove={remove} /> : null}
    </section>
  );
}
