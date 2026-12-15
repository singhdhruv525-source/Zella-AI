// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { Icon } from "../BusinessUI";
import { Badge, Section } from "./fields";
import { RUNGS, STEP } from "./options";
import { reviewRows } from "./setupData";
import { agreedRows } from "./groups";

export function Readiness({ businessId }) {
  const [data, setData] = useState(null);
  const [error, setError] = useState("");
  useEffect(() => {
    if (!businessId) return undefined;
    let live = true;
    supabase.rpc("zella_business_readiness", { p_business_id: businessId }).then(({ data: d, error: e }) => {
      if (!live) return;
      if (e) {
        console.error("Readiness didn't load", e);
        setError(/could not find the function/i.test(e.message) ? "Readiness checks aren't switched on yet. Ask the Zella Voice team." : "The readiness checks didn't load. Open this step again to try again.");
      }
      else setData(d);
    });
    return () => { live = false; };
  }, [businessId]);
  if (!businessId) return null;
  if (error) return <div className="wiz-note">{error}</div>;
  if (!data) return <div className="wiz-note">Checking readiness…</div>;
  const at = RUNGS.findIndex(([k]) => k === data.state);
  return (
    <Section title="Readiness" description="Read from the business's real records. A step is reached only when every check before it passes.">
      <ol className="wiz-ladder" aria-label="Readiness">
        {RUNGS.map(([k, label], i) => (
          <li key={k} className={i <= at ? "done" : ""} aria-current={i === at ? "step" : undefined}>{i <= at && <Icon name="check" size="sm" />}{label}</li>
        ))}
      </ol>
      <div className="wiz-review">
        {data.checks.filter((c) => !c.ok).map((c) => (
          <div key={c.key} className="wiz-review-row">
            <span className="wiz-review-dot later"><span className="zs-sr-only">Not reached yet</span></span>
            <div><strong>{RUNGS.find(([k]) => k === c.rung)?.[1]}</strong><span>{c.detail}</span></div>
          </div>
        ))}
      </div>
    </Section>
  );
}

// progress: stepProgress(...), the same source as the setup rail, so the two agree
export function ReviewStep({ businessId, setup, industries, goTo, config, docsReady, onRetryPlan, voice, progress = null, saved = null }) {
  const { documents: docState } = reviewRows(setup, industries, config, docsReady, voice);
  const rows = agreedRows(reviewRows(setup, industries, config, docsReady, voice).rows, progress, saved);
  const blocking = rows.filter((row) => row.required && row.state !== "done");

  return (
    <>
      <Section title="Review setup" description="Required items must be complete. Everything else can be finished later by you or the business owner."
        aside={<Badge tone={blocking.length ? "neutral" : "success"}>{blocking.length ? `${blocking.length} to do` : "Ready to finish"}</Badge>}>
        <div className="wiz-review">
          {rows.map((row) => (
            <div key={row.title} className="wiz-review-row">
              <span className={`wiz-review-dot ${({ done: "ok", failed: "failed", notyet: "notyet", optional: "later" })[row.state]}`}>
                {row.state === "done" && <Icon name="check" size="sm" />}
                {row.state === "failed" && <Icon name="priority_high" size="sm" />}
                <span className="zs-sr-only">{row.word}</span>
              </span>
              <div>
                <strong>{row.title}{row.required ? " *" : ""}</strong>
                <span>{row.detail}</span>
                {row.state !== "done" && <small className={`wiz-review-word is-${row.state}`}>{row.word}</small>}
              </div>
              <button type="button" className="wiz-link" onClick={() => goTo(STEP[row.key])}>Edit</button>
            </div>
          ))}
        </div>
      </Section>
      {setup.planStatus?.state === "error" && (
        <div className="owner-form-error" role="alert">
          The saved plan couldn't be checked, so the owner can't be invited yet. Nothing was changed. <button type="button" className="owner-secondary-button" onClick={onRetryPlan}>Try again</button>
        </div>
      )}
      <Readiness businessId={businessId} />
      <div className="wiz-note">
        Finishing sends the owner their invitation email. Once it's sent, the workspace becomes active with its industry's modules and words.
        {setup.documentsAvailable && docState === "rejected" && <> A document was <strong>rejected</strong>: upload a new one on the Owner step.</>}
        {setup.documentsAvailable && docState === "waiting" && <> The documents stay <strong>waiting for review</strong> until an admin marks them verified.</>}
        {" "}The AI receptionist stays <strong>off</strong> until its phone number and voice connection are set up and tested,
        and automations stay paused until the business goes live.
      </div>
    </>
  );
}

// ---------------------------------------------------------------------------
// Wizard
// ---------------------------------------------------------------------------
