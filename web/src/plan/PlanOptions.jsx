// Options: the free trial (off by default; only the Zella Voice owner or the partner turns it on), the receptionist's
// languages (English, Spanish or both, included in every plan) and the discount on the plan fee (every discount needs
// the owner's or the partner's approval). The server decides each one (NN-6).
import { useEffect, useId, useRef, useState } from "react";
import { Icon } from "../Icon";
import { friendlyError } from "../admin/adminOps";
import { saveRefusal } from "../admin/plans.js";
import { isUnknownAction } from "../businessList.js";
import { callOwnerFunction } from "../wizard/api";
import { DISCOUNT_NOTE, bpInput, discountKey, discountLines, percentToBp, readPlanPricing } from "../admin/planDiscount.js";
import { discountSaveWords, trialView } from "./planModel.js";

const newKey = () => (crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(16).slice(2)}`);

export function PlanOptions({ businessId, tier, trial, onTrial, languages, onLanguages, canTrial, readOnly, settings, canEditDiscount, onPricing }) {
  const id = useId();
  const t = trialView({ canTrial, readOnly, settings });
  // a trial already on in the saved plan may be kept by someone who can't turn one on; nobody else changes it
  const trialLocked = readOnly || (!canTrial && !trial);
  const trialOffOnly = !readOnly && !canTrial && trial;
  const toggleLang = (code) => {
    if (readOnly) return;
    const on = languages.includes(code);
    if (on && languages.length === 1) return;   // at least one stays on (the server checks too)
    onLanguages(on ? languages.filter((l) => l !== code) : [...languages, code].sort());
  };
  return (
    <section className="ps-card" aria-labelledby={`${id}-h`}>
      <h2 id={`${id}-h`}>Options</h2>
      <div className="ps-opt is-first">
        <div className="ps-opt-txt">
          <b id={`${id}-trial`}>Free trial</b>
          <p id={`${id}-trial-d`}>{t.text}</p>
          {(t.locked || trialOffOnly) && (
            <p className="ps-locked"><Icon name="lock" />{trialOffOnly ? "This plan has a free trial. You can keep it or turn it off; only the Zella Voice owner or the partner can turn one on." : t.locked}</p>
          )}
        </div>
        <button type="button" className="ps-switch" role="switch" aria-checked={trial} aria-labelledby={`${id}-trial`} aria-describedby={`${id}-trial-d`}
          aria-disabled={trialLocked || undefined} onClick={() => { if (!trialLocked) onTrial(!trial); }} />
      </div>
      <div className="ps-opt">
        <div className="ps-opt-txt">
          <b id={`${id}-lang`}>Receptionist languages</b>
          <p>English, Spanish or both: included in every plan. Choose at least one.</p>
          <div className="ps-langs" role="group" aria-labelledby={`${id}-lang`}>
            {[["en", "English"], ["es", "Spanish"]].map(([code, text]) => {
              const on = languages.includes(code);
              return (
                <button key={code} type="button" className="ps-lang" role="checkbox" aria-checked={on} aria-disabled={readOnly || undefined}
                  onClick={() => toggleLang(code)}>{on && <Icon name="check" />}{text}</button>
              );
            })}
          </div>
        </div>
      </div>
      <div className="ps-opt">
        <div className="ps-opt-txt">
          <b id={`${id}-disc`}>Discount on the plan fee</b>
          {tier === "custom"
            ? <p>Custom plans have no discount. Agree the price above instead.</p>
            : <DiscountCard businessId={businessId} canEdit={canEditDiscount && !readOnly} labelId={`${id}-disc`} onPricing={onPricing} />}
        </div>
      </div>
    </section>
  );
}

const NOT_INSTALLED = "Discounts aren't installed on this server yet. Nothing was saved.";

// The discount on the plan fee (owner decision P3), saved on its own with plan_discount_save (billing.manage) and read
// back with business_plan_pricing (billing.view): docs/admin/PRICING_BUILD.md section 7. Every amount shown is the
// server's; the percent is sent in basis points (10% = 1000). Above 0% it waits for the owner's or partner's approval,
// and the pricing read shows only a discount in force.
function DiscountCard({ businessId, canEdit, labelId, onPricing }) {
  const [pricing, setPricing] = useState({ loading: true });   // { loading } | { unavailable } | { error } | { data }
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState({ ok: "", error: "", waiting: false });
  const held = useRef(null);
  const loadId = useRef(0);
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
      if (data) setText(bpInput(data.discount?.percent_bp));
    } catch (e) {
      if (lid === loadId.current) { setPricing({ error: friendlyError(e) }); report.current?.(null); }
    }
  };
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { Promise.resolve().then(load); }, [businessId]);

  const typed = percentToBp(text);
  const savedBp = pricing.data?.discount?.percent_bp ?? 0;
  const changed = typed.bp !== null && typed.bp !== savedBp;
  async function save() {
    if (busy || typed.bp === null) return;
    held.current = discountKey(held.current, typed.bp, () => `discount:${newKey()}`);
    setBusy(true); setSaid({ ok: "", error: "", waiting: false });
    try {
      const answer = await callOwnerFunction("plan_discount_save", { businessId, discountBp: typed.bp, idempotencyKey: held.current.key });
      // the server answered: show its numbers and only then say what happened (UX-2)
      const data = readPlanPricing({ available: true, ...(answer.prices ?? {}) });
      setPricing({ data });
      report.current?.(data);
      held.current = null;
      const w = discountSaveWords(answer);
      // a discount waiting for approval keeps the percent typed on screen; the lines show what is in force
      if (!w.waiting) setText(bpInput(data.discount?.percent_bp));
      setSaid({ ok: w.text || "The server answered. Check the discount below.", error: "", waiting: w.waiting });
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
        : pricing.unavailable ? <p className="ps-msg" role="status">Discounts aren't on this server yet. Nothing was changed.</p>
        : pricing.error ? (
          <div className="ps-msg is-bad" role="alert">The discount didn't load: {pricing.error} Nothing was changed.{" "}
            <button type="button" className="ps-btn sm" onClick={load}>Try again</button></div>
        ) : (
          <div className="ps-disc">
            <div className="ps-f">
              <label htmlFor={`${labelId}-pct`}>Discount</label>
              <div className="ps-affix" data-ro={!canEdit} data-invalid={Boolean(typed.error)}>
                <input id={`${labelId}-pct`} inputMode="decimal" value={text} readOnly={!canEdit || busy} aria-invalid={Boolean(typed.error) || undefined}
                  onChange={(e) => { setText(e.target.value); setSaid({ ok: "", error: "", waiting: false }); }} />
                <em aria-hidden="true">%</em>
              </div>
              {typed.error && <small className="is-bad" role="alert">{typed.error}</small>}
              {changed && !typed.error && !said.waiting && <small>Not saved yet. The fee after the discount shows once it is approved.</small>}
              {canEdit && <button type="button" className="ps-btn sm" onClick={save} disabled={busy || !changed}>{busy ? "Saving…" : "Save discount"}</button>}
              {!canEdit && <small>Changing the discount needs billing permission.</small>}
              {said.ok && <span className="ps-msg" role="status">{said.ok}</span>}
              {said.error && <span className="ps-msg is-bad" role="alert">{said.error}</span>}
            </div>
            <dl className="ps-rows" style={{ margin: 0 }} aria-live="polite">
              {discountLines(pricing.data).map(([k, v]) => <div key={k} className="ps-r"><dt>{k}</dt><dd>{v}</dd></div>)}
            </dl>
          </div>
        )}
    </>
  );
}
