// After Submit (ARCHITECTURE §10.21.13; the approved mock-ups SuWaiting, SuChanges and SuDeclined): "We're looking
// over your business", the four step track and "This usually takes about 10 minutes". It reads the server again every
// 15 seconds while the page is in view (zella_signup_checklist_status) and opens what comes next: changes asked (back
// to the checklist), approved ("the receptionist is getting ready") or declined (the reason, and the hold released or the refund's
// state, sql/zella_signup_approval.sql), or a hold released before a decision (D-340: pay again).
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Spinner } from "@/components/ui/spinner";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { viewerZone } from "../lib/time";
import { checklistStatus, submitSignup } from "./signupApi";
import { REFUND_PROMISE, REVIEW_MINUTES, changesList, holdWords, refundStatusWords, signupError, usTime, waitingState } from "./signupModel";
import { TalkLink, TAP, TopBar } from "./SignupFrame";
import { RECEPTIONIST } from "../receptionistName";

export const POLL_MS = 15_000;

const MOTION = `@keyframes zv-step-in{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:none}}
.zv-step-in{animation:zv-step-in 200ms cubic-bezier(0.16,1,0.3,1) both}
@media (prefers-reduced-motion: reduce){.zv-step-in{animation:none}}`;

function Track({ rows }) {
  return (
    <ol className="tw:grid" aria-label="Where your signup is">
      {rows.map(([t, d, s], k) => (
        <li key={t} className="tw:flex tw:gap-3" aria-current={s === "now" ? "step" : undefined}>
          <span className="tw:flex tw:flex-col tw:items-center">
            <span className={`tw:grid tw:size-7 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success)] tw:text-[var(--zella-on-success)]" : s === "now" ? "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)] tw:ring-2 tw:ring-[var(--zella-live)] tw:ring-offset-1 tw:ring-offset-card" : "tw:border tw:border-border tw:text-muted-foreground"}`}>{s === "done" ? <Icon name="check" size="sm" /> : k + 1}</span>
            {k < rows.length - 1 ? <span aria-hidden="true" className="tw:my-1 tw:w-px tw:flex-1 tw:bg-border" /> : null}
          </span>
          <span className="tw:pb-5"><span className={`tw:block ${s === "now" ? "tw:font-semibold" : ""}`}>{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
        </li>
      ))}
    </ol>
  );
}

// the kit's completion step: an icon, a title, one line, then the details and the actions
function Outcome({ icon, tone, badge, title, lead, children, burst }) {
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <style>{MOTION}</style>
      <TopBar step="waiting" />
      <main className="zv-step-in tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-16 tw:pt-8 tw:lg:pt-12">
        <Card className="tw:shadow-none">
          <CardContent className="tw:grid tw:gap-6 tw:py-4">
            <div className="tw:grid tw:justify-items-center tw:gap-2 tw:text-center" role="status" aria-live="polite">
              <span className="tw:relative tw:grid tw:size-12 tw:place-items-center">
                {burst ? <span className="tw:absolute tw:inset-0 tw:rounded-full tw:bg-[var(--zella-success)] tw:opacity-30 tw:motion-safe:animate-ping" aria-hidden="true" /> : null}
                <span className={`tw:relative tw:grid tw:size-12 tw:place-items-center tw:rounded-full ${tone}`}><Icon name={icon} /></span>
              </span>
              {badge}
              <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">{title}</h1>
              {lead ? <div className="tw:max-w-[520px] tw:text-muted-foreground">{lead}</div> : null}
            </div>
            {children}
          </CardContent>
        </Card>
      </main>
    </div>
  );
}

const help = <TalkLink className={`tw:inline-flex tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:px-4 tw:font-medium ${TAP}`}><Icon name="help" size="sm" />Help</TalkLink>;

export function SignupWaiting({ refresh, go }) {
  const [data, setData] = useState(null);
  const [sending, setSending] = useState(false);
  const [sendError, setSendError] = useState("");
  const [problem, setProblem] = useState("");
  const [tick, setTick] = useState(0);

  // read now, then every 15 seconds while the page is in view (and at once when it comes back into view)
  useEffect(() => {
    let live = true;
    checklistStatus().then((d) => { if (live) { setData(d); setProblem(""); } }).catch((e) => { if (live) setProblem(signupError(e)); });
    return () => { live = false; };
  }, [tick]);
  const state = waitingState(data);
  useEffect(() => {
    if (data && state !== "waiting") return undefined;   // a decision stops the checks
    const t = setInterval(() => { if (document.visibilityState === "visible") setTick((n) => n + 1); }, POLL_MS);
    const onShow = () => { if (document.visibilityState === "visible") setTick((n) => n + 1); };
    document.addEventListener("visibilitychange", onShow);
    return () => { clearInterval(t); document.removeEventListener("visibilitychange", onShow); };
  }, [data, state]);
  // changes asked, or not submitted yet: the checklist. The app's status is read again first, or its stale "submitted"
  // would send the owner straight back here.
  const [moveError, setMoveError] = useState("");
  const openChecklist = async (opts) => {
    setMoveError("");
    try { await refresh(); go("setup", opts); }
    catch (e) { setMoveError(signupError(e)); }
  };
  useEffect(() => {
    if (state !== "checklist") return undefined;
    let live = true;
    queueMicrotask(() => { if (live) openChecklist({ replace: true }); });
    return () => { live = false; };
  }, [state]);   // eslint-disable-line react-hooks/exhaustive-deps

  if (!data && problem) {
    return (
      <Outcome icon="wifi_off" tone="tw:bg-[var(--zella-subtle)]" title="We couldn't check on your signup" lead={<p>{problem}</p>}>
        <div className="tw:flex tw:justify-center"><Button className={TAP} onClick={() => { setProblem(""); setTick((n) => n + 1); }}>Try again</Button></div>
      </Outcome>
    );
  }
  if (state === "checklist" && moveError) {
    return (
      <Outcome icon="wifi_off" tone="tw:bg-[var(--zella-subtle)]" title="We couldn't open your checklist" lead={<p>{moveError}</p>}>
        <div className="tw:flex tw:justify-center"><Button className={TAP} onClick={() => openChecklist({ replace: true })}>Try again</Button></div>
      </Outcome>
    );
  }
  if (!data || state === "checklist") return <div className="zv tw:grid tw:min-h-screen tw:place-items-center tw:bg-[var(--zella-bg)]" role="status" aria-label="Loading"><Spinner /></div>;

  if (state === "changes") {
    const asked = changesList(data.application);
    const sendBack = async () => {
      setSendError(""); setSending(true);
      try { await submitSignup(); setTick((n) => n + 1); }
      catch (e) { setSendError(signupError(e)); }
      finally { setSending(false); }
    };
    return (
      <Outcome icon="edit_note" tone="tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" badge={<StatusBadge tone="warning">Changes asked</StatusBadge>}
        title="A few changes, then we approve" lead={<p>Zella Voice reviewed your business and asked for a few changes. Here's what to change. Nothing is charged again.</p>}>
        <div className="tw:mx-auto tw:grid tw:w-full tw:max-w-[520px] tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4">
          {asked.message ? <p>{asked.message}</p> : null}
          {asked.items.length ? <ul className="tw:list-disc tw:pl-5">{asked.items.map((x) => <li key={x}>{x}</li>)}</ul> : null}
          {!asked.message && !asked.items.length ? <p className="tw:text-muted-foreground">Open your checklist to see what to change.</p> : null}
        </div>
        {sendError || moveError ? <p role="alert" className="tw:text-center tw:text-sm tw:text-[var(--zella-danger)]">{sendError || moveError}</p> : null}
        <div className="tw:flex tw:flex-wrap tw:justify-center tw:gap-2">
          <Button variant="outline" className={TAP} onClick={() => openChecklist()}><Icon name="edit" size="sm" />Make the changes</Button>
          <Button className={TAP} disabled={sending} aria-busy={sending || undefined} onClick={sendBack}>{sending ? <Spinner /> : <Icon name="send" size="sm" />}Send back for review</Button>
          {help}
        </div>
      </Outcome>
    );
  }
  if (state === "released") {
    return (
      <Outcome icon="credit_card_off" tone="tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" badge={<StatusBadge tone="warning">Hold released</StatusBadge>}
        title="Pay again to continue" lead={<p>{holdWords({ ...(data.application?.hold ?? {}), state: "released" }, viewerZone())}</p>}>
        <p className="tw:text-center tw:text-sm tw:text-muted-foreground">Everything you entered is kept.</p>
        {moveError ? <p role="alert" className="tw:text-center tw:text-sm tw:text-[var(--zella-danger)]">{moveError}</p> : null}
        <div className="tw:flex tw:flex-wrap tw:justify-center tw:gap-2">
          <Button className={TAP} onClick={async () => { setMoveError(""); try { await refresh(); go("pay"); } catch (e) { setMoveError(signupError(e)); } }}><Icon name="credit_card" size="sm" />Pay again</Button>
          {help}
        </div>
      </Outcome>
    );
  }
  if (state === "approved") {
    return (
      <Outcome burst icon="celebration" tone="tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" badge={<StatusBadge tone="success">Approved</StatusBadge>}
        title={`${RECEPTIONIST} is getting ready`} lead={<p>Zella Voice approved your business{data.decided?.automatic ? " right away" : ""}. We're charging the amount we held, then connecting your number and {RECEPTIONIST}. You can close this page.</p>}>
        <div className="tw:flex tw:justify-center">{help}</div>
      </Outcome>
    );
  }
  if (state === "declined") {
    return (
      <Outcome icon="block" tone="tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]" badge={<StatusBadge tone="danger">Not approved</StatusBadge>}
        title="We can't approve your business" lead={<p>{data.decided?.reason ? "Here's why, from the Zella Voice team." : "Use Help if you have a question."}</p>}>
        {data.decided?.reason ? <p className="tw:mx-auto tw:max-w-[520px] tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-4">{data.decided.reason}</p> : null}
        <p className="tw:mx-auto tw:flex tw:max-w-[520px] tw:items-start tw:gap-2 tw:text-sm"><Icon name="payments" size="sm" />{data.decided?.hold_released ? "We released the hold on your card. You weren't charged." : data.decided?.refund ? refundStatusWords(data.decided.refund) : REFUND_PROMISE.replace(/^No free trial\. /, "")}</p>
        <div className="tw:flex tw:justify-center">{help}</div>
      </Outcome>
    );
  }
  if (state === "none") {
    return (
      <Outcome icon="inbox" tone="tw:bg-[var(--zella-subtle)]" title="Nothing waiting for review" lead={<p>There's no signup of yours waiting for Zella Voice right now.</p>}>
        <div className="tw:flex tw:justify-center"><Button variant="outline" className={TAP} onClick={() => go("welcome")}>Go to the start</Button></div>
      </Outcome>
    );
  }
  const submitted = usTime(data.application?.submitted_at, viewerZone());
  const hold = data.application?.hold;
  const rows = [hold ? ["Card held", "Charged only when we approve your business", "done"] : ["Paid", "Your payment went through", "done"], ["Submitted", submitted ?? "Sent for review", "done"],
    ["Zella Voice review", `Usually about ${REVIEW_MINUTES} minutes`, "now"], ["Live", `We get your number and turn ${RECEPTIONIST} on`, "next"]];
  return (
    <Outcome icon="hourglass_top" tone="tw:bg-[var(--zella-primary-soft)]" title="We're looking over your business"
      lead={<p>This usually takes about {REVIEW_MINUTES} minutes. This page shows the answer the moment it's ready, and you can come back to it any time.</p>}>
      <div className="tw:mx-auto tw:w-full tw:max-w-[440px] tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4"><Track rows={rows} /></div>
      <p className="tw:flex tw:items-center tw:justify-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Spinner className="tw:size-3" />This page updates by itself.</p>
      <div className="tw:flex tw:justify-center">{help}</div>
    </Outcome>
  );
}
