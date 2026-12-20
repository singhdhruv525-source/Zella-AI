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
import { SAVE_UNCONFIRMED, addonRefusal, cardChanges, changeLines, numberOrderLines, numbersNeeded, quoteView, readQuote, replacementChange, saveReceipt, stepLimit, withNumbers } from "../wizard/addonsRules.js";
import NumberPicker from "../wizard/NumberPicker";
import { Stepper } from "../wizard/AddonsStep";
import { viewerZone } from "../lib/time";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

const FIELD = "tw:h-[var(--zella-tap-min)] tw:w-full tw:rounded-[var(--zella-radius-control)] tw:border tw:border-input tw:bg-background tw:px-3 tw:text-sm tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:disabled:opacity-50";

// a confirm box inside the card, with a reason and Go back (the change waits for this box's own button)
function Confirm({ id, title, children }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-alt)] tw:p-4" role="group" aria-labelledby={id}>
      <h3 id={id} className="tw:m-0 tw:text-sm tw:font-semibold">{title}</h3>{children}
    </div>
  );
}

const newKey = () => `addonsset.${typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(16).slice(2)}`}`;

// refresh: the business page's latest read; when it changes (Refresh, a save elsewhere) the quote is read again, so a
// save never starts from a quantity another admin has since changed (CodeAnt on #816)
export default function BusinessAddons({ businessId, canManage, canTelephony = false, refresh = null }) {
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

  // only the newest read lands, and Try again is off while one runs (UX-4)
  const asked = useRef(0);
  const [retrying, setRetrying] = useState(false);
  const load = useCallback(async () => {
    const mine = ++asked.current;
    setRetrying(true);
    try {
      const [q, c] = await Promise.all([callOwnerFunction("business_addons_quote", { businessId }), callOwnerFunction("pricing_catalog").catch(() => null)]);
      if (mine !== asked.current) return;
      if (q?.available === false) { setQuote(null); return; }
      // an incomplete answer is an error, never "no add ons yet"
      if (!readQuote(q)) { setQuote(false); setError("The add ons answer was incomplete, so they can't be shown."); return; }
      setQuote(q);
      // the draft was made from the numbers this quote replaces, so it goes with them (CodeAnt on #816)
      setWant({}); setKeep([]); setReason(""); setNumbers([]); key.current = null;
      setCatalog(c && c.available !== false ? readPriceList(c) : null);
      setError("");
    } catch (e) {
      if (mine !== asked.current) return;
      if (isUnknownAction(e) || e?.status === 503) { setQuote(null); return; }
      if (e?.code === "PLAN_REQUIRED") { setQuote(false); setError("No plan is saved yet, so there are no add ons."); return; }
      setQuote(false); setError(addonRefusal(e).replace(" Nothing was changed.", ""));
    } finally { if (mine === asked.current) setRetrying(false); }
    // refresh is read only to start a new read when the page refreshes
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, refresh]);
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
    if (retrying) return;   // a quote read is on its way: never save from the quantity it replaces
    if (!key.current || key.current.changes !== changesKey || key.current.reason !== reason.trim()) key.current = { changes: changesKey, reason: reason.trim(), key: newKey() };
    setBusy(true); setSaid({ lines: [], bad: "" });
    try {
      const a = await callOwnerFunction("business_addons_set", { businessId, changes: body, reason: reason.trim(), idempotencyKey: key.current.key });
      // only a recognized answer with a valid saved quote clears the draft; otherwise the draft and its key stay
      const got = saveReceipt(a);
      if (!got) { setSaid({ lines: [], bad: SAVE_UNCONFIRMED }); return; }
      asked.current++; setRetrying(false);   // a confirmed save is newer than any read still on its way
      setSaid({ lines: a.result === "unchanged" ? ["No changes to save."] : changeLines(a, names), bad: "" });
      setQuote(got.quote);
      setWant({}); setKeep([]); setReason(""); setNumbers([]); key.current = null;
    } catch (e) {
      setSaid({ lines: [], bad: addonRefusal(e, names) });
    } finally { setBusy(false); }
  }

  // a failed number order is replaced by a save at the same quantity naming a new number (owner decision, 4 Dec 2026)
  const [replace, setReplace] = useState(null);   // { picked: [], reason, key }
  const orders = quote ? numberOrderLines(quote) : [];
  const extra = lines.find((l) => l.code === "extra_phone_number");
  const extraFinal = extra ? (extra.stop_at ? extra.quantity_after_stop : extra.quantity) : 0;
  async function askReplacement() {
    if (retrying || !replace || replace.picked.length !== 1 || replace.reason.trim().length < 5) return;
    setBusy(true); setSaid({ lines: [], bad: "" });
    try {
      const a = await callOwnerFunction("business_addons_set", { businessId, changes: replacementChange(extraFinal, replace.picked[0]),
        reason: replace.reason.trim(), idempotencyKey: replace.key });
      const got = saveReceipt(a);
      if (!got) { setSaid({ lines: [], bad: SAVE_UNCONFIRMED }); return; }
      asked.current++; setRetrying(false);   // a confirmed save is newer than any read still on its way
      setSaid({ lines: [`Replacement number requested: ${replace.picked[0]}. Nothing is bought until another owner approves it.`], bad: "" });
      setQuote(got.quote); setReplace(null);
    } catch (e) {
      setSaid({ lines: [], bad: addonRefusal(e, names) });
    } finally { setBusy(false); }
  }

  const v = quote ? quoteView(quote, names) : null;
  const muted = "tw:m-0 tw:text-sm tw:text-muted-foreground";
  return (
    <Card className="tw:min-w-0" aria-labelledby="po-bao-title">
      <CardHeader><CardTitle><h2 id="po-bao-title" className="tw:m-0 tw:text-base tw:font-semibold">Add ons</h2></CardTitle></CardHeader>
      <CardContent className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3">
      {quote === undefined ? <StateView state="loading" rows={2} />
        : quote === null ? <p className={muted}>Add ons aren't on this server yet.</p>
          : quote === false ? (error.startsWith("No plan") ? <p className={muted}>{error}</p>
            : <StateView state="error" title="Add ons didn't load" detail={`${error} Nothing was changed.`} onRetry={load} retrying={retrying} />)
            : (
              <>
                {v.notices.length > 0 && <ul className="tw:m-0 tw:list-disc tw:ps-5 tw:text-sm" role="note">{v.notices.map((t) => <li key={t}>{t}</li>)}</ul>}
                {v.pending && v.waitingInTotal
                  ? <p className={muted}>Monthly: <b className="tw:text-foreground">{v.before}</b>. After the discount on the plan fee, pending approval: {v.monthly}. {v.waiting} {v.charging} Starting or adding one is immediate; stopping or lowering one runs to the end of the month.</p>
                  : <p className={muted}>Monthly, after the discount on the plan fee: <b className="tw:text-foreground">{v.monthly}</b>. {v.pending ? `${v.waiting} ` : ""}{v.charging} Starting or adding one is immediate; stopping or lowering one runs to the end of the month.</p>}
                {!lines.length ? <p className={muted}>No add ons yet.</p> : (
                  <div className="tw:flex tw:flex-col tw:divide-y">
                    {lines.map((l) => {
                      const q = want[l.code] ?? l.quantity;
                      return (
                        <div key={l.code} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0 tw:last:pb-0">
                          <span className="tw:min-w-0 tw:text-sm"><b className="tw:block tw:font-medium">{l.name}</b><span className="tw:text-muted-foreground">{l.stop_at ? `${l.quantity} now, ${l.quantity_after_stop} from ${new Date(l.stop_at).toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", year: "numeric" })}` : `${l.quantity} now`}{l.warning ? `, ${l.warning === "QUANTITY_LIMIT" ? "more than the plan allows" : "not on this plan any more"}` : ""}</span></span>
                          {canManage && (l.code !== "extra_phone_number" || canTelephony) ? (
                            <span className="po-acts tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                              <Stepper name={l.name} value={q} max={l.max_quantity ?? null} room={catalog && quote?.plan?.tier ? (stepLimit(catalog, quote.plan.tier, { ...now, ...want }, l.code)) : null} onChange={(n) => setOne(l.code, n)} disabled={busy || retrying} />
                              {l.stop_at && (keep.includes(l.code) ? <StatusBadge tone="info">{`Keeps ${l.quantity}`}</StatusBadge>
                                : <Button type="button" variant="link" size="sm" className="tw:h-auto tw:px-0" onClick={() => keepNow(l.code)} disabled={busy || retrying} aria-label={`Cancel scheduled change for ${l.name}`}>Cancel scheduled change</Button>)}
                            </span>
                          ) : <StatusBadge tone="neutral">{String(l.quantity)}</StatusBadge>}
                        </div>
                      );
                    })}
                  </div>
                )}
                {orders.length > 0 && (
                  <div className="tw:flex tw:flex-col tw:gap-2" aria-labelledby="po-bao-orders">
                    <h3 id="po-bao-orders" className="tw:m-0 tw:text-sm tw:font-semibold">Number orders for extra numbers</h3>
                    <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">{orders.map((o) => (
                      <li key={o.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span>{o.text}</span>
                        {o.retry && canManage && canTelephony && !replace && (
                          <Button type="button" variant="link" size="sm" className="tw:h-auto tw:px-0" onClick={() => setReplace({ picked: [], reason: "", key: newKey() })} disabled={busy}>Ask for a replacement number</Button>
                        )}
                      </li>))}
                    </ul>
                    {orders.some((o) => o.retry) && !canTelephony && <p className={muted}>Asking for a replacement number needs telephony permission.</p>}
                  </div>
                )}
                {replace && (
                  <Confirm id="po-bao-replace" title="Ask for a replacement number?">
                    <p className={muted}>The failed order stays on record. Nothing is bought until another owner approves the new request.</p>
                    <NumberPicker need={1} chosen={replace.picked} onChange={(picked) => setReplace((r) => ({ ...r, picked, key: newKey() }))} disabled={busy} />
                    <label htmlFor="po-bao-replace-reason" className="tw:flex tw:flex-col tw:gap-2 tw:text-sm"><span className="tw:font-medium">Why the business wants a replacement number</span><input id="po-bao-replace-reason" className={FIELD} value={replace.reason} maxLength={300} onChange={(e) => setReplace((r) => ({ ...r, reason: e.target.value, key: newKey() }))} disabled={busy} /></label>
                    <div className="tw:flex tw:flex-wrap tw:justify-end tw:gap-2">
                      <Button type="button" variant="ghost" onClick={() => setReplace(null)} disabled={busy}>Go back</Button>
                      <Button type="button" variant="outline" onClick={askReplacement} disabled={busy || retrying || replace.picked.length !== 1 || replace.reason.trim().length < 5}>{busy ? "Asking…" : "Ask for this number"}</Button>
                    </div>
                  </Confirm>
                )}
                {canManage && changes.length > 0 && (
                  <Confirm id="po-bao-confirm" title={`Change ${changes.length} ${changes.length === 1 ? "add on" : "add ons"}?`}>
                    <NumberPicker need={need} chosen={numbers.slice(0, need)} onChange={setNumbers} disabled={busy || retrying} />
                    <label htmlFor="po-bao-confirm-reason" className="tw:flex tw:flex-col tw:gap-2 tw:text-sm"><span className="tw:font-medium">What the business asked for</span><input value={reason} id="po-bao-confirm-reason" className={FIELD} maxLength={300} onChange={(e) => setReason(e.target.value)} disabled={busy || retrying} /></label>
                    <div className="tw:flex tw:flex-wrap tw:justify-end tw:gap-2">
                      <Button type="button" variant="ghost" onClick={() => { setWant({}); setKeep([]); setReason(""); setNumbers([]); }} disabled={busy}>Undo</Button>
                      <Button type="button" variant="outline" onClick={save} disabled={busy || retrying || reason.trim().length < 5 || numbers.length < need}>{busy ? "Saving…" : "Save changes"}</Button>
                    </div>
                  </Confirm>
                )}
                {said.bad && <p className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">{said.bad}</p>}
                {said.lines.length > 0 && <ul className="tw:m-0 tw:list-disc tw:ps-5 tw:text-sm tw:text-[var(--zella-success)]" role="status">{said.lines.map((t) => <li key={t}>{t}</li>)}</ul>}
                {canManage && <p className={muted}>To add a new add on, open the business's setup at the Add ons step. Usage packs are given as packs.</p>}
              </>
            )}
      </CardContent>
    </Card>
  );
}
