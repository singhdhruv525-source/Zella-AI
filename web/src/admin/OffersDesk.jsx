// The Offers desk (admin redesign, the owner-approved Plans and offers mock-up of 2 Dec 2026; owner decisions O1, O6,
// A5 to A8): the groups Running now, Coming up and Ended (folded); cards with the value in big type, reach and a claims
// bar; an offer's page with one action for its state, its coupon code with Copy, turning that one code off, and who
// used it; and New offer with every amount blank, a code typed or generated and checked, and a review before Create.
// The database decides everything (eligibility, limits, approvals, code uniqueness); while payments are off every
// screen says no offer is taken off any charge (NN-11). Words: admin/offersDesk.js.
import { useEffect, useRef, useState } from "react";
import "./plansOffers.css";
import { supabase } from "../supabase";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { isUnknownAction } from "../businessList.js";
import { addLeaveGuard } from "../router";
import { saveRefusal } from "./plans.js";
import { formatCalendarDate } from "../lib/time";
import { EmptyValue } from "./adminOps";
import {
  WHO, ZONES, blankNewOffer, chargesNote, paymentsOffersLine, claimsBar, claimsPage, codeCheck, codeEnabled, codeSwitchBody, confirmText, generateCode, newOfferErrors,
  newOfferPayload, offerGroups, offerValue, readGate, stateAction, stateWord, usedRows, whenText,
} from "./offersDesk.js";

async function rpc(fn, args) {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw error;
  return data;
}

export function StateMark({ status }) {
  if (status === "active") return <span className="po-live">Live</span>;
  return <span className={`po-tag${["paused", "pending_approval"].includes(status) ? " is-warn" : ""}`}>{stateWord(status)}</span>;
}

// `state` is "on", "off" or "unknown" (admin/plans.js paymentsState)
export function PaymentsNote({ state }) {
  const [b, ...rest] = paymentsOffersLine(state).split(". ");
  return <p className="po-note" role="note"><b>{b}.</b> {rest.join(". ")}</p>;
}

// a coupon code with Copy: a click copies it; if the browser refuses, the code is selected to copy by hand
export function CodeChip({ code }) {
  const ref = useRef(null);
  const [said, setSaid] = useState("");
  const [copied, setCopied] = useState(false);
  const timer = useRef(null);
  useEffect(() => () => clearTimeout(timer.current), []);
  const pick = () => {
    try { const r = document.createRange(); r.selectNodeContents(ref.current); const s = window.getSelection(); s.removeAllRanges(); s.addRange(r); } catch { /* nothing to select */ }
    setSaid("Selected. Press Ctrl+C to copy.");
  };
  const copy = () => {
    const ok = () => { setSaid("Copied"); setCopied(true); clearTimeout(timer.current); timer.current = setTimeout(() => { setSaid(""); setCopied(false); }, 2000); };
    try {
      if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(code).then(ok, pick);
      else pick();
    } catch { pick(); }
  };
  return (
    <span className="po-codechip">
      <span className="po-code" ref={ref}>{code}</span>
      <button type="button" className="po-copy" onClick={copy} aria-label={`Copy code ${code}`}>{copied ? "Copied" : "Copy"}</button>
      <span className="po-copymsg" aria-live="polite">{said}</span>
    </span>
  );
}

function OfferCard({ o, onOpen }) {
  const v = offerValue(o);
  const bar = claimsBar(o);
  return (
    <article className={`po-ocard${o.status === "active" ? " is-live" : ""}`}>
      <span className="po-ofoot"><StateMark status={o.status} /><span>{whenText(o)}</span></span>
      <span className="po-val">{v.big}</span>
      {v.on && <span className="po-on">{v.on}</span>}
      <button type="button" className="po-open" data-offer-open={o.id} onClick={() => onOpen(o.id)} aria-label={`Open ${o.name}, ${v.big} ${v.on}, ${stateWord(o.status)}`}>{o.name}</button>
      {o.code && <CodeChip code={o.code} />}
      <span className="po-meter" aria-hidden="true"><i style={{ width: `${bar.percent}%` }} /></span>
      <span className="po-ofoot"><span>{bar.text}</span>{o.problems?.length > 0 && <span>{o.problems.length} {o.problems.length === 1 ? "thing" : "things"} to fix</span>}</span>
    </article>
  );
}

export function OfferCards({ offers, onOpen }) {
  const g = offerGroups(offers);
  return (
    <>
      <div className="po-sect"><h3>Running now</h3><span className="po-muted">{g.now.length}</span></div>
      {g.now.length ? <div className="po-ogrid">{g.now.map((o) => <OfferCard key={o.id} o={o} onOpen={onOpen} />)}</div> : <p className="po-muted po-m0">No offer is running now.</p>}
      <div className="po-sect"><h3>Coming up</h3><span className="po-muted">{g.next.length}</span></div>
      {g.next.length ? <div className="po-ogrid">{g.next.map((o) => <OfferCard key={o.id} o={o} onOpen={onOpen} />)}</div> : <p className="po-muted po-m0">Nothing scheduled, waiting or in draft.</p>}
      <details className="po-fold"><summary>Ended ({g.ended.length})</summary>
        {g.ended.length ? <div className="po-ogrid po-mb">{g.ended.map((o) => <OfferCard key={o.id} o={o} onOpen={onOpen} />)}</div> : <p className="po-muted">No ended offers.</p>}
      </details>
    </>
  );
}

// the top of one offer's page: its value, its one action, its numbers, what it does and doesn't, its code and who used it
export function OfferTop({ row, me, isOwner, canManage, payments = "unknown", refresh = 0, onChanged, onCopy }) {
  const v = offerValue(row);
  const [audience, setAudience] = useState(null);
  const [ownSubmission, setOwnSubmission] = useState(false);
  const [codeOn, setCodeOn] = useState(codeEnabled(row));   // null: the server didn't say, shown as unknown
  const [ask, setAsk] = useState(null);   // the action captured when its confirmation opened
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState("");
  const [error, setError] = useState("");
  // a switch made here, or a newer row (Refresh), makes older detail reads old: their coupon state is never applied
  const [gate] = useState(readGate);
  useEffect(() => {
    let live = true;
    const seq = gate.start();
    rpc("zella_offer_audience", { p_id: row.id }).then((a) => live && setAudience(a)).catch(() => {});
    rpc("zella_offer_detail", { p_id: row.id }).then((d) => {
      if (!live) return;
      setOwnSubmission(Boolean(d?.offer?.submitted_by) && d.offer.submitted_by === me);
      if (!live || !gate.current(seq)) return;
      if (codeEnabled(d?.offer) !== null) setCodeOn(codeEnabled(d.offer));
    }).catch(() => {});
    return () => { live = false; };
  }, [row.id, me, gate]);
  // a refreshed row (Refresh, another admin's change) says whether the code works now: followed while rendering, when
  // the row's own answer changes
  const [seenCode, setSeenCode] = useState(row.code_enabled);
  if (seenCode !== row.code_enabled) {
    setSeenCode(row.code_enabled);
    gate.bump();
    if (codeEnabled(row) !== null) setCodeOn(codeEnabled(row));
  }
  const action = stateAction(row, { isOwner, canManage, ownSubmission });
  // an open confirmation stays bound to the action it opened for; if the offer's action changed since (another admin
  // acted, a refresh), it closes rather than run the new action under the old words
  const open = ask && ask?.action === action?.action ? ask : null;
  async function run(act) {
    if (act.action === "copy") { onCopy(row); return; }
    setBusy(true); setError(""); setSaid("");
    try {
      const res = await rpc("zella_offer_transition", { p_id: row.id, p_action: act.action, p_note: null });
      if (res && res.ok === false) setError(`Fix these first: ${(res.problems ?? []).join(" ")} Nothing was changed.`);
      else setSaid(`Done. The offer is now ${stateWord(res?.status).toLowerCase()}.`);
      setAsk(null);
      onChanged();
    } catch (e) {
      setError(saveRefusal(e, /SECOND_PERSON/.test(String(e?.message)) ? "Someone else has to approve an offer you submitted" : e?.message));
    } finally { setBusy(false); }
  }
  const who = audience ? `${Number(audience.eligible).toLocaleString("en-US")} of ${Number(audience.total).toLocaleString("en-US")} businesses` : "Not shown";
  return (
    <>
      {said && <div className="po-toast" role="status">{said}</div>}
      <div className="po-hero">
        <div>
          <div className="po-ofoot"><StateMark status={row.status} /><span>{whenText(row)}</span></div>
          <div className="po-val">{v.big}</div>
          {v.on && <h2>{v.on.replace(/^./, (c) => c.toUpperCase())}</h2>}
          <span className="po-muted">{row.code ? "Businesses use it with a coupon code." : "Businesses who qualify claim it in their dashboard."}</span>
          {row.code && <div className="po-mt"><CodeChip code={row.code} /></div>}
          {error && <p className="po-error" role="alert">{error}</p>}
        </div>
        {action && !open && <button type="button" className="owner-secondary-button" onClick={() => (action.confirm ? setAsk(action) : run(action))} disabled={busy}>{action.label}</button>}
      </div>
      {open && (
        <div className="bd-confirm" role="group" aria-labelledby="po-act-title">
          <h3 id="po-act-title">{open.label}?</h3>
          <p>{confirmText(open.action, row)}</p>
          <div className="ic-actions">
            <button type="button" className="owner-secondary-button" onClick={() => setAsk(null)} disabled={busy}>Go back</button>
            <button type="button" className="owner-secondary-button" onClick={() => run(open)} disabled={busy}>{busy ? "Working…" : `Yes, ${open.label.toLowerCase()}`}</button>
          </div>
        </div>
      )}
      <div className="po-nums">
        <div className="po-num"><span>Claimed</span><b>{row.claims == null ? "Not available" : Number(row.claims).toLocaleString("en-US")}</b><small>{Number(row.max_redemptions) > 0 ? `Of ${Number(row.max_redemptions).toLocaleString("en-US")} allowed` : "No total limit"}</small></div>
        <div className="po-num"><span>Can claim today</span><b>{audience ? Number(audience.eligible).toLocaleString("en-US") : "Not shown"}</b><small>{who}</small></div>
        <div className="po-num"><span>Taken off charges</span><b>None</b><small>{chargesNote(payments)}</small></div>
        <div className="po-num"><span>Per business</span><b>{row.max_per_business ?? "Not shown"}</b><small>{Number(row.max_per_business) === 1 ? "Use" : "Uses"} each</small></div>
      </div>
      <div className="po-two">
        <div className="po-card"><h3>What it does</h3><ul className="po-does">
          <li>{row.code ? `A business that qualifies enters ${row.code} in its dashboard.` : "A business that qualifies claims it in its dashboard."} {whenText(row)}.</li>
          <li>Takes {v.big}{v.on ? ` ${v.on}` : ""}.</li>
          <li>Counts as that business's one discount this year.</li>
        </ul></div>
        <div className="po-card"><h3>What it doesn't do today</h3><ul className="po-does po-doesnt">
          <li><span><b>Isn't taken off any charge yet.</b> Each claim is recorded for when payments carry offers.</span></li>
          <li>{row.code ? "Can't be used" : "Can't be claimed"} by a business with a setup discount. The setup discount wins.</li>
          <li>Never touches the setup fee, usage, packs or add ons.</li>
        </ul></div>
      </div>
      {row.code && <CodeSwitch offerId={row.id} code={row.code} on={codeOn} isOwner={isOwner} canManage={canManage} onSwitched={(on) => { gate.bump(); setCodeOn(on); onChanged(); }} />}
      <WhoUsed offerId={row.id} refresh={refresh} />
    </>
  );
}

// turning this one code off (any billing admin, with a reason) or back on (the owner)
function CodeSwitch({ offerId, code, on, isOwner, canManage, onSwitched }) {
  const [ask, setAsk] = useState(false);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState("");
  const [error, setError] = useState("");
  const may = on === null ? false : on ? isOwner || canManage : isOwner;
  async function go() {
    const body = codeSwitchBody(offerId, !on, note);
    if (!body) { setError("Add a reason of 5 to 500 characters."); return; }
    setBusy(true); setError("");
    try {
      const a = await callOwnerFunction("offer_code_switch", body);
      setSaid(a?.result === "unchanged" ? "Nothing changed." : a?.code_enabled ? `${code} works again.` : `${code} is off. Claims already made stay.`);
      setAsk(false); setNote("");
      onSwitched(a?.code_enabled !== false);
    } catch (e) {
      setError(saveRefusal(e, e?.message));
    } finally { setBusy(false); }
  }
  return (
    <section className="po-card">
      <h3>Coupon code</h3>
      <p className="po-muted po-mb">{on === null ? `Whether ${code} is on isn't shown by this server yet. The server checks it each time a business uses it.` : on ? `${code} works for businesses who qualify. Codes ignore upper and lower case.` : `${code} is off. Businesses can't use it.`}</p>
      {said && <p role="status" className="po-m0">{said}</p>}
      {may && !ask && <button type="button" className="owner-secondary-button" onClick={() => { setAsk(true); setSaid(""); }}>{on ? "Turn this code off" : "Turn this code back on"}</button>}
      {!may && on === false && <p className="po-muted po-m0">Only a Zella Voice owner can turn it back on.</p>}
      {ask && (
        <div className="bd-confirm" role="group" aria-labelledby="po-code-title">
          <h3 id="po-code-title">{on ? `Turn ${code} off?` : `Turn ${code} back on?`}</h3>
          <p>{on ? "Only this code stops. The offer and the claims already made stay." : "Businesses who qualify can use it again."}</p>
          {on && <label className="po-field"><span>Reason</span><span className="po-inp"><input value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} /></span></label>}
          {error && <p className="po-error" role="alert">{error}</p>}
          <div className="ic-actions">
            <button type="button" className="owner-secondary-button" onClick={() => { setAsk(false); setError(""); }} disabled={busy}>Go back</button>
            <button type="button" className="owner-secondary-button" onClick={go} disabled={busy || (on && note.trim().length < 5)}>{busy ? "Working…" : on ? "Yes, turn it off" : "Yes, turn it on"}</button>
          </div>
        </div>
      )}
    </section>
  );
}

// who used it: offer_claims_page, one page at a time; `refresh` counts up after a claim changes below, so it reloads
function WhoUsed({ offerId, refresh = 0 }) {
  const [page, setPage] = useState(0);
  // each answer is kept with the offer, page and refresh it was read for: after a claim changes, the old list reads as
  // loading until the new answer arrives (never shown as current)
  const key = `${offerId}:${page}:${refresh}`;
  const [got, setGot] = useState({ key: "", value: undefined });
  useEffect(() => {
    let live = true;
    const done = (value) => live && setGot({ key, value });
    callOwnerFunction("offer_claims_page", { offerId, status: "all", page, size: 25 })
      .then((a) => done(a?.available === false ? null : claimsPage(a) ?? false))
      .catch((e) => done(isUnknownAction(e) || e?.status === 503 ? null : false));
    return () => { live = false; };
  }, [offerId, page, refresh, key]);
  const data = got.key === key ? got.value : undefined;
  const rows = data ? usedRows(data) : [];
  const total = Number(data?.total) || 0;
  return (
    <section className="po-card">
      <h3>Who used it{data ? ` (${total.toLocaleString("en-US")})` : ""}</h3>
      {data === undefined ? <p className="po-muted" role="status">Loading claims…</p>
        : data === false ? <p className="po-error" role="alert">Claims didn't load. Nothing was changed.</p>
          : data === null ? <p className="po-muted">Who used it isn't on this server yet. The claims list below still shows them.</p>
            : !rows.length ? <p className="po-muted po-m0">No business has used it yet.</p> : (
              <>
                {Number.isSafeInteger(data.totals?.by_code) && <p className="po-muted po-mb">{data.totals.by_code.toLocaleString("en-US")} used the code.</p>}
                <div className="po-rows">
                  {rows.map((r) => (
                    <div key={r.id} className="po-row">
                      <span className="po-badge" aria-hidden="true">{r.name.slice(0, 1).toUpperCase()}</span>
                      <span><b>{r.name}</b><small>{r.how}, {r.when}</small></span>
                      <span className="po-st"><span className="po-tag">{r.state}</span></span>
                      <span />
                    </div>
                  ))}
                </div>
                {total > 25 && (
                  <div className="ic-actions">
                    <button type="button" className="owner-secondary-button" disabled={page === 0} onClick={() => setPage(page - 1)}>Previous</button>
                    <button type="button" className="owner-secondary-button" disabled={(page + 1) * 25 >= total} onClick={() => setPage(page + 1)}>Next</button>
                  </div>
                )}
              </>
            )}
    </section>
  );
}

const fd = (v) => { if (!v) return ""; return formatCalendarDate(v, "date"); };

// New offer (owner only): every amount blank, a code typed or generated and checked, then a review before Create
export function NewOffer({ taken, start: startWith, onCancel, onCreated }) {
  const [f, setF] = useState(() => ({ ...blankNewOffer(), ...(startWith ?? {}) }));
  const [step, setStep] = useState("form");
  const [tried, setTried] = useState(false);
  const [codeMsg, setCodeMsg] = useState({ ok: null, msg: "" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (patch) => setF((cur) => ({ ...cur, ...patch }));
  const errs = newOfferErrors(f, taken);
  const dirty = useRef(false);
  useEffect(() => { dirty.current = JSON.stringify(f) !== JSON.stringify({ ...blankNewOffer(), ...(startWith ?? {}) }); });
  useEffect(() => addLeaveGuard(() => dirty.current), []);
  const check = (text = f.code) => { const c = codeCheck(text, taken); set({ code: c.code, codeOk: c.ok ? c.code : "" }); setCodeMsg({ ok: c.ok, msg: c.msg }); };
  const cancel = () => { if (dirty.current && !window.confirm("Leave this new offer? What you typed is lost.")) return; dirty.current = false; onCancel(); };
  const bad = (k) => tried && { name: !f.name.trim(), amount: errs.some((e) => /percent|dollar/.test(e)), months: errs.includes("how many months"), per: errs.includes("uses per business"), who: !f.who, total: errs.some((e) => /total/.test(e)), end: errs.some((e) => /end date/.test(e)) }[k];
  async function create() {
    setBusy(true); setError("");
    try {
      const id = await rpc("zella_offer_save", { p_id: null, p_data: newOfferPayload(f) });
      dirty.current = false;
      onCreated(id, `Created as a draft. ${f.coupon ? `Businesses can use ${f.codeOk} ` : "Businesses can claim it "}once you submit it${f.start ? ` and it starts on ${fd(f.start)}` : " and give it dates"}. No offer is taken off any charge yet.`);
    } catch (e) {
      setError(saveRefusal(e, /CODE_TAKEN/.test(String(e?.message)) ? "That code is already used by another offer" : e?.message));
    } finally { setBusy(false); }
  }
  const field = (label, key, attrs = {}, pre = "", suf = "") => (
    <label className={`po-field${bad(key) ? " is-bad" : ""}`}>
      <span>{label}</span>
      <span className="po-inp">{pre && <i>{pre}</i>}<input value={f[key]} onChange={(e) => set({ [key]: e.target.value })} aria-invalid={bad(key) || undefined} {...attrs} />{suf && <i>{suf}</i>}</span>
    </label>
  );
  const whoName = WHO.find(([k]) => k === f.who)?.[1] ?? "";
  if (step === "review") {
    const valueText = f.kind === "percent" ? `${f.amount}% off` : `$${f.amount} off`;
    const months = Number(f.months);
    const on = months === 1 ? "The next plan fee" : `The plan fee for ${months} months`;
    return (
      <div className="po-stack">
        <div className="po-top"><h2>Review the new offer</h2><span className="po-sub po-muted">{f.name.trim()}</span><button type="button" className="po-link" onClick={() => setStep("form")} disabled={busy}>Back to the form</button></div>
        <section className="po-sumcard">
          <span className="po-muted">{f.start ? `Starts ${fd(f.start)}` : "Saved as a draft, no dates yet"}</span>
          <span className="po-val">{valueText}</span><b>{on}</b>
          {f.coupon && <div><CodeChip code={f.codeOk} /></div>}
        </section>
        <section className="po-card"><dl className="po-kv">
          <div><dt>Name</dt><dd>{f.name.trim()}</dd></div>
          <div><dt>How businesses use it</dt><dd>{f.coupon ? `Enter ${f.codeOk} in their dashboard` : "Claim it in their dashboard"}</dd></div>
          <div><dt>Who can use it</dt><dd>{whoName}</dd></div>
          <div><dt>Starts</dt><dd>{f.start ? fd(f.start) : <EmptyValue />}</dd></div>
          <div><dt>Ends</dt><dd>{f.end ? `${fd(f.end)}, end of the day` : <EmptyValue />}</dd></div>
          <div><dt>Time zone</dt><dd>{ZONES.find(([z]) => z === f.timezone)?.[1] ?? f.timezone}</dd></div>
          <div><dt>Uses per business</dt><dd>{f.per}</dd></div>
          <div><dt>Total uses</dt><dd>{f.total ? Number(f.total).toLocaleString("en-US") : "No total limit"}</dd></div>
        </dl></section>
        <div className="po-two">
          <div className="po-card"><h3>It won't</h3><ul className="po-does po-doesnt"><li>Work for a business with a setup discount. The setup discount wins.</li><li>Come off any charge yet. Each use is recorded for when payments carry offers.</li></ul></div>
          <div className="po-card"><h3>It counts</h3><ul className="po-does"><li>As that business's one discount this year.</li><li>In Offers, with who created it and when.</li></ul></div>
        </div>
        <div className="po-savebar">
          <span className={`po-msg${error ? " is-bad" : ""}`} role="status">{error || "Create saves it as a draft and records you as the owner who made it."}</span>
          <button type="button" className="owner-primary-button" onClick={create} disabled={busy}>{busy ? "Creating…" : "Create offer"}</button>
        </div>
      </div>
    );
  }
  return (
    <div className="po-stack">
      <div className="po-top"><h2>New offer</h2><span className="po-sub po-muted">Only a Zella Voice owner can create offers. Nothing goes live until it's submitted.</span><button type="button" className="po-link" onClick={cancel}>Cancel</button></div>
      <p className="po-note"><b>Two rules apply.</b> A business with a setup discount can't use a code or claim an offer. No offer is taken off any charge yet.</p>
      <section className="po-card"><div className="po-fgrid">{field("Name", "name", { autoComplete: "off", maxLength: 120 })}
        <div className="po-field"><span>Shown to businesses as</span><span className="po-muted po-mt">{f.name.trim() || "The name you type"}</span></div></div></section>
      <section className="po-card">
        <h3>Coupon code</h3>
        <label className="po-check"><input type="checkbox" checked={f.coupon} onChange={(e) => set({ coupon: e.target.checked })} /> Businesses enter a code to use this offer</label>
        {f.coupon ? (
          <>
            <div className="po-codeline">
              <span className={`po-inp${tried && errs.includes("a checked code") ? " is-bad" : ""}`}><input value={f.code} aria-label="Coupon code" autoComplete="off" maxLength={20}
                onChange={(e) => { set({ code: e.target.value.toUpperCase(), codeOk: "" }); setCodeMsg({ ok: null, msg: "" }); }} onBlur={() => f.code.trim() && check()} /></span>
              <button type="button" className="owner-secondary-button" onClick={() => check(generateCode(Math.random, taken))}>Generate</button>
              <button type="button" className="owner-secondary-button" onClick={() => check()}>Check</button>
            </div>
            <p className={`po-okmsg${codeMsg.ok === true ? " is-good" : codeMsg.ok === false ? " is-bad" : ""}`} role="status">{codeMsg.msg || "Type a code, or generate one. Each code belongs to one offer. Codes ignore upper and lower case."}</p>
          </>
        ) : <p className="po-muted po-m0">Without a code, businesses who qualify claim it in their dashboard.</p>}
      </section>
      <section className="po-card">
        <h3>Value</h3>
        <p className="po-muted po-mb">Off the plan fee only. Never the setup fee, usage, packs or add ons.</p>
        <fieldset className="po-kind">
          <legend className="po-sr">Kind of discount</legend>
          <label><input type="radio" name="po-kind" checked={f.kind === "percent"} onChange={() => set({ kind: "percent", amount: "" })} />Percent off</label>
          <label><input type="radio" name="po-kind" checked={f.kind === "fixed"} onChange={() => set({ kind: "fixed", amount: "" })} />Dollars off</label>
        </fieldset>
        <div className="po-fgrid po-mt">
          {f.kind === "percent" ? field("Percent off", "amount", { inputMode: "decimal" }, "", "%") : field("Dollars off each month", "amount", { inputMode: "decimal" }, "$")}
          {field("For how many months", "months", { inputMode: "numeric" })}
        </div>
        <p className="po-muted po-mt">An offer above 10% you make doesn't wait for another approval per claim.</p>
      </section>
      <section className="po-card">
        <h3>Who and when</h3>
        <div className="po-fgrid4">
          <label className={`po-field${bad("who") ? " is-bad" : ""}`}><span>Who can use it</span><span className="po-inp"><select value={f.who} onChange={(e) => set({ who: e.target.value })}>
            <option value="">Choose</option>{WHO.map(([k, label]) => <option key={k} value={k}>{label}</option>)}</select></span></label>
          {field("Starts", "start", { type: "date" })}
          {field("Ends", "end", { type: "date" })}
          <label className="po-field"><span>Time zone</span><span className="po-inp"><select value={f.timezone} onChange={(e) => set({ timezone: e.target.value })}>
            {ZONES.map(([z, label]) => <option key={z} value={z}>{label}</option>)}</select></span></label>
          {field("Uses per business", "per", { inputMode: "numeric" })}
          {field("Total uses", "total", { inputMode: "numeric", "aria-describedby": "po-total-hint" })}
        </div>
        <p className="po-muted po-mt" id="po-total-hint">Leave total uses blank for no total limit. Yearly plans only take offers made for yearly plans.</p>
      </section>
      <div className="po-savebar">
        <span className={`po-msg${tried && errs.length ? " is-bad" : ""}`} role="status">{tried && errs.length ? `Add ${errs.join(", ")}.` : errs.length ? "Amounts start blank. Nothing is chosen for you." : "Ready to review."}</span>
        <button type="button" className="owner-primary-button" onClick={() => { setTried(true); if (!errs.length) setStep("review"); }}>Review</button>
      </div>
    </div>
  );
}
