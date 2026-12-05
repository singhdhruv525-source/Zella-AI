// The setup wizard's Add ons step (owner decision O7; the owner-approved mock-up of 2 Dec 2026), right after Plan and
// pricing: the add ons the business wants, only those its plan allows, with the price list's prices and quantity
// limits, and the live total beside them from the server's draft quote (business_addons_quote, docs/admin/
// ADDONS_BACKEND.md section 4): the plan fee, the discount on the plan fee only, each add on, the setup fee and one-off
// packs, never charged. Saving sends the whole list (setup_save_addons) with an idempotency key; the database checks
// every rule again and records the step. Self-contained: the wizard adds it with one line,
//   {STEPS[step].key === "addons" && <AddonsStep businessId={businessId} onDirty={setStepDirty} />}
// Rules and words: wizard/addonsRules.js.
import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from "react";
import "../admin/plansOffers.css";
import { callOwnerFunction } from "./api";
import { isUnknownAction } from "../businessList.js";
import { readPriceList } from "../admin/priceList.js";
import { SAVE_UNCONFIRMED, addonGroups, addonRefusal, numbersNeeded, quoteView, readQuote, saveReceipt, selectionList, stepLimit, withNumbers } from "./addonsRules.js";
import NumberPicker from "./NumberPicker";
import { isPlatformOwner } from "../lib/platformOwner.js";

const newKey = () => `addons-${typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(16).slice(2)}`}`;
const fromQuote = (q) => Object.fromEntries([...(q?.monthly_addons ?? []), ...(q?.one_off_packs ?? [])].filter((l) => !l.included_in_plan).map((l) => [l.code, l.quantity]));

export function Stepper({ name, value, max, room, onChange, disabled = false }) {
  const more = room === null ? max === null || value < max : room > 0;
  return (
    <span className="po-step">
      <button type="button" aria-label={`One fewer ${name}`} disabled={disabled || value <= 0} onClick={() => onChange(value - 1)}>-</button>
      <output aria-label={`${name}, quantity`}>{value}</output>
      <button type="button" aria-label={`One more ${name}`} disabled={disabled || !more} onClick={() => onChange(value + 1)}>+</button>
      {max !== null && <small>up to {max}</small>}
    </span>
  );
}

export function QuotePanel({ quote, state, planName, names }) {
  if (state === "loading") return <div className="po-tot" role="status"><span className="po-muted">Working out the total…</span></div>;
  if (state === "error") return <div className="po-tot" role="alert"><span className="po-error">{quote}</span></div>;
  if (!quote) return <div className="po-tot"><span className="po-muted">The total shows once the server can price add ons.</span></div>;
  const v = quoteView(quote, names);
  return (
    <>
      {v.notices.length > 0 && (
        <div className="po-tot" role="note"><span className="po-muted">Notices, records only: nothing was sent</span><ul className="po-does po-doesnt">{v.notices.map((t) => <li key={t}>{t}</li>)}</ul></div>
      )}
      <div className="po-tot" aria-live="polite">
        <span className="po-muted">Each month, after the discount</span>
        <span className="po-big">{v.monthly}</span>
        <dl className="po-tl">{v.monthlyLines.map(([k, val]) => <div key={k}><dt>{k}</dt><dd>{val}</dd></div>)}</dl>
        {v.waiting && <p className="po-payoff po-m0">{v.waiting}</p>}
        {v.incomplete && <p className="po-error po-m0">{v.incomplete}</p>}
      </div>
      <div className="po-tot">
        <span className="po-muted">First month{planName ? `, ${planName}` : ""}</span>
        <span className="po-big">{v.first}</span>
        <dl className="po-tl">{v.firstLines.map(([k, val]) => <div key={k}><dt>{k}</dt><dd>{val}</dd></div>)}</dl>
        <div className="po-payoff">{v.charging}</div>
      </div>
    </>
  );
}

export default function AddonsStep({ businessId, onDirty, onSaved }) {
  const [catalog, setCatalog] = useState(null);
  const [saved, setSaved] = useState(undefined);      // the saved quote; null: not on this server
  const [loadError, setLoadError] = useState("");
  const [sel, setSel] = useState({});
  const [quote, setQuote] = useState(null);
  const [qState, setQState] = useState("loading");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState({ text: "", bad: false });
  const key = useRef(null);
  const ask = useRef(0);
  const [numbers, setNumbers] = useState([]);
  const [telephony, setTelephony] = useState(false);
  useEffect(() => {
    let live = true;
    callOwnerFunction("me_admin").then((m) => live && setTelephony(isPlatformOwner(m) || Boolean(m?.permissions?.includes("telephony.manage")))).catch(() => {});
    return () => { live = false; };
  }, []);

  const load = useCallback(async () => {
    setLoadError("");
    try {
      const [c, q] = await Promise.all([callOwnerFunction("pricing_catalog"), callOwnerFunction("business_addons_quote", { businessId })]);
      setCatalog(c?.available === false ? null : readPriceList(c));
      if (q?.available === false) { setSaved(null); return; }
      // an incomplete answer is an error, never an empty list of add ons
      if (!readQuote(q)) { setLoadError("The add ons answer was incomplete."); setSaved(false); return; }
      setSaved(q); setSel(fromQuote(q)); setQuote(q); setQState("ready");
    } catch (e) {
      if (isUnknownAction(e) || e?.status === 503) { setSaved(null); return; }
      setLoadError(addonRefusal(e).replace(/ Nothing was changed\.$/, ""));
      setSaved(false);
    }
  }, [businessId]);
  useEffect(() => { Promise.resolve().then(load); }, [load]);

  const tier = saved?.plan?.tier;
  const list = useMemo(() => selectionList(sel), [sel]);
  const listKey = JSON.stringify(list);
  const savedKey = JSON.stringify(selectionList(fromQuote(saved)));
  const dirty = Boolean(saved) && listKey !== savedKey;
  useEffect(() => { onDirty?.(dirty); }, [dirty, onDirty]);

  // the live total: the server's draft quote, debounced; only the latest answer is shown
  useEffect(() => {
    if (!saved || !dirty) return;
    const mine = ++ask.current;
    const t = setTimeout(async () => {
      setQState("loading");
      try {
        const q = await callOwnerFunction("business_addons_quote", { businessId, addons: list });
        if (mine !== ask.current) return;
        if (readQuote(q)) { setQuote(q); setQState("ready"); } else { setQuote("The total didn't come back complete, so it can't be worked out."); setQState("error"); }
      } catch (e) {
        if (mine === ask.current) { setQuote(addonRefusal(e, Object.fromEntries((catalog?.addons ?? []).map((a) => [a.code, a.name]))).replace(" Nothing was changed.", " The total can't be worked out.")); setQState("error"); }
      }
    }, 400);
    return () => clearTimeout(t);
    // listKey stands for list
  }, [listKey, saved, dirty, businessId, catalog]); // eslint-disable-line react-hooks/exhaustive-deps

  const names = useMemo(() => Object.fromEntries((catalog?.addons ?? []).map((a) => [a.code, a.name])), [catalog]);
  const setQ = (code, q) => { setMsg({ text: "", bad: false }); setSel((s) => ({ ...s, [code]: Math.max(0, q) })); };

  // while a save is on its way every control is disabled, so the saved answer can't replace a newer edit
  async function save() {
    if (busy) return;
    const need = numbersNeeded(fromQuote(saved), sel);
    if (numbers.length < need) { setMsg({ text: `Choose a number for each extra number added: ${need - numbers.length} more. Nothing was saved.`, bad: true }); return; }
    const body = withNumbers(list, numbers.slice(0, need));
    const sent = JSON.stringify(body);
    if (!key.current || key.current.list !== sent) key.current = { list: sent, key: newKey() };
    setBusy(true); setMsg({ text: "", bad: false });
    try {
      const a = await callOwnerFunction("setup_save_addons", { businessId, addons: body, idempotencyKey: key.current.key });
      // success only on a recognized answer with a valid saved quote; otherwise the draft, numbers and key stay
      const got = saveReceipt(a);
      if (!got) { setMsg({ text: SAVE_UNCONFIRMED, bad: true }); return; }
      setMsg({ text: got.text, bad: false });
      setSaved(got.quote); setQuote(got.quote); setSel(fromQuote(got.quote)); setQState("ready");
      key.current = null; setNumbers([]);
      onSaved?.(a);
    } catch (e) {
      setMsg({ text: addonRefusal(e, names), bad: true });
    } finally { setBusy(false); }
  }

  if (saved === undefined) return <div className="po-card" role="status"><p className="po-muted po-m0">Loading add ons…</p></div>;
  if (saved === false) return <div className="po-card" role="alert"><p className="po-error po-m0">Add ons didn't load. {loadError} Nothing was changed.</p><button type="button" className="owner-secondary-button po-mt" onClick={load}>Try again</button></div>;
  if (saved === null || !catalog) return <div className="po-card"><h3>Add ons</h3><p className="po-muted po-m0">Add ons aren't on this server yet. Nothing here can be saved.</p></div>;
  const planName = saved.plan?.name || tier;
  const groups = addonGroups(catalog, tier, { telephony });
  const need = numbersNeeded(fromQuote(saved), sel);

  return (
    <div className="po-ao">
      <section className="po-aobody" aria-labelledby="po-ao-title">
        <div className="po-card">
          <h3 id="po-ao-title">Add ons</h3>
          <p className="po-muted po-m0">What this business wants on top of {planName}. Prices are from the price list and only what {planName} allows is offered. Add ons can be changed later from the business page.</p>
        </div>
        {groups.map((g) => (
          <section key={g.key} className={`po-agroup${g.oneOff ? " is-once" : ""}`} aria-label={g.title}>
            <h3>{g.title}<small>{g.oneOff ? "Paid once" : "Monthly"}</small></h3>
            {g.note && <p>{g.note}</p>}
            {g.items.map((i) => {
              const q = Number(sel[i.code]) || 0;
              return (
                <Fragment key={i.code}>
                <div className={`po-aitem${i.pickable ? "" : " is-off"}`}>
                  <span><b>{i.name}</b><span className="po-pr">{i.pickable ? i.price : i.note ?? ""}</span></span>
                  {!i.pickable ? <span className={`po-pill${/^Included/.test(i.state) ? " is-inc" : ""}`}>{i.state}</span>
                    : i.stepper ? <Stepper name={i.name} value={q} max={i.max} room={stepLimit(catalog, tier, sel, i.code)} onChange={(n) => setQ(i.code, n)} disabled={busy} />
                      : <button type="button" className="po-add" aria-pressed={q > 0} disabled={busy || (q === 0 && stepLimit(catalog, tier, sel, i.code) === 0)}
                        aria-label={`${q ? "Remove" : "Add"} ${i.name}`} onClick={() => setQ(i.code, q ? 0 : 1)}>{q ? "Added" : "Add"}</button>}
                </div>
                {i.code === "extra_phone_number" && <NumberPicker need={need} chosen={numbers.slice(0, need)} disabled={busy} onChange={(n) => { setNumbers(n); setMsg({ text: "", bad: false }); }} />}
                </Fragment>
              );
            })}
          </section>
        ))}
        <div className="po-savebar">
          <span className={`po-msg${msg.bad ? " is-bad" : ""}`} role="status">{msg.text || (dirty ? "Unsaved changes." : "Nothing changed since the last save.")}</span>
          <button type="button" className="owner-primary-button" onClick={save} disabled={busy}>{busy ? "Saving…" : "Save add ons"}</button>
        </div>
      </section>
      <aside className="po-prev" aria-label="Live total">
        <QuotePanel quote={dirty ? quote : saved} state={dirty ? qState : "ready"} planName={planName} names={names} />
      </aside>
    </div>
  );
}
