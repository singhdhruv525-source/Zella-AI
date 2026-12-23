// Create a business, Review (owner, 16 Dec 2026: "a", layout A of the mock-up create-review-kit). Built from the shadcn
// UI Kit: the checklist grouped as the step rail (Item rows with a badge and Edit), and a Finish card beside it with
// what still blocks finishing (the database's list, setup_finish_check, with an Open button for the step that fixes
// it), what finishing does, the readiness ladder and the Finish button. Everything else is unchanged.
import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { callOwnerFunction } from "./api";
import { Icon } from "@/Icon";
import { RUNGS } from "./options";
import { reviewRows } from "./setupData";
import { agreedRows, railLabel } from "./groups";
import { WIZARD_STEPS } from "../wizardProgress.js";
import { CHECK_FAILED, ROW_TONE, finishItems, reviewGroups, shownStep } from "./reviewFinish.js";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Separator } from "@/components/ui/separator";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

// the readiness ladder, read from the business's real records (zella_business_readiness)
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
  if (error) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">{error}</p>;
  if (!data) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Checking readiness…</p>;
  const at = RUNGS.findIndex(([k]) => k === data.state);
  const notYet = data.checks.filter((c) => !c.ok);
  return (
    <div>
      <p className="tw:m-0 tw:mb-2 tw:text-sm tw:font-medium">Readiness</p>
      <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1.5 tw:p-0" aria-label="Readiness">
        {RUNGS.map(([k, label], i) => (
          <li key={k} className={`tw:flex tw:items-center tw:gap-2 tw:text-sm ${i <= at ? "" : "tw:text-muted-foreground"}`} aria-current={i === at ? "step" : undefined}>
            {i <= at ? <Icon name="check" size="sm" /> : <span className="tw:inline-block tw:size-4" aria-hidden="true" />}{label}
          </li>
        ))}
      </ol>
      {notYet.length > 0 && (
        <ul className="tw:m-0 tw:mt-2 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0">
          {notYet.map((c) => <li key={c.key} className="tw:text-[13px] tw:text-muted-foreground"><span className="tw:font-medium">{RUNGS.find(([k]) => k === c.rung)?.[1]}:</span> {c.detail}</li>)}
        </ul>
      )}
      <p className="tw:m-0 tw:mt-2 tw:text-[13px] tw:text-muted-foreground">Read from the business's real records. A step is reached only when every check before it passes.</p>
    </div>
  );
}

// progress: stepProgress(...), the same source as the setup rail, so the two agree. local: the wizard's finishBlockers;
// onFinish, finishing and finishLabel: the wizard's Finish (moved into this card from the footer)
export function ReviewStep({ businessId, setup, industries, goTo, steps = [], config, docsReady, onRetryPlan, voice, progress = null, saved = null,
  local = [], onFinish, finishing = false, finishLabel = "Finish and send invitation" }) {
  const { documents: docState } = reviewRows(setup, industries, config, docsReady, voice);
  const rows = agreedRows(reviewRows(setup, industries, config, docsReady, voice).rows, progress, saved);
  const [check, setCheck] = useState("loading");
  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (!businessId) return undefined;
    let live = true;
    callOwnerFunction("setup_finish_check", { businessId }).then((c) => live && setCheck(c), (e) => live && setCheck(e instanceof Error ? e : new Error("The check didn't answer.")));
    return () => { live = false; };
  }, [businessId, tick]);
  const items = finishItems(check, local);
  // a failed read or an answer of another shape: the server would refuse Finish, so Try again is offered (CodeAnt, #856)
  const checkFailed = items.some((i) => i.text === CHECK_FAILED);
  const blocked = items.length > 0;
  // Finish waits while the database's list is being read, so it is never pressed before what blocks it is known (CodeAnt on #856)
  const checking = check === "loading";
  const owner = setup.owner?.name?.trim() || "the owner";

  return (
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
      <Card>
        <CardHeader><CardTitle>Setup checklist</CardTitle><CardDescription>Required items must be done. Everything else can be finished later by you or the business owner.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-5">
          {reviewGroups(rows).map((g) => (
            <section key={g.name} aria-label={g.name}>
              <h4 className="tw:m-0 tw:mb-1 tw:text-[13px] tw:font-medium tw:uppercase tw:tracking-wide tw:text-muted-foreground">{g.name}</h4>
              <ItemGroup className="tw:gap-0">
                {g.rows.map((row) => (
                  <Item key={row.title} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
                    <ItemContent className="tw:min-w-0">
                      <ItemTitle className="tw:flex-wrap">{row.title}<StatusBadge tone={ROW_TONE[row.state] ?? "neutral"}>{row.word}</StatusBadge>
                        {row.required && row.state !== "done" && <span className="tw:text-[13px] tw:font-normal tw:text-muted-foreground">Required</span>}</ItemTitle>
                      <ItemDescription className="tw:line-clamp-none">{row.detail}</ItemDescription>
                    </ItemContent>
                    {shownStep(steps, row.key) !== null && <ItemActions><Button type="button" variant="outline" size="sm" aria-label={`Edit ${row.title.toLowerCase()}`} onClick={() => goTo(shownStep(steps, row.key))}>Edit</Button></ItemActions>}
                  </Item>
                ))}
              </ItemGroup>
            </section>
          ))}
        </CardContent>
      </Card>

      <Card className="tw:lg:sticky tw:lg:top-4">
        <CardHeader>
          <CardTitle>{check === "loading" && !local.length ? "Checking what's left…" : blocked ? `${items.length} to do before finishing` : "Ready to finish"}</CardTitle>
          <CardDescription>Finishing sends {owner} their invitation email. Once it's sent, the workspace becomes active with its industry's modules and words.</CardDescription>
        </CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-4">
          {setup.planStatus?.state === "error" && (
            <Alert variant="destructive" role="alert"><AlertTitle className="tw:line-clamp-none">The saved plan couldn't be checked, so the owner can't be invited yet. Nothing was changed.</AlertTitle>
              <AlertDescription><Button type="button" variant="link" size="sm" className="tw:h-auto tw:p-0" onClick={onRetryPlan}>Try again</Button></AlertDescription></Alert>
          )}
          {checkFailed && (
            <Alert role="status"><AlertTitle className="tw:line-clamp-none">What's left couldn't be checked, so Finish waits until it can. Nothing was changed.</AlertTitle>
              <AlertDescription><Button type="button" variant="link" size="sm" className="tw:h-auto tw:p-0" onClick={() => { setCheck("loading"); setTick((t) => t + 1); }}>Try again</Button></AlertDescription></Alert>
          )}
          {blocked && (
            <ul id="wiz-finish-why" className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
              {items.map((b) => (
                <li key={b.text} className="tw:flex tw:flex-col tw:items-start tw:gap-2 tw:text-sm">
                  <span className="tw:flex tw:items-start tw:gap-2"><Icon name="priority_high" size="sm" />{b.text}</span>
                  {shownStep(steps, b.step) !== null && <Button type="button" variant="outline" size="sm" onClick={() => goTo(shownStep(steps, b.step))}>Open {railLabel(WIZARD_STEPS.find((w) => w.key === b.step))}</Button>}
                </li>
              ))}
            </ul>
          )}
          <Separator />
          <Readiness businessId={businessId} />
          <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">
            {setup.documentsAvailable && docState === "rejected" && <>A document was <strong>rejected</strong>: upload a new one on the Owner step. </>}
            {setup.documentsAvailable && docState === "waiting" && <>The documents stay <strong>waiting for review</strong> until an admin marks them verified. </>}
            The AI receptionist stays <strong>off</strong> until its phone number and voice connection are set up and tested, and automations stay paused until the business goes live.
          </p>
        </CardContent>
        {onFinish && (
          <CardFooter>
            <Button type="button" className="tw:w-full tw:sm:w-auto" onClick={onFinish} disabled={finishing || blocked || checking} aria-describedby={blocked ? "wiz-finish-why" : undefined}>
              {checking ? "Checking what's left…" : finishing ? "Finishing…" : finishLabel}
            </Button>
          </CardFooter>
        )}
      </Card>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Wizard
// ---------------------------------------------------------------------------
