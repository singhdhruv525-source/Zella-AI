// The setup wizard's Add ons step (owner decision O7; the owner-approved mock-up of 2 Dec 2026), right after Plan and
// pricing: the add ons the business wants, only those its plan allows, with the price list's prices and quantity
// limits, and the live total beside them from the server's draft quote (business_addons_quote, docs/admin/
// ADDONS_BACKEND.md section 4): the plan fee, the discount on the plan fee only, each add on, the setup fee and one-off
// packs, never charged. Saving sends the whole list (setup_save_addons) with an idempotency key; the database checks
// every rule again and records the step. Self-contained: the wizard adds it with one line,
//   {STEPS[step].key === "addons" && <AddonsStep businessId={businessId} onDirty={setStepDirty} />}
// Rules and words: wizard/addonsRules.js.
// Owner, 16 Dec 2026 ("build it a", mock-up create-addons-kit layout A): built from the shadcn UI Kit's checkout and
// shopping cart blocks: each group a Card of Item rows (Add, or a quantity), the server's total in a summary Card
// beside them, and on a phone a bar with the monthly total pinned to the bottom. What it loads and saves is unchanged.
// Stepper (below) stays as it was for the business page's Add ons card (admin/BusinessAddons.jsx).
import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from "react";
import "../admin/plansOffers.css";
import { Icon } from "@/Icon";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Separator } from "@/components/ui/separator";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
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

// the server's total, as the kit's order summary; every amount is the server's (quoteView)
export function QuotePanel({ quote, state, planName, names, onRetry }) {
  const row = ([k, val], strong) => (
    <div key={k} className="tw:flex tw:justify-between tw:gap-4"><dt className={strong ? "tw:font-medium" : "tw:text-muted-foreground"}>{k}</dt><dd className="tw:m-0 tw:text-right">{val}</dd></div>
  );
  let body;
  if (state === "loading") body = <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Working out the total…</p>;
  else if (state === "error") {
    body = (
      <Alert variant="destructive" role="alert"><AlertTitle className="tw:line-clamp-none">{quote}</AlertTitle>
        <AlertDescription>The add ons can still be saved.{onRetry && <> <Button type="button" variant="link" size="sm" className="tw:h-auto tw:p-0" onClick={onRetry}>Try again</Button></>}</AlertDescription></Alert>
    );
  } else if (!quote) body = <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The total shows once the server can price add ons.</p>;
  else {
    const v = quoteView(quote, names);
    body = (
      <>
        {v.notices.length > 0 && (
          <Alert role="note"><AlertTitle>Notices, records only: nothing was sent</AlertTitle>
            <AlertDescription><ul className="tw:m-0 tw:list-disc tw:pl-4">{v.notices.map((t) => <li key={t}>{t}</li>)}</ul></AlertDescription></Alert>
        )}
        <dl className="tw:m-0 tw:grid tw:gap-2 tw:text-sm" aria-live="polite">{v.monthlyLines.map((l) => row(l))}</dl>
        <Separator />
        <div className="tw:flex tw:items-baseline tw:justify-between tw:gap-4"><span className="tw:text-sm tw:font-medium">Each month, after the discount</span><span className="tw:text-2xl tw:font-semibold">{v.monthly}</span></div>
        {v.waiting && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{v.waiting}</p>}
        {v.incomplete && <p className="tw:m-0 tw:text-sm tw:text-destructive">{v.incomplete}</p>}
        <Separator />
        <dl className="tw:m-0 tw:grid tw:gap-2 tw:text-sm">{v.firstLines.map((l) => row(l))}</dl>
        <div className="tw:flex tw:items-baseline tw:justify-between tw:gap-4"><span className="tw:text-sm tw:font-medium">First month{planName ? `, ${planName}` : ""}</span><span className="tw:text-lg tw:font-semibold">{v.first}</span></div>
      </>
    );
  }
  return (
    <Card id="addons-total" className="tw:lg:sticky tw:lg:top-4" aria-label="Live total">
      <CardHeader><CardTitle><h3 className="tw:m-0 tw:text-base tw:font-semibold">Each month</h3></CardTitle><CardDescription>From the price list. Nothing is charged: payments are off.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">{body}</CardContent>
      <CardFooter><p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Add ons can be changed later from the business page.</p></CardFooter>
    </Card>
  );
}

// a quantity from the kit: minus, the number, plus (44px buttons)
function Quantity({ name, value, max, room, onChange, disabled = false }) {
  const more = room === null ? max === null || value < max : room > 0;
  return (
    <div className="tw:flex tw:items-center tw:gap-1" role="group" aria-label={`${name}, quantity`}>
      <Button type="button" variant="outline" size="icon" className="tw:size-11" aria-label={`One fewer ${name}`} disabled={disabled || value <= 0} onClick={() => onChange(value - 1)}><Icon name="remove" size="sm" /></Button>
      <output className="tw:w-8 tw:text-center tw:text-sm tw:font-medium">{value}</output>
      <Button type="button" variant="outline" size="icon" className="tw:size-11" aria-label={`One more ${name}`} disabled={disabled || !more} onClick={() => onChange(value + 1)}><Icon name="add" size="sm" /></Button>
    </div>
  );
}

export default function AddonsStep({ businessId, onDirty, onSaved }) {
  const [catalog, setCatalog] = useState(null);
  const [saved, setSaved] = useState(undefined);      // the saved quote; null: not on this server
  const [loadError, setLoadError] = useState("");
  const [sel, setSel] = useState({});
  const [quote, setQuote] = useState(null);
  const [qState, setQState] = useState("loading");
  const [retry, setRetry] = useState(0);   // Try again on a failed draft total: the same draft is asked again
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
  }, [listKey, saved, dirty, businessId, catalog, retry]); // eslint-disable-line react-hooks/exhaustive-deps
  // a failed draft total is asked for again as it stands; reloading the saved add ons would reset the choices on screen
  // and clear the unsaved changes guard (CodeAnt on #855)
  const retryDraft = () => setRetry((n) => n + 1);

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

  if (saved === undefined) return <Card><CardContent><p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Loading add ons…</p></CardContent></Card>;
  if (saved === false) {
    return (
      <Alert variant="destructive" role="alert"><AlertTitle className="tw:line-clamp-none">Add ons didn't load. {loadError} Nothing was changed.</AlertTitle>
        <AlertDescription><Button type="button" variant="outline" size="sm" onClick={load}>Try again</Button></AlertDescription></Alert>
    );
  }
  if (saved === null || !catalog) return <Card><CardHeader><CardTitle>Add ons</CardTitle><CardDescription>Add ons aren't on this server yet. Nothing here can be saved.</CardDescription></CardHeader></Card>;
  const planName = saved.plan?.name || tier;
  const groups = addonGroups(catalog, tier, { telephony });
  const need = numbersNeeded(fromQuote(saved), sel);
  const shown = dirty ? quote : saved;
  const monthly = (dirty ? qState : "ready") === "ready" && shown && typeof shown === "object" ? quoteView(shown, names).monthly : null;

  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">What this business wants on top of {planName}. Prices are from the price list, and only what {planName} allows can be added; what it includes is marked.</p>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_320px]">
        <div className="tw:flex tw:flex-col tw:gap-6">
          {groups.map((g) => (
            <Card key={g.key} aria-label={g.title}>
              <CardHeader><CardTitle><h3 className="tw:m-0 tw:text-base tw:font-semibold">{g.title}</h3></CardTitle><CardDescription>{g.oneOff ? g.note || "Paid once." : "Monthly."}</CardDescription></CardHeader>
              <CardContent>
                <ItemGroup className="tw:gap-0">
                  {g.items.map((i) => {
                    const q = Number(sel[i.code]) || 0;
                    const room = stepLimit(catalog, tier, sel, i.code);
                    return (
                      <Fragment key={i.code}>
                        <Item size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-3 tw:last:border-b-0">
                          <ItemContent className="tw:min-w-0">
                            <ItemTitle className="tw:flex-wrap">{i.name}</ItemTitle>
                            {/* a row that can't be added says why once, in its badge; only an extra reason is written here */}
                            {(i.pickable || i.note) && <ItemDescription className="tw:line-clamp-none">{i.pickable ? `${i.price}${i.max !== null ? `, up to ${i.max}` : ""}` : i.note}</ItemDescription>}
                          </ItemContent>
                          <ItemActions>
                            {!i.pickable ? <StatusBadge tone={/^Included/.test(i.state) ? "success" : "neutral"}>{i.state}</StatusBadge>
                              : i.stepper ? <Quantity name={i.name} value={q} max={i.max} room={room} onChange={(n) => setQ(i.code, n)} disabled={busy} />
                                : <Button type="button" variant={q ? "default" : "outline"} size="sm" aria-pressed={q > 0} disabled={busy || (q === 0 && room === 0)}
                                  aria-label={`${q ? "Remove" : "Add"} ${i.name}`} onClick={() => setQ(i.code, q ? 0 : 1)}>{q ? "Added" : "Add"}</Button>}
                          </ItemActions>
                        </Item>
                        {i.code === "extra_phone_number" && <NumberPicker need={need} chosen={numbers.slice(0, need)} disabled={busy} onChange={(n) => { setNumbers(n); setMsg({ text: "", bad: false }); }} />}
                      </Fragment>
                    );
                  })}
                </ItemGroup>
              </CardContent>
            </Card>
          ))}
          <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
            <span className={`tw:text-sm ${msg.bad ? "tw:text-destructive" : "tw:text-muted-foreground"}`} role={msg.bad ? "alert" : "status"}>{msg.text || (dirty ? "Unsaved changes." : "Nothing changed since the last save.")}</span>
            <Button type="button" onClick={save} disabled={busy}>{busy ? "Saving…" : "Save add ons"}</Button>
          </div>
        </div>
        <QuotePanel quote={shown} state={dirty ? qState : "ready"} planName={planName} names={names} onRetry={dirty ? retryDraft : load} />
      </div>
      {/* on a phone the summary is below the list, so the monthly total stays in view at the bottom */}
      <div className="tw:sticky tw:bottom-[var(--ao-bar-bottom,0px)] tw:z-10 tw:-mx-4 tw:flex tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:bg-card tw:px-4 tw:py-3 tw:lg:hidden">
        <span className="tw:text-sm">Each month <b>{monthly ?? (dirty && qState === "loading" ? "Working it out…" : "Not worked out")}</b></span>
        <Button type="button" variant="outline" size="sm" asChild><a href="#addons-total">See the total</a></Button>
      </div>
    </div>
  );
}
