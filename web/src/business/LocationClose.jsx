// Closing a location (approved mock-up MA2 view 5; LO9, LO13, SEC-18, UX-6): a full page flow in the setup builder's
// layout, with a typed confirmation. The database refuses the close while the location is main, has future bookings,
// open callbacks or people who work only there (zella_location_close); this flow shows what it knows beforehand and
// says plainly what the server checks at the end. Nothing is canceled for the business without its choice.
import { useEffect, useMemo, useState } from "react";
import { Icon } from "../BusinessUI";
import { formatPhone } from "../lib/format.js";
import { api } from "./locationsApi";
import { Reason } from "./LocationsTab";
import { closeBilling, errorWords, stateOf, termsOf } from "./locations.js";
import "./locations.css";

const STEPS = ["What is affected", "Appointments", "Number", "People and callbacks", "Confirm"];

export default function LocationClose({ businessId, locs, locationId, term, canManage, onBack, onClosed }) {
  const terms = termsOf(term);
  const items = locs.list?.items ?? [];
  const l = items.find((x) => x.id === locationId);
  const open = items.filter((x) => stateOf(x) !== "closed");
  const others = open.filter((x) => x.id !== locationId);
  const [n, setN] = useState(1);
  const [members, setMembers] = useState(undefined);
  const [moveTo, setMoveTo] = useState({});
  const [newMain, setNewMain] = useState("");
  const [typed, setTyped] = useState("");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [said, setSaid] = useState("");
  useEffect(() => { api.members(businessId).then((m) => setMembers(m?.members ?? []), () => setMembers(null)); }, [businessId, said]);
  const onlyHere = useMemo(() => (members ?? []).filter((m) => Array.isArray(m.locations) && m.locations.length === 1 && m.locations[0] === locationId), [members, locationId]);
  const steps = STEPS.map((s, i) => (i === 1 ? terms.appointments[0].toUpperCase() + terms.appointments.slice(1) : s));

  if (!l) {
    return <section className="owner-page"><div className="lc-errline" role="alert">{locs.status === "loading" ? "Loading the location…" : "This location isn't open, or you can't see it. Nothing was changed."} <button type="button" className="lc-link" onClick={onBack}>Back</button></div></section>;
  }
  const word = l.name;
  async function act(fn, text) {
    setBusy(true); setErr("");
    try { await fn(); setSaid(text); await locs.reload(); } catch (e) { setErr(errorWords(e.code, terms)); } finally { setBusy(false); }
  }
  async function closeIt() {
    if (typed.trim() !== l.name || reason.trim().length < 3) { setErr(`Type ${l.name} exactly and add a reason. Nothing was changed.`); return; }
    setBusy(true); setErr("");
    try {
      const r = await api.close(l.id, typed.trim(), reason.trim());
      onClosed(`${l.name} closed. Its history stays under Closed locations.${r?.numbers_held ? " Its number is held for 30 days." : ""}`);
    } catch (e) { setErr(errorWords(e.code, terms)); } finally { setBusy(false); }
  }
  const blocked1 = l.is_main || open.length === 1;
  const billing = closeBilling(l, l.name, locs.allowance);
  const nums = l.numbers ?? [];

  let body = null;
  if (n === 1) body = <>
    <div className="lc-warnline">You're closing this for the business. Only the business's owner can ask for it. Say who asked, in the reason on the last step.</div>
    <div className="lc-bigtiles">
      <div className="lc-num"><span>Future {terms.appointments}</span><b className="lc-num-quiet">Checked when you close</b></div>
      <div className="lc-num"><span>Numbers</span><b>{nums.length}</b></div>
      <div className="lc-num"><span>People only here</span><b>{members === undefined ? "…" : members === null ? "?" : onlyHere.length}</b>{members === null && <small>Couldn't load</small>}</div>
      <div className="lc-num"><span>Open callbacks</span><b className="lc-num-quiet">Checked when you close</b></div>
    </div>
    {l.is_main && open.length > 1 && <>
      <label className="lc-field"><span>Choose the new main location first</span>
        <select value={newMain} onChange={(e) => setNewMain(e.target.value)}><option value="">Choose a location</option>
          {others.filter((o) => stateOf(o) === "live").map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}</select></label>
      {newMain && <><Reason value={reason} onChange={setReason} />
        <div><button type="button" className="owner-secondary-button" disabled={busy || reason.trim().length < 3}
          onClick={() => act(() => api.makeMain(newMain, reason.trim()), `${others.find((o) => o.id === newMain)?.name} is now the main location.`)}>Make it main</button></div></>}
    </>}
    {open.length === 1 && <div className="lc-errline">A business always has one location. To stop the business, use Manage on the business.</div>}
  </>;
  if (n === 2) body = <>
    <p className="lc-p">Nothing is canceled without a choice. Zella Voice checks for future {terms.appointments} at {word} when you close it: while any are left, closing is refused and nothing changes.</p>
    <div className="lc-note">Move each one to another location, or cancel it and tell the {terms.customers}, on the business's calendar first. Moving them from this page isn't built yet.</div>
  </>;
  if (n === 3) body = <>
    {nums.length ? nums.map((x) => (
      <div key={x.id} className="lc-scard"><div className="lc-scard-h"><h3>{formatPhone(x.e164)}</h3><span className="lc-tag is-plain-mute">Held 30 days</span></div>
        <p>The number is held for 30 days. Callers hear that {word} has closed and which location is open nearest.</p>
        <p>After 30 days the business owner chooses: keep it as an extra number, move it to another location or release it. That choice shows as a task on the Locations list.</p></div>
    )) : <p className="lc-muted">{word} has no number to hold.</p>}
    <p className="lc-muted">There's nothing to choose here today.</p>
  </>;
  if (n === 4) body = <>
    <div className="lc-scard"><div className="lc-scard-h"><h3>{members === null ? "People" : `${onlyHere.length} ${onlyHere.length === 1 ? "person works" : "people work"} only at ${word}`}</h3></div>
      {members === null && <p className="lc-errline">Team members couldn't load. Nothing has changed.</p>}
      {members && onlyHere.length === 0 && <p className="lc-muted">No one works only here.</p>}
      {onlyHere.map((m, i) => (
        <div key={m.member_id} className="lc-fgrid">
          <label className="lc-field"><span>Team member {i + 1}, {m.role}</span>
            <select value={moveTo[m.member_id] ?? others[0]?.id ?? ""} onChange={(e) => setMoveTo({ ...moveTo, [m.member_id]: e.target.value })}>
              {others.map((o) => <option key={o.id} value={o.id}>Works at {o.name}</option>)}<option value="all">Works at every location</option></select></label>
        </div>
      ))}
      {onlyHere.length > 0 && <><Reason value={reason} onChange={setReason} />
        <div><button type="button" className="owner-secondary-button" disabled={busy || reason.trim().length < 3}
          onClick={() => act(async () => { for (const m of onlyHere) { const to = moveTo[m.member_id] ?? others[0]?.id; await api.memberSet(m.member_id, to === "all" ? [] : [to], reason.trim()); } },
            "Their locations are changed.")}>Save where they work</button></div></>}
    </div>
    <div className="lc-scard"><div className="lc-scard-h"><h3>Open callbacks</h3></div>
      <p className="lc-muted">Checked when you close: while any callback for {word} is open, closing is refused. Close or move them on Calls first.</p></div>
  </>;
  if (n === 5) body = <>
    <ul className="lc-does">
      <li>{word} stops taking {terms.appointments} and moves to Closed locations.</li>
      {nums.length > 0 && <li>{nums.map((x) => formatPhone(x.e164)).join(", ")} held for 30 days, then the owner chooses.</li>}
      <li>History stays under Closed locations.</li>
    </ul>
    <p className="lc-p">{billing}</p>
    <Reason value={reason} onChange={setReason} placeholder="Who asked, and how" bad={Boolean(err) && reason.trim().length < 3} />
    <label className={`lc-field${err && typed.trim() !== l.name ? " is-bad" : ""}`}><span>Type {word} to confirm</span>
      <input value={typed} onChange={(e) => setTyped(e.target.value)} autoComplete="off" /></label>
  </>;

  return (
    <section className="owner-page lc-close">
      <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />{word}</button>
      <div className="lc-flow">
        <ol className="lc-srail" aria-label="Close steps">
          <li className="lc-srail-cnt" aria-hidden="true">Close {word}</li>
          {steps.map((s, i) => <li key={s} className={i + 1 < n ? "is-done" : i + 1 === n ? "is-now" : ""} aria-current={i + 1 === n ? "step" : undefined}><i aria-hidden="true">{i + 1 < n ? "✓" : ""}</i><span>{s}</span></li>)}
        </ol>
        <div className="lc-fbody">
          <span className="lc-stepword">Step {n} of 5: {steps[n - 1]}</span>
          {said && <div className="lc-toast" role="status"><span>{said}</span><button type="button" onClick={() => setSaid("")}>Dismiss</button></div>}
          <section className="lc-fcard" aria-labelledby="lc-close-h"><h2 id="lc-close-h">{steps[n - 1]}</h2>{body}
            {err && <div className="owner-form-error" role="alert">{err}</div>}</section>
          <div className="lc-ffoot">
            {n > 1 ? <button type="button" className="owner-secondary-button" onClick={() => { setErr(""); setN(n - 1); }} disabled={busy}>Back</button>
              : <button type="button" className="owner-secondary-button" onClick={onBack} disabled={busy}>Cancel</button>}
            {n < 5 ? <button type="button" className="owner-primary-button" onClick={() => { setErr(""); setN(n + 1); }} disabled={busy || (n === 1 && blocked1)}
              aria-describedby={n === 1 && blocked1 ? "lc-close-why" : undefined}>Continue</button>
              : <button type="button" className="bd-danger-button" onClick={closeIt} disabled={busy || !canManage}>{busy ? "Closing…" : `Close ${word}`}</button>}
          </div>
          {n === 1 && blocked1 && <p id="lc-close-why" className="lc-muted">{l.is_main ? "Make another location main first." : "A business always has one location."}</p>}
        </div>
        <aside className="lc-scard" aria-label="What happens">
          <h3>What happens</h3>
          <ul className="lc-does">
            <li>{word} stops taking {terms.appointments} and moves to Closed locations.</li>
            <li>Number held 30 days</li>
            <li>{billing}</li>
          </ul>
          <p className="lc-muted">{terms.customers[0].toUpperCase() + terms.customers.slice(1)} and their consent stay with the business.</p>
        </aside>
      </div>
    </section>
  );
}
