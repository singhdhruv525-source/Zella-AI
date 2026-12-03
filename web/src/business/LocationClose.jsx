// Closing a location (approved mock-up MA2 view 5; LO9, LO13, SEC-18, UX-6): a full page flow in the setup builder's
// layout, with a typed confirmation. zella_location_close_preview says which future bookings fit at another location
// and why the others clash; zella_location_close_move moves what fits and the open callbacks, and cancels the clashes
// only when chosen (customers told through queued messages, or drafts a person approves in a regulated industry, COM-5).
// The database still refuses the close while the location is main or anything is left (zella_location_close).
import { useEffect, useMemo, useRef, useState } from "react";
import { Icon } from "../BusinessUI";
import { formatPhone } from "../lib/format.js";
import { api } from "./locationsApi";
import { BeforeAfter, CheckRow, Field, TypedConfirm, What } from "../ui/PopupParts";
import "../ui/popup.css";
import { afterTeamSave, clashIds, clashWord, closeBilling, closeTiles, closedAfterUnknown, errorWords, moveResultWords, outcomeUnknown, partialStopWords, previewKey, stateOf, teamGate, termsOf } from "./locations.js";
import "./locations.css";

// the reason the server requires and audits, in the pop-up system's field
function Reason({ value, onChange, placeholder = "Who asked, and why", bad = false }) {
  return (
    <Field label="Reason" icon="chat" hint="Kept in the business's history. At least 3 characters." error={bad ? "Add a reason of at least 3 characters." : null}>
      <textarea rows={2} maxLength={300} value={value} onChange={(e) => onChange(e.target.value)} placeholder={placeholder} />
    </Field>
  );
}

const STEPS = ["What is affected", "Appointments", "Number", "People and callbacks", "Confirm"];

export default function LocationClose({ businessId, locs, locationId, term, canManage, onBack, onClosed }) {
  const terms = termsOf(term);
  const items = locs.list?.items ?? [];
  const l = items.find((x) => x.id === locationId);
  const open = items.filter((x) => stateOf(x) !== "closed");
  const others = open.filter((x) => x.id !== locationId);
  const [n, setN] = useState(1);
  // the team read: list (undefined loading, null a first read that failed), the save tick it answers and whether the
  // latest read failed (a failed read again keeps the last list, marked by teamGate as possibly out of date)
  const [mem, setMem] = useState({ list: undefined, tick: -1, failed: false });
  const members = mem.list;
  const [savedSome, setSavedSome] = useState(false);   // a save the server confirmed
  const [unknownSome, setUnknownSome] = useState(false);   // a save whose reply was lost: it may or may not be saved
  const [moveTo, setMoveTo] = useState({});
  const [newMain, setNewMain] = useState("");
  const [typed, setTyped] = useState("");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [said, setSaid] = useState("");
  const [memTick, setMemTick] = useState(0);   // read the team again after a save that stopped part way
  const [rev, setRev] = useState(0);   // moves on after every change, or one whose reply was lost: every read here is taken again
  const [closeTried, setCloseTried] = useState(false);   // a close whose reply was lost: the next list read says whether it went through
  useEffect(() => {
    let on = true;
    const t = memTick;
    api.members(businessId).then((m) => on && setMem({ list: Array.isArray(m?.members) ? m.members : [], tick: t, failed: false }),
      () => on && setMem((x) => ({ list: x.list ?? null, tick: t, failed: true })));
    return () => { on = false; };
  }, [businessId, said, memTick, rev]);
  const gate = teamGate({ tick: memTick, readTick: mem.tick, failed: mem.failed, savedSome, unknown: unknownSome });
  // where bookings and callbacks move: another live location of the same business
  const liveOthers = others.filter((o) => stateOf(o) === "live");
  const [target, setTarget] = useState("");
  const [pick, setPick] = useState(0);   // moves on with every change of destination: each read gets its own preview key
  const to = target || liveOthers[0]?.id || "";
  const toName = others.find((o) => o.id === to)?.name ?? "another location";
  // each preview is kept with the destination (and save) it was read for: until the read for the destination now chosen
  // has answered, the preview is loading, so no move or cancel can go out against clashes the admin didn't see
  const [pv, setPv] = useState({ key: "", value: undefined });
  const pvKey = previewKey({ locationId, to, pick, said, rev });
  const preview = pv.key === pvKey ? pv.value : undefined;   // undefined: loading; null: couldn't load
  const [card, setCard] = useState(undefined);
  // the clash choice belongs to the preview it was made on: a new preview (another destination, or read again after a
  // move) starts unchosen, so nothing is canceled without a fresh choice
  const [cancel, setCancel] = useState({ key: "", on: false });
  const cancelClashes = cancel.key === pvKey && cancel.on;
  const setCancelClashes = (on) => setCancel({ key: pvKey, on });
  const [moveReason, setMoveReason] = useState("");
  useEffect(() => {
    let on = true;
    (to ? api.closePreview(locationId, to) : Promise.reject(new Error("none"))).then((p) => on && setPv({ key: pvKey, value: p }), () => on && setPv({ key: pvKey, value: null }));
    return () => { on = false; };
  }, [locationId, to, pick, said, rev, pvKey]);
  useEffect(() => { let on = true; api.card(locationId).then((c) => on && setCard(c), () => on && setCard(null)); return () => { on = false; }; }, [locationId, said, rev]);
  // a close whose reply was lost, then read as closed: it went through, so say so instead of offering Close again
  const doneRef = useRef(false);
  useEffect(() => {
    if (!doneRef.current && closedAfterUnknown(closeTried, l)) {
      doneRef.current = true;
      onClosed(`${l.name} closed. Its history stays under Closed locations. The first reply was lost, so this was read again.`);
    }
  }, [closeTried, l, onClosed]);
  const onlyHere = useMemo(() => (members ?? []).filter((m) => Array.isArray(m.locations) && m.locations.length === 1 && m.locations[0] === locationId), [members, locationId]);
  const steps = STEPS.map((s, i) => (i === 1 ? terms.appointments[0].toUpperCase() + terms.appointments.slice(1) : s));

  if (!l) {
    return <section className="owner-page"><div className="lc-errline" role="alert">{locs.status === "loading" ? "Loading the location…" : "This location isn't open, or you can't see it. Nothing was changed."} <button type="button" className="lc-link" onClick={onBack}>Back</button></div></section>;
  }
  const word = l.name;
  async function act(fn, text) {
    setBusy(true); setErr("");
    // text: the words to show, or a function of the server's answer (its own counts)
    try { const r = await fn(); setSaid(typeof text === "function" ? text(r) : text); setRev((x) => x + 1); await locs.reload(); }
    // a lost reply, or clashes that changed since the preview: read again (a new preview starts with nothing chosen)
    catch (e) { setErr(errorWords(e.code, terms)); if (outcomeUnknown(e.code) || e.code === "CLASHES_CHANGED") { setRev((x) => x + 1); locs.reload(); } }
    finally { setBusy(false); }
  }
  async function closeIt() {
    if (typed.trim() !== l.name || reason.trim().length < 3) { setErr(`Type ${l.name} exactly and add a reason. Nothing was changed.`); return; }
    setBusy(true); setErr("");
    try {
      const r = await api.close(l.id, typed.trim(), reason.trim());
      onClosed(`${l.name} closed. Its history stays under Closed locations.${r?.numbers_held ? " Its number is held for 30 days." : ""}`);
    } catch (e) {
      setErr(errorWords(e.code, terms));
      if (outcomeUnknown(e.code)) { setCloseTried(true); setRev((x) => x + 1); locs.reload(); }   // read again: closedAfterUnknown(closeTried, l)
    } finally { setBusy(false); }
  }
  const blocked1 = l.is_main || open.length === 1;
  const billing = closeBilling(l, l.name, locs.allowance);
  const nums = l.numbers ?? [];
  const tiles = closeTiles(preview, card?.staff, nums.length);
  const tile = (v, bad) => (v === null ? (bad ? "?" : "…") : v);
  const bookings = preview?.bookings ?? [];
  const clashes = bookings.filter((x) => !x.fits);
  const regulated = preview?.regulated === true;
  const when = (iso) => new Date(iso).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit", timeZone: l.time_zone || "America/New_York" });
  // the confirmation counts what zella_location_close_move says it did, never the preview read before it
  // cancelling sends the clashes shown here; if they changed, nothing moves and the preview is read again (CLASHES_CHANGED)
  const moveItems = async () => {
    if (!preview) return;
    await act(() => api.closeMove(l.id, to, cancelClashes, moveReason.trim(), clashIds(preview, cancelClashes)), (r) => moveResultWords(r, { toName, terms }));
  };
  // one save per team member: if one fails, the ones before it are already saved, so say so and read the team again
  async function saveMembers() {
    setBusy(true); setErr("");
    let saved = 0;
    try {
      for (const m of onlyHere) { const dest = moveTo[m.member_id] ?? others[0]?.id; await api.memberSet(m.member_id, dest === "all" ? [] : [dest], reason.trim()); saved++; }
      // Save waits for a fresh team read for this save, and the saves are recorded (afterTeamSave, teamGate)
      setSaid("Their locations are changed."); setSavedSome(true); setMemTick((t) => t + 1); await locs.reload();
    } catch (e) {
      setErr(saved ? `${partialStopWords(saved, onlyHere.length, e.code, terms, "team members", "work")} Save stays off until the team is read again.` : errorWords(e.code, terms));
      // some saved, or a lost reply: read the team again; Save waits for that read (teamGate)
      const next = afterTeamSave({ saved, code: e.code });
      if (next.savedSome) setSavedSome(true);
      if (next.unknown) setUnknownSome(true);
      if (next.reread) { setMemTick((t) => t + 1); locs.reload(); }
    } finally { setBusy(false); }
  }
  const told = regulated ? `Each message to the ${terms.customers} is a draft a person approves before anything is sent.`
    : `The ${terms.customers} are told by text or email within the contact hours, only where they can be reached, with a way to reply STOP.`;

  let body = null;
  if (n === 1) body = <>
    <div className="lc-warnline">You're closing this for the business. Only the business's owner can ask for it. Say who asked, in the reason on the last step.</div>
    <div className="lc-bigtiles">
      <div className="lc-num"><span>Future {terms.appointments}</span><b>{tile(tiles.future, preview === null)}</b>{preview === null && <small>{to ? "Couldn't load" : "No live location to compare"}</small>}</div>
      <div className="lc-num"><span>Numbers</span><b>{nums.length}</b></div>
      <div className="lc-num"><span>People only here</span><b>{tile(tiles.peopleOnly, card === null)}</b>{card === null && <small>Couldn't load</small>}</div>
      <div className="lc-num"><span>Open callbacks</span><b>{tile(tiles.callbacks, preview === null)}</b></div>
    </div>
    {l.is_main && open.length > 1 && <>
      <label className="lc-field"><span>Choose the new main location first</span>
        <select value={newMain} onChange={(e) => setNewMain(e.target.value)}><option value="">Choose a location</option>
          {others.filter((o) => stateOf(o) === "live").map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}</select></label>
      {newMain && <><Reason value={reason} onChange={setReason} />
        <div><button type="button" className="owner-secondary-button" disabled={busy || !canManage || reason.trim().length < 3}
          onClick={() => act(() => api.makeMain(newMain, reason.trim()), `${others.find((o) => o.id === newMain)?.name} is now the main location.`)}>Make it main</button></div></>}
    </>}
    {open.length === 1 && <div className="lc-errline">A business always has one location. To stop the business, use Manage on the business.</div>}
  </>;
  const destSelect = (
    <label className="lc-field"><span>Move them to</span>
      <select value={to} disabled={busy} onChange={(e) => { setTarget(e.target.value); setPick((x) => x + 1); }}>{liveOthers.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}</select>
      <small>Same time, same staff where they also work there. Only a live location of this business.</small></label>
  );
  // after a change of destination the choice stays on screen while that destination's preview loads
  if (n === 2) body = preview === undefined ? <>{pv.value?.bookings?.length > 0 && destSelect}<p className="lc-muted" role="status">{pv.value ? `Checking what fits at ${toName}` : `Loading the ${terms.appointments}`}</p></>
    : preview === null ? <div className="lc-errline" role="alert">{to ? `The ${terms.appointments} couldn't load. Nothing has changed.` : `No other live location to move them to. Nothing has changed.`}</div>
    : !bookings.length ? <p className="lc-muted">No future {terms.appointments} at {word}. Nothing to move.</p> : <>
    <p className="lc-p">{bookings.length} future {terms.appointments} at {word}. Nothing is canceled without a choice here.</p>
    {destSelect}
    <div className="lc-scard"><div className="lc-scard-h"><h3>{tiles.fits} that fit at {toName}</h3></div><p>They move to {toName}. {told}</p></div>
    {clashes.length > 0 && <div className="lc-scard"><div className="lc-scard-h"><h3>{clashes.length} that clash</h3><span className="lc-tag is-warning">Can't move</span></div>
      <ul className="lc-ol is-plain">{clashes.map((c) => <li key={c.appointment_id}>{when(c.start_time)}: {clashWord(c.clash, toName)}.</li>)}</ul>
      <CheckRow checked={cancelClashes} onChange={setCancelClashes} disabled={busy}>Cancel these {clashes.length} and tell the {terms.customers}</CheckRow>
      {!cancelClashes && <p className="lc-muted">Left as they are, they stay at {word}, and closing is refused until they're moved or canceled.</p>}</div>}
    {regulated && <div className="lc-field"><span>Drafts for you to approve</span><p className="lc-note">This industry is sensitive, so nothing is sent: each message becomes a draft. A person approves it, within the contact hours and only where the {terms.customers} can be reached.</p></div>}
    <Reason value={moveReason} onChange={setMoveReason} placeholder="Who asked, and how" />
    <div><button type="button" className="owner-secondary-button" disabled={busy || !canManage || !preview || moveReason.trim().length < 3}
      onClick={moveItems}>
      {cancelClashes && clashes.length ? `Move ${tiles.fits} and cancel ${clashes.length}` : `Move ${tiles.fits} to ${toName}`}</button></div>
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
    <div className="lc-scard"><div className="lc-scard-h"><h3>{!members ? "People" : `${onlyHere.length} ${onlyHere.length === 1 ? "person works" : "people work"} only at ${word}`}</h3></div>
      {members === undefined && <p className="lc-muted" role="status">Loading team members</p>}
      {members !== undefined && gate.note && (gate.tone === "status" ? <p className="lc-muted" role="status">{gate.note}</p>
        : <p className="lc-errline" role="alert">{gate.note} <button type="button" className="lc-link" onClick={() => setMemTick((t) => t + 1)}>Try again</button></p>)}
      {members && onlyHere.length === 0 && <p className="lc-muted">No one works only here.</p>}
      {onlyHere.map((m, i) => (
        <div key={m.member_id} className="lc-fgrid">
          <label className="lc-field"><span>Team member {i + 1}, {m.role}</span>
            <select value={moveTo[m.member_id] ?? others[0]?.id ?? ""} onChange={(e) => setMoveTo({ ...moveTo, [m.member_id]: e.target.value })}>
              {others.map((o) => <option key={o.id} value={o.id}>Works at {o.name}</option>)}<option value="all">Works at every location</option></select></label>
        </div>
      ))}
      {onlyHere.length > 0 && <><Reason value={reason} onChange={setReason} />
        <div><button type="button" className="owner-secondary-button" disabled={busy || !canManage || !gate.canSave || reason.trim().length < 3}
          onClick={saveMembers}>Save where they work</button></div></>}
    </div>
    {card?.staff && Number(card.staff.staff_only_here) > 0 && <div className="lc-scard"><div className="lc-scard-h"><h3>{card.staff.staff_only_here} staff work only at {word}</h3></div>
      <p className="lc-muted">Their {terms.appointments} move with step 2. Change where they work on another location's page: Change who works here.</p></div>}
    <div className="lc-scard"><div className="lc-scard-h"><h3>{preview ? `${tiles.callbacks} open callback${tiles.callbacks === 1 ? "" : "s"}` : "Open callbacks"}</h3></div>
      {preview === undefined && <p className="lc-muted" role="status">Loading</p>}
      {preview === null && <p className="lc-muted">Couldn't load. Nothing has changed.</p>}
      {preview && tiles.callbacks === 0 && <p className="lc-muted">None.</p>}
      {preview && tiles.callbacks > 0 && <>
        <p>They move to {toName} with the {terms.appointments} on step 2{bookings.length ? "" : ", or here"}.</p>
        {!bookings.length && <>{destSelect}<Reason value={moveReason} onChange={setMoveReason} />
          <div><button type="button" className="owner-secondary-button" disabled={busy || !canManage || moveReason.trim().length < 3} onClick={moveItems}>Move them to {toName}</button></div></>}
      </>}</div>
  </>;
  if (n === 5) body = <>
    <What danger items={[["event_busy", `${word} stops taking ${terms.appointments} and moves to Closed locations.`],
      nums.length > 0 && ["call", `${nums.map((x) => formatPhone(x.e164)).join(", ")} held for 30 days, then the owner chooses.`],
      ["history", "History stays under Closed locations."], ["receipt_long", billing]]} />
    <BeforeAfter label={word} now={stateOf(l) === "paused" ? "Paused" : stateOf(l) === "setup" ? "Setting up" : "Live"} after="Closed" afterNote="History kept, read only" danger />
    <Reason value={reason} onChange={setReason} placeholder="Who asked, and how" bad={Boolean(err) && reason.trim().length < 3} />
    <TypedConfirm word={l.name} value={typed} onChange={setTyped} verb="close it" disabled={busy} />
  </>;

  return (
    <section className="owner-page lc-close zp-parts">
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
          <What items={[["event_busy", `${word} stops taking ${terms.appointments} and moves to Closed locations.`],
            preview && bookings.length > 0 && ["swap_horiz", `${tiles.fits} ${terms.appointments} move to ${toName}${clashes.length ? `, ${clashes.length} ${cancelClashes ? "canceled" : "clash"}` : ""}`],
            preview && tiles.callbacks > 0 && ["phone_callback", `${tiles.callbacks} callback${tiles.callbacks === 1 ? "" : "s"} move${tiles.callbacks === 1 ? "s" : ""}`],
            ["call", "Number held 30 days"], ["receipt_long", billing]]} />
          <p className="lc-muted">{terms.customers[0].toUpperCase() + terms.customers.slice(1)} and their consent stay with the business.</p>
        </aside>
      </div>
    </section>
  );
}
