// The business page's Add ons card (owner decision O7; docs/admin/ADDONS_BACKEND.md section 4): the add ons the
// business has, from the server's saved quote, and changing them with business_addons_set. A start or an increase is
// immediate; a stop or a decrease runs to the end of the month (the price list's rule), and the answer says when.
// Every change needs what the business asked for (5 to 300 characters) and an idempotency key; the database checks the
// permission, the two step sign in and the plan's rules again. A scheduled stop or decrease can be cancelled (sending
// the quantity it has now). While a save is on its way nothing can be edited, so the answer can't clear a newer edit.
// Words: wizard/addonsRules.js.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import "./plansOffers.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { isUnknownAction } from "../businessList.js";
import { readPriceList } from "./priceList.js";
import { SAVE_UNCONFIRMED, addonRefusal, cardChanges, changeLines, numbersNeeded, quoteView, readQuote, saveReceipt, stepLimit, withNumbers } from "../wizard/addonsRules.js";
import NumberPicker from "../wizard/NumberPicker";
import { Stepper } from "../wizard/AddonsStep";

const newKey = () => `addonsset.${typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(16).slice(2)}`}`;

export default function BusinessAddons({ businessId, canManage, canTelephony = false }) {
  const [quote, setQuote] = useState(undefined);
  const [catalog, setCatalog] = useState(null);
  const [error, setError] = useState("");
  const [want, setWant] = useState({});
  const [keep, setKeep] = useState([]);     // codes whose scheduled stop or decrease is to be cancelled
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState({ lines: [], bad: "" });
  const key = useRef(null);
  const [numbers, setNumbers] = useState([]);

  const load = useCallback(async () => {
    try {
      const [q, c] = await Promise.all([callOwnerFunction("business_addons_quote", { businessId }), callOwnerFunction("pricing_catalog").catch(() => null)]);
      if (q?.available === false) { setQuote(null); return; }
      // an incomplete answer is an error, never "no add ons yet"
      if (!readQuote(q)) { setQuote(false); setError("The add ons answer was incomplete, so they can't be shown."); return; }
      setQuote(q);
      setCatalog(c && c.available !== false ? readPriceList(c) : null);
      setError("");
    } catch (e) {
      if (isUnknownAction(e) || e?.status === 503) { setQuote(null); return; }
      if (e?.code === "PLAN_REQUIRED") { setQuote(false); setError("No plan is saved yet, so there are no add ons."); return; }
      setQuote(false); setError(addonRefusal(e).replace(" Nothing was changed.", ""));
    }
  }, [businessId]);
  useEffect(() => { Promise.resolve().then(load); }, [load]);

  const lines = useMemo(() => (quote ? (quote.monthly_addons ?? []).filter((l) => !l.included_in_plan) : []), [quote]);
  const names = Object.fromEntries(lines.map((l) => [l.code, l.name]));
  const now = Object.fromEntries(lines.map((l) => [l.code, l.quantity]));
  const changes = cardChanges(lines, want, keep);
  const setOne = (code, n) => { setKeep((k) => k.filter((c) => c !== code)); setWant((w) => ({ ...w, [code]: Math.max(0, n) })); };
  const keepNow = (code) => { setWant((w) => { const rest = { ...w }; delete rest[code]; return rest; }); setKeep((k) => (k.includes(code) ? k : [...k, code])); };
  const need = numbersNeeded(now, { ...now, ...want });
  const body = withNumbers(changes, numbers.slice(0, need));
  const changesKey = JSON.stringify(body);

  async function save() {
    if (!key.current || key.current.changes !== changesKey || key.current.reason !== reason.trim()) key.current = { changes: changesKey, reason: reason.trim(), key: newKey() };
    setBusy(true); setSaid({ lines: [], bad: "" });
    try {
      const a = await callOwnerFunction("business_addons_set", { businessId, changes: body, reason: reason.trim(), idempotencyKey: key.current.key });
      // only a recognized answer with a valid saved quote clears the draft; otherwise the draft and its key stay
      const got = saveReceipt(a);
      if (!got) { setSaid({ lines: [], bad: SAVE_UNCONFIRMED }); return; }
      setSaid({ lines: a.result === "unchanged" ? ["No changes to save."] : changeLines(a, names), bad: "" });
      setQuote(got.quote);
      setWant({}); setKeep([]); setReason(""); setNumbers([]); key.current = null;
    } catch (e) {
      setSaid({ lines: [], bad: addonRefusal(e, names) });
    } finally { setBusy(false); }
  }

  const v = quote ? quoteView(quote, names) : null;
  return (
    <section className="po-card" aria-labelledby="po-bao-title">
      <h3 id="po-bao-title">Add ons</h3>
      {quote === undefined ? <p className="po-muted" role="status">Loading add ons…</p>
        : quote === null ? <p className="po-muted po-m0">Add ons aren't on this server yet.</p>
          : quote === false ? <p className={error.startsWith("No plan") ? "po-muted po-m0" : "po-error po-m0"} role={error.startsWith("No plan") ? undefined : "alert"}>{error}{error.startsWith("No plan") ? "" : " Nothing was changed."}</p>
            : (
              <>
                {v.notices.length > 0 && <ul className="po-does po-doesnt po-mb" role="note">{v.notices.map((t) => <li key={t}>{t}</li>)}</ul>}
                {v.pending
                  ? <p className="po-muted po-mb">Monthly: <b>{v.before}</b>. After the discount on the plan fee, pending approval: {v.monthly}. {v.waiting} {v.charging} Starting or adding one is immediate; stopping or lowering one runs to the end of the month.</p>
                  : <p className="po-muted po-mb">Monthly, after the discount on the plan fee: <b>{v.monthly}</b>. {v.charging} Starting or adding one is immediate; stopping or lowering one runs to the end of the month.</p>}
                {!lines.length ? <p className="po-muted">No add ons yet.</p> : (
                  <div className="po-rows">
                    {lines.map((l) => {
                      const q = want[l.code] ?? l.quantity;
                      return (
                        <div key={l.code} className="po-aitem">
                          <span><b>{l.name}</b><span className="po-pr">{l.stop_at ? `${l.quantity} now, ${l.quantity_after_stop} from ${new Date(l.stop_at).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" })}` : `${l.quantity} now`}{l.warning ? `, ${l.warning === "QUANTITY_LIMIT" ? "more than the plan allows" : "not on this plan any more"}` : ""}</span></span>
                          {canManage && (l.code !== "extra_phone_number" || canTelephony) ? (
                            <span className="po-acts">
                              <Stepper name={l.name} value={q} max={l.max_quantity ?? null} room={catalog && quote?.plan?.tier ? (stepLimit(catalog, quote.plan.tier, { ...now, ...want }, l.code)) : null} onChange={(n) => setOne(l.code, n)} disabled={busy} />
                              {l.stop_at && (keep.includes(l.code) ? <span className="po-pill">Keeps {l.quantity}</span>
                                : <button type="button" className="po-link" onClick={() => keepNow(l.code)} disabled={busy} aria-label={`Cancel scheduled change for ${l.name}`}>Cancel scheduled change</button>)}
                            </span>
                          ) : <span className="po-pill">{l.quantity}</span>}
                        </div>
                      );
                    })}
                  </div>
                )}
                {canManage && changes.length > 0 && (
                  <div className="bd-confirm" role="group" aria-labelledby="po-bao-confirm">
                    <h3 id="po-bao-confirm">Change {changes.length} {changes.length === 1 ? "add on" : "add ons"}?</h3>
                    <NumberPicker need={need} chosen={numbers.slice(0, need)} onChange={setNumbers} disabled={busy} />
                    <label className="po-field"><span>What the business asked for</span><span className="po-inp"><input value={reason} maxLength={300} onChange={(e) => setReason(e.target.value)} disabled={busy} /></span></label>
                    <div className="ic-actions">
                      <button type="button" className="owner-secondary-button" onClick={() => { setWant({}); setKeep([]); setReason(""); }} disabled={busy}>Undo</button>
                      <button type="button" className="owner-secondary-button" onClick={save} disabled={busy || reason.trim().length < 5 || numbers.length < need}>{busy ? "Saving…" : "Save changes"}</button>
                    </div>
                  </div>
                )}
                {said.bad && <p className="po-error" role="alert">{said.bad}</p>}
                {said.lines.length > 0 && <ul className="po-does po-mt" role="status">{said.lines.map((t) => <li key={t}>{t}</li>)}</ul>}
                {canManage && <p className="po-muted po-mt">To add a new add on, open the business's setup at the Add ons step. Usage packs are given as packs.</p>}
              </>
            )}
    </section>
  );
}
