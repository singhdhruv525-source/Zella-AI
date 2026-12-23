// Options: the free trial (off by default; only an approver turns it on), the receptionist's languages (English,
// Spanish or both, included in every plan) and the discount on the plan fee (every discount, Custom included, needs
// approval). The database decides each one (NN-6). Built from the owner's shadcn UI Kit (owner approved mock-up
// create-plan, 15 Dec 2026): Card, Switch, Checkbox and Button.
import { useEffect, useId, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Icon } from "../Icon";
import { friendlyError } from "../admin/adminOps";
import { saveRefusal } from "../admin/plans.js";
import { isUnknownAction } from "../businessList.js";
import { callOwnerFunction } from "../wizard/api";
import { tierLabel } from "../lib/tiers.js";
import { DISCOUNT_NOTE, bpInput, bpText, discountKey, discountLines, percentToBp, readPlanPricing } from "../admin/planDiscount.js";
import { discountSaveWords, trialView } from "./planModel.js";
import "../billing.css";

const newKey = () => (crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(16).slice(2)}`);

// readAt: the plan read this step shows (a new object on every read); the discount is read again with it
export function PlanOptions({ businessId, tier, interval, trial, onTrial, languages, onLanguages, canTrial, readOnly, saving = false, settings, canEditDiscount, onPricing, readAt = null }) {
  const id = useId();
  const t = trialView({ canTrial, readOnly, settings });
  // a trial already on in the saved plan may be kept (turned off) by someone who can't turn one on; nobody else changes it
  // saving: the plan's save is on its way, so the trial and languages wait for its answer
  const trialLocked = readOnly || saving || (!canTrial && !trial);
  const trialOffOnly = !readOnly && !canTrial && trial;
  const toggleLang = (code) => {
    if (readOnly || saving) return;
    const on = languages.includes(code);
    if (on && languages.length === 1) return;   // at least one stays on (the database checks too)
    onLanguages(on ? languages.filter((l) => l !== code) : [...languages, code].sort());
  };
  return (
    <Card aria-labelledby={`${id}-h`}>
      <CardHeader><CardTitle><h2 id={`${id}-h`} className="tw:m-0 tw:text-base tw:font-semibold">Options</h2></CardTitle></CardHeader>
      <CardContent>
      <div className="ps-opt is-first">
        <div className="ps-opt-txt">
          <b id={`${id}-trial`}>Free trial</b>
          <p id={`${id}-trial-d`}>{t.text}</p>
          {(t.locked || trialOffOnly) && (
            <p className="ps-locked"><Icon name="lock" />{trialOffOnly ? "This plan has a free trial. You can keep it or turn it off; only an approver can turn one on." : t.locked}</p>
          )}
        </div>
        <Switch checked={trial} aria-label="Free trial" disabled={trialLocked} onCheckedChange={(on) => onTrial(on)} />
      </div>
      <div className="ps-opt">
        <div className="ps-opt-txt">
          <b id={`${id}-lang`}>Receptionist languages</b>
          <p>English, Spanish or both, included in every plan.</p>
          <div className="ps-langs tw:flex tw:flex-wrap tw:gap-4" role="group" aria-labelledby={`${id}-lang`}>
            {[["en", "English"], ["es", "Spanish"]].map(([code, text]) => (
              <Label key={code} className="tw:flex tw:min-h-[44px] tw:items-center tw:gap-2 tw:font-normal">
                <Checkbox checked={languages.includes(code)} disabled={readOnly || saving} onCheckedChange={() => toggleLang(code)} />{text}
              </Label>
            ))}
          </div>
        </div>
      </div>
      <div className="ps-opt">
        <div className="ps-opt-txt">
          <b id={`${id}-disc`}>Discount on the plan fee</b>
          <DiscountCard businessId={businessId} tier={tier} interval={interval} canEdit={canEditDiscount && !readOnly} labelId={`${id}-disc`} onPricing={onPricing} readAt={readAt} />
        </div>
      </div>
      </CardContent>
    </Card>
  );
}

const NOT_INSTALLED = "Discounts aren't available yet. Nothing was saved.";

// The discount on the plan fee (owner decision P3), requested on its own with plan_discount_save (billing.manage) and
// read back with business_plan_pricing (billing.view): docs/admin/PRICING_BUILD.md section 7. Every amount shown is
// the database's; the percent is sent in basis points (10% = 1000). Above 0% it waits for approval, and the pricing
// read shows only a discount in force.
// It is read again whenever the plan is (readAt), so a discount approved meanwhile shows; a percent typed and not yet
// requested stays as typed (CodeRabbit on #227).
function DiscountCard({ businessId, tier, interval, canEdit, labelId, onPricing, readAt }) {
  const [pricing, setPricing] = useState({ loading: true });   // { loading } | { unavailable } | { error } | { data }
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState({ ok: "", error: "", waiting: false });
  const held = useRef(null);
  const loadId = useRef(0);
  const edited = useRef(false);   // a percent typed and not requested yet: a read never overwrites it
  const waitingBp = useRef(null); // the percent that waits for approval
  const report = useRef(onPricing);
  report.current = onPricing;
  const load = async () => {
    const lid = ++loadId.current;
    setPricing((p) => ({ ...p, loading: true }));
    try {
      let data = null;
      try { data = readPlanPricing(await callOwnerFunction("business_plan_pricing", { businessId })); } catch (e) { if (!isUnknownAction(e)) throw e; }
      if (lid !== loadId.current) return;
      setPricing(data ? { data } : { unavailable: true });
      report.current?.(data);
      // the percent that waited is now in force: no longer "waiting". Not in force after a new read: the read can't
      // tell waiting from declined, so "waiting" is never claimed again; the field shows the percent in force and the
      // note says what is known (CodeAnt on #227)
      if (data && waitingBp.current !== null) {
        const asked = waitingBp.current;
        waitingBp.current = null;
        setSaid((data.discount?.percent_bp ?? 0) === asked ? { ok: "", error: "", waiting: false }
          : { ok: `Your request for ${bpText(asked)} isn't in force. It applies only once an approver approves it; a declined request changes nothing below.`, error: "", waiting: false });
      }
      // the field shows the percent in force, unless a percent is typed and not requested, or one still waits
      if (data && !edited.current && waitingBp.current === null) setText(bpInput(data.discount?.percent_bp));
    } catch (e) {
      if (lid === loadId.current) { setPricing({ error: friendlyError(e) }); report.current?.(null); }
    }
  };
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { Promise.resolve().then(load); }, [businessId, readAt]);

  const typed = percentToBp(text);
  const savedBp = pricing.data?.discount?.percent_bp ?? 0;
  const changed = typed.bp !== null && typed.bp !== savedBp;
  const saved = pricing.data?.plan;
  // the table is the saved plan's; with another plan selected it says which plan it is
  const other = saved && (saved.tier !== tier || saved.billing_interval !== interval);
  async function save() {
    if (busy || typed.bp === null) return;
    held.current = discountKey(held.current, typed.bp, () => `discount:${newKey()}`);
    setBusy(true); setSaid({ ok: "", error: "", waiting: false });
    try {
      const answer = await callOwnerFunction("plan_discount_save", { businessId, discountBp: typed.bp, idempotencyKey: held.current.key });
      // the answer is in: show its numbers and only then say what happened (UX-2)
      const data = readPlanPricing({ available: true, ...(answer.prices ?? {}) });
      setPricing({ data });
      report.current?.(data);
      held.current = null;
      const w = discountSaveWords(answer);
      edited.current = false;
      waitingBp.current = w.waiting ? typed.bp : null;
      // a discount waiting for approval keeps the percent typed on screen; the lines show what is in force
      if (!w.waiting) setText(bpInput(data.discount?.percent_bp));
      setSaid({ ok: w.text || "Check the discount below.", error: "", waiting: w.waiting });
    } catch (e) {
      setSaid({ ok: "", error: e?.code === "NOT_INSTALLED" ? NOT_INSTALLED : saveRefusal(e, friendlyError(e)), waiting: false });
    } finally {
      setBusy(false);
    }
  }

  return (
    <>
      <p>{DISCOUNT_NOTE}</p>
      {pricing.loading && !pricing.data ? <p className="ps-msg" role="status" aria-busy="true">Loading the discount…</p>
        : pricing.unavailable ? <p className="ps-msg" role="status">Discounts aren't available yet.</p>
        : pricing.error ? (
          <div className="ps-msg is-bad" role="alert">The discount didn't load: {pricing.error} Nothing was changed.{" "}
            <Button type="button" variant="outline" size="sm" onClick={load}>Try again</Button></div>
        ) : (
          <div className="ps-disc">
            <div className="ps-f">
              <label htmlFor={`${labelId}-pct`}>Discount</label>
              <div className="ps-affix" data-ro={!canEdit} data-invalid={Boolean(typed.error)}>
                <input id={`${labelId}-pct`} inputMode="decimal" value={text} readOnly={!canEdit || busy} aria-invalid={Boolean(typed.error) || undefined}
                  aria-describedby={typed.error ? `${labelId}-pct-err` : undefined}
                  onChange={(e) => { edited.current = true; setText(e.target.value); setSaid({ ok: "", error: "", waiting: false }); }} />
                <em aria-hidden="true">%</em>
              </div>
              {typed.error && <small id={`${labelId}-pct-err`} className="is-bad" role="alert">{typed.error}</small>}
              {changed && !typed.error && !said.waiting && <small>Not requested yet. The fee after the discount shows once it is approved.</small>}
              {canEdit && <Button type="button" variant="outline" className="tw:mt-3" onClick={save} disabled={busy || !changed}>{busy ? "Requesting…" : "Request discount"}</Button>}
              {!canEdit && <small>Changing the discount needs billing permission.</small>}
              {said.ok && <span className="ps-msg" role="status">{said.ok}</span>}
              {said.error && <span className="ps-msg is-bad" role="alert">{said.error}</span>}
            </div>
            {saved ? (
              <div aria-live="polite">
                {other && <p className="ps-small is-flush">Saved plan: {tierLabel(saved.tier)}, billed {saved.billing_interval}</p>}
                <dl className="ps-rows is-flush">
                  {discountLines(pricing.data).map(([k, v]) => <div key={k} className="ps-r"><dt>{k}</dt><dd>{v}</dd></div>)}
                </dl>
              </div>
            ) : <p className="ps-msg" aria-live="polite">Amounts appear after the plan is saved.</p>}
          </div>
        )}
    </>
  );
}
