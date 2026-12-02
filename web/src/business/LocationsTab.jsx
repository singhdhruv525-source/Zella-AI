// The business page's Locations section (approved mock-up MA2, owner decisions LO1 to LO15, AA3, AA6, AA10, AA11):
// the list of a business's locations sorted by what needs action first, one location's page, Add location, Pause and
// the small dialogs from Manage. Every number and state comes from the database functions in locationsApi.js; the
// screens never decide (NN-6, ARC-2). What the server doesn't send yet shows as "Not available yet", never 0 (UX-1).
// Words: locations.js (pure, tested in web/tests/locations.test.mjs).
import { useEffect, useMemo, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { createPortal } from "react-dom";
import { DialogFocus } from "../useDialogFocus";
import { SheetGrip } from "../navigation/SheetGrip";
import { Icon } from "../BusinessUI";
import { formatPhone } from "../lib/format.js";
import { moneyText } from "../lib/money.js";
import ManageMenu from "./ManageMenu";
import { api, useLocationReads } from "./locationsApi";
import {
  STATE_WORD, STATE_TONE, stateOf, sortForAction, allowanceView, slotsOf, addMode, zoneWord, zoneAbbr, zoneDiffers, settingChip,
  goLiveView, nextStepView, textingWord, weekRows, weekdayIn, errorWords, termsOf, cardRows, holdLine, pauseLines, planName,
  sortCards, waitingView, openNowView, staffView, callsView, numberModeWord, numberNext, historyRow,
} from "./locations.js";
import "./locations.css";

const ZONES = ["America/New_York", "America/Chicago", "America/Denver", "America/Phoenix", "America/Los_Angeles", "America/Anchorage", "Pacific/Honolulu"];
const addressText = (a) => (a ? [a.line1, a.line2, a.city, [a.state, a.postal_code].filter(Boolean).join(" ")].filter(Boolean).join(", ") : "");
const timeAt = (ms) => new Date(ms).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });

export function StateTag({ state }) {
  return <span className={`lc-tag is-${STATE_TONE[state] ?? "neutral"}`}>{STATE_WORD[state] ?? STATE_WORD.unknown}</span>;
}

// One dialog pattern (UX-15): focus moves in, stays in and returns; Escape closes the top one only (UX-17)
export function LocDialog({ title, children, onClose, busy, wide }) {
  return createPortal(
    <DialogFocus onClose={onClose} busy={busy}>
      <div className="owner-modal-overlay" onMouseDown={(e) => e.target === e.currentTarget && !busy && onClose()}>
        <div className={`bd-confirm owner-modal lc-dialog${wide ? " is-wide" : ""}`} role="dialog" aria-modal="true" aria-labelledby="lc-dialog-title">
          <SheetGrip />
          <h2 id="lc-dialog-title" className="lc-dialog-title">{title}</h2>
          {children}
        </div>
      </div>
    </DialogFocus>, document.body);
}

export function Reason({ value, onChange, label = "Reason", placeholder = "Who asked, and why", bad }) {
  return (
    <label className={`lc-field${bad ? " is-bad" : ""}`}>
      <span>{label}</span>
      <textarea value={value} onChange={(e) => onChange(e.target.value)} rows={2} maxLength={300} placeholder={placeholder} aria-invalid={bad ? "true" : undefined} />
      <small>Kept in the business's history. At least 3 characters.</small>
    </label>
  );
}

// A small write with a reason: the server's answer decides the words shown after (UX-2)
export function ReasonDialog({ title, lines = [], button, danger, onRun, onDone, onClose, terms, children, ready = true }) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  async function run() {
    setBusy(true); setErr("");
    try { const r = await onRun(reason.trim()); onDone(r); } catch (e) { setErr(errorWords(e.code, terms)); } finally { setBusy(false); }
  }
  return (
    <LocDialog title={title} onClose={onClose} busy={busy}>
      {lines.map((l) => <p key={l} className="lc-p">{l}</p>)}
      {children}
      <Reason value={reason} onChange={setReason} />
      {err && <div className="owner-form-error" role="alert">{err}</div>}
      <div className="ic-actions">
        <button type="button" className="owner-secondary-button" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="button" className={danger ? "bd-danger-button" : "owner-primary-button"} onClick={run} disabled={busy || reason.trim().length < 3 || !ready}>{busy ? "Working…" : button}</button>
      </div>
    </LocDialog>
  );
}

function Tile({ label, value, note, need, quiet, small }) {
  return (
    <div className={`lc-num${need ? " is-need" : ""}`}>
      <span>{label}</span>
      {quiet ? <b className="lc-num-quiet">{value}</b> : <b>{value}</b>}
      {note && <small>{note}</small>}
      {small && <small className="lc-small">{small}</small>}
    </div>
  );
}

function GoBar({ steps }) {
  return <span className="lc-gob" aria-hidden="true">{steps.map((s) => <i key={s.key} className={`is-${s.tone}`} />)}</span>;
}

// the number's words: how it was chosen (the go-live number step's detail), else whether it is active
const numberWords = (num, goLive) => {
  const mode = numberModeWord(goLive?.steps?.find((s) => s.step === "number")?.detail);
  return mode || (num ? (num.status === "active" ? "Number active" : "Number not active yet") : "");
};

function LocationCard({ l, read, mainTz, several, onOpen }) {
  const st = stateOf(l);
  const rows = cardRows({ loc: l, goLive: read?.goLive, goLiveError: Boolean(read?.goLiveError), card: read?.card, cardError: Boolean(read?.cardError), mainTz });
  const num = l.numbers?.[0];
  const mode = numberWords(num, read?.goLive);
  return (
    <article className={`lc-card is-${st}`}>
      <div className="lc-card-top">
        <div className="lc-card-chips">
          <span className="lc-chips"><StateTag state={st} />{several && l.is_main && <span className="lc-tag is-plain">Main</span>}</span>
          {zoneDiffers(l.time_zone, mainTz) && <span className="lc-tag is-plain">{zoneWord(l.time_zone)}</span>}
        </div>
        <a className="lc-card-open" href={`#${l.id}`} onClick={(e) => { e.preventDefault(); onOpen(l.id); }}>{l.name}</a>
        <div className="lc-card-num">
          {num ? <><b>{formatPhone(num.e164)}</b> <span>{mode}</span></> : <span>{mode || "No number yet"}</span>}
        </div>
      </div>
      <dl className="lc-rows">
        {!read && <div className="lc-row"><dt>Go live</dt><dd><span className="lc-sk" /></dd></div>}
        {read && rows.map((r) => (
          <div key={r.label} className="lc-row">
            <dt>{r.label}</dt>
            <dd className={r.tone ? `is-${r.tone}` : undefined}>{r.bar && <GoBar steps={r.bar} />}{r.text}{r.small && <small className="lc-small">{r.small}</small>}</dd>
          </div>
        ))}
      </dl>
    </article>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// The list
// ---------------------------------------------------------------------------------------------------------------------
export function LocationsList({ businessId, b, locs, terms, canManage, onOpen, notice, setNotice }) {
  const [adding, setAdding] = useState(false);
  const [holdOpen, setHoldOpen] = useState(null);
  const [cancelReq, setCancelReq] = useState(null);
  const items = useMemo(() => locs.list?.items ?? [], [locs.list]);
  const open = useMemo(() => sortForAction(items), [items]);
  const closed = items.filter((l) => stateOf(l) === "closed");
  const ids = useMemo(() => open.map((l) => l.id), [open]);
  const reads = useLocationReads(ids, locs.at);
  const main = items.find((l) => l.is_main);
  const mainTz = main?.time_zone ?? b.timezone;
  const al = locs.allowance;
  const av = allowanceView(al);
  const slots = slotsOf(al);
  const add = addMode(al, canManage);
  const live = open.filter((l) => stateOf(l) === "live").length;
  const setup = open.filter((l) => stateOf(l) === "setup").length;
  const paused = open.filter((l) => stateOf(l) === "paused").length;
  const cardsById = Object.fromEntries(open.map((l) => [l.id, reads[l.id]?.card]).filter(([, c]) => c));
  const shown = sortCards(open, cardsById);
  const allRead = open.every((l) => reads[l.id]);
  const cardFailed = open.some((l) => reads[l.id]?.cardError);
  const openNow = Object.values(cardsById).filter((c) => c.status === "active" && c.open_now?.open).length;
  const waits = Object.values(cardsById).map((c) => waitingView(c.waiting)).filter(Boolean);
  const waitTotal = waits.reduce((n, w) => n + w.total, 0), overdue = waits.reduce((n, w) => n + w.overdue, 0);
  const backfill = waits.find((w) => w.backfill)?.backfill ?? "";
  const pending = (locs.requests?.items ?? []).filter((r) => r.status === "requested");
  const due = (locs.holds?.items ?? []).filter((h) => h.status === "decision_due");

  const head = (
    <div className="lc-head">
      <h2>Locations</h2>
      <p className="lc-head-sub">
        {locs.list ? <><b>{open.length} location{open.length === 1 ? "" : "s"}, {live} live.</b> {av ? `${av.plan} includes ${al.included}.` : ""} Sorted by what needs action first.</> : "The business's locations, sorted by what needs action first."}
      </p>
      {(add.mode === "included" || add.mode === "paid") && <button type="button" className="owner-primary-button" onClick={() => setAdding(true)}>Add location</button>}
      {add.text && <p className="lc-head-why">{add.text}{add.mode === "limit" && <> <a className="lc-link" href={`/businesses/${businessId}/billing`}>Open Billing</a></>}</p>}
    </div>
  );

  if (locs.status === "loading") {
    return (
      <div className="lc-stack" aria-busy="true">
        {head}
        <div className="lc-nums">{[1, 2, 3, 4].map((i) => <div key={i} className="lc-num"><span className="lc-sk" style={{ width: "60%" }} /><span className="lc-sk lc-sk-big" /></div>)}</div>
        <div className="lc-grid">{[1, 2].map((i) => <div key={i} className="lc-card lc-card-sk"><span className="lc-sk" style={{ width: "50%" }} /><span className="lc-sk" /><span className="lc-sk" style={{ width: "80%" }} /></div>)}</div>
        <p className="lc-muted" role="status">Loading locations</p>
      </div>
    );
  }
  if (locs.status === "error") {
    return (
      <div className="lc-stack">
        {head}
        <div className="lc-nums">{["Locations", "Live", "Open now", "Waiting"].map((t) => <Tile key={t} label={t} value="?" note="Couldn't load" />)}</div>
        <div className="lc-errline" role="alert">Locations couldn't load. Nothing has changed. <button type="button" className="lc-link" onClick={locs.reload}>Try again</button></div>
      </div>
    );
  }

  return (
    <div className="lc-stack">
      {notice && <div className="lc-toast" role="status"><span>{notice}</span><button type="button" onClick={() => setNotice("")}>Dismiss</button></div>}
      {head}
      {locs.status === "stale" && (
        <div className="lc-warnline" role="status">Couldn't refresh at {timeAt(locs.failedAt)}. Showing what loaded at {timeAt(locs.at)}. <button type="button" className="lc-link" onClick={locs.reload}>Try again</button></div>
      )}
      <div className="lc-nums">
        <Tile label="Locations" value={av?.value ?? "?"} note={av?.note ?? "Couldn't load"} />
        <Tile label="Live" value={live} note={[setup ? `${setup} setting up` : "", paused ? `${paused} paused` : ""].filter(Boolean).join(", ") || "All live"} />
        {!allRead ? <Tile label="Open now" value="…" note="Loading" /> : cardFailed ? <Tile label="Open now" value="?" note="Couldn't load" />
          : <Tile label="Open now" value={openNow} note="Each on its own clock" />}
        {!allRead ? <Tile label="Waiting" value="…" note="Loading" /> : cardFailed ? <Tile label="Waiting" value="?" note="Couldn't load" />
          : <Tile label="Waiting" value={waitTotal} need={overdue > 0} note={overdue ? `${overdue} overdue` : "Callbacks due and calls needing a person"} small={backfill} />}
      </div>
      {av && (
        <div className="lc-allow">
          <b>{av.plan}</b>
          <span className="lc-slots" aria-hidden="true">
            {slots.slots.map((s, i) => <i key={i} className={`is-${s}`} />)}
            {slots.more && <span className="lc-more">{slots.more}</span>}
          </span>
          <span>{av.strip}</span>
        </div>
      )}
      {pending.map((r) => (
        <div key={r.id} className="lc-next is-calm">
          <div><h3>{r.name}: sent for approval</h3>
            <p>Paid extra location, {moneyText(r.price_cents, r.currency ?? "USD").replace(/\.00$/, "")} a month. Waiting for the Zella Voice owner or partner. Nothing is added or charged until then.</p></div>
          <div className="lc-next-side"><span className="lc-tag is-warning">Sent for approval</span>
            {canManage && <button type="button" className="lc-link" onClick={() => setCancelReq(r)}>Cancel request</button>}</div>
        </div>
      ))}
      {due.map((h) => (
        <div key={h.id} className="lc-next">
          <div><h3>{h.location_name}'s number: the owner chooses</h3><p>{holdLine(h)}</p></div>
          {canManage && <button type="button" className="owner-secondary-button" onClick={() => setHoldOpen(h)}>Choose for the owner</button>}
        </div>
      ))}
      <div className="lc-grid">
        {shown.map((l) => <LocationCard key={l.id} l={l} read={reads[l.id]} mainTz={mainTz} several={open.length > 1} onOpen={onOpen} />)}
      </div>
      {open.length === 0 && <p className="lc-muted">No open locations. A business always has one; if none shows, try again.</p>}
      <details className="lc-fold">
        <summary>Closed locations ({closed.length})</summary>
        <div className="lc-list">
          {closed.length === 0 && <p className="lc-muted">None closed. A closed location's history stays here.</p>}
          {closed.map((c) => {
            const hs = (locs.holds?.items ?? []).filter((h) => h.location_id === c.id);
            return (
              <div key={c.id} className="lc-li">
                <div><b>{c.name}</b>
                  <small>Closed {c.closed_at ? new Date(c.closed_at).toLocaleDateString("en-US", { month: "short", day: "numeric" }) : ""}.{" "}
                    {hs.length ? hs.map(holdLine).join(" ") : locs.holds ? "No number held." : "Number holds couldn't load."}</small></div>
              </div>
            );
          })}
        </div>
      </details>
      {adding && <AddPanel businessId={businessId} b={b} al={al} main={main} open={open} terms={terms}
        onClose={() => setAdding(false)} onDone={(text) => { setAdding(false); setNotice(text); locs.reload(); }} />}
      {cancelReq && <ReasonDialog title={`Cancel the request for ${cancelReq.name}?`} lines={["Nothing was added or charged for it. Canceling ends the request."]} button="Cancel request"
        terms={terms} onClose={() => setCancelReq(null)} onRun={(r) => api.cancelRequest(cancelReq.id, r)}
        onDone={() => { setCancelReq(null); setNotice(`Request for ${cancelReq.name} canceled. Nothing was added or charged.`); locs.reload(); }} />}
      {holdOpen && <HoldDialog h={holdOpen} open={open} terms={terms} onClose={() => setHoldOpen(null)}
        onDone={(t) => { setHoldOpen(null); setNotice(t); locs.reload(); }} />}
    </div>
  );
}

function HoldDialog({ h, open, terms, onClose, onDone }) {
  const [choice, setChoice] = useState("keep");
  const [target, setTarget] = useState(open.find((l) => !l.is_main)?.id ?? "");
  const words = { keep: "kept as an extra number on the main location", move: "moved", release: "marked to be released" };
  return (
    <ReasonDialog title={`${formatPhone(h.e164)}: keep, move or release?`} lines={["The 30 days are over. Only the business's owner chooses: say who asked, in the reason."]}
      button="Save the choice" terms={terms} onClose={onClose} ready={choice !== "move" || Boolean(target)}
      onRun={(r) => api.decideNumber(h.id, choice, choice === "move" ? target : null, r)}
      onDone={() => onDone(`${formatPhone(h.e164)} ${words[choice]}.`)}>
      <fieldset className="lc-choice">
        <legend className="zs-sr-only">What happens to the number</legend>
        {[["keep", "Keep it as an extra number"], ["move", "Move it to another location"], ["release", "Release it"]].map(([k, t]) => (
          <label key={k}><input type="radio" name="hold" value={k} checked={choice === k} onChange={() => setChoice(k)} /><b>{t}</b>
            {k === "move" && choice === "move" && (
              <select className="lc-select" aria-label="Move to" value={target} onChange={(e) => setTarget(e.target.value)}>
                {open.map((l) => <option key={l.id} value={l.id}>{l.name}</option>)}
              </select>)}
          </label>
        ))}
      </fieldset>
    </ReasonDialog>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// Add a location: a side panel over the list, 4 steps, the cost from the server's allowance (LO1, LO2, LO5, AA1, AA3)
// ---------------------------------------------------------------------------------------------------------------------
function AddPanel({ businessId, b, al, main, open, terms, onClose, onDone }) {
  const [step, setStep] = useState(1);
  const [f, setF] = useState({ name: "", line1: "", city: "", state: "", postal: "", zone: main?.time_zone ?? b.timezone ?? "America/New_York", copy: "", num: "new", fwd: "", reason: "" });
  const [leave, setLeave] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const set = (k) => (e) => setF((x) => ({ ...x, [k]: e.target.value }));
  const dirty = Boolean(f.name || f.line1 || f.city || f.reason);
  const close = () => (dirty ? setLeave(true) : onClose());
  const paid = al?.next === "paid";
  const price = moneyText(al?.extra_price_cents, al?.currency ?? "USD").replace(/\.00$/, "");
  const plan = planName(al?.tier);
  const mainTz = main?.time_zone ?? b.timezone;
  const steps = ["Name and place", "Settings", "Number", "Review and cost"];
  const can1 = f.name.trim().length > 0 && f.line1.trim().length > 0;
  const copyFrom = open.filter((l) => !l.is_main && (l.changed_settings ?? []).length);
  const address = { line1: f.line1.trim(), city: f.city.trim() || undefined, state: f.state.trim() || undefined, postal_code: f.postal.trim() || undefined, country: "US" };

  async function submit() {
    if (f.reason.trim().length < 3) { setErr("Add what the business asked for. Nothing was changed."); return; }
    setBusy(true); setErr("");
    try {
      const r = await api.addWithNumber(businessId, f.name.trim(), f.zone, address, f.copy || null, f.num, f.num === "forward" ? f.fwd.trim() : null, f.reason.trim());
      onDone(r?.result === "requested"
        ? `Sent for approval. The Zella Voice owner or partner approves ${f.name.trim()} as a paid location. Nothing was added or charged yet. Its number is chosen once it's approved.`
        : `${f.name.trim()} added. It isn't taking calls yet: its go live checks are to do.${r?.number?.status === "waiting_for_order" ? " Its new number is waiting to be ordered." : r?.number?.status === "forward_unverified" ? " Its own number is recorded; a setup test call verifies forwarding." : ""}`);
    } catch (e) { setErr(errorWords(e.code, terms)); } finally { setBusy(false); }
  }

  return createPortal(
    <DialogFocus onClose={busy ? null : close} busy={busy}>
      <div className="lc-scrim" onMouseDown={(e) => e.target === e.currentTarget && !busy && close()}>
        <aside className="lc-panel" role="dialog" aria-modal="true" aria-labelledby="lc-add-title">
          <div className="lc-panel-head">
            <div className="lc-panel-title"><h2 id="lc-add-title">Add a location</h2><button type="button" className="owner-secondary-button" onClick={close} disabled={busy}>Close</button></div>
            <ol className="lc-psteps">{steps.map((s, i) => <li key={s} className={i + 1 < step ? "is-done" : i + 1 === step ? "is-now" : ""} aria-current={i + 1 === step ? "step" : undefined}><i />{i + 1}. {s}</li>)}</ol>
            {leave && <div className="lc-warnline" role="alert">Leave without adding? What you entered here is lost. <button type="button" className="lc-link" onClick={onClose}>Leave</button> <button type="button" className="lc-link" onClick={() => setLeave(false)}>Keep editing</button></div>}
          </div>
          <div className="lc-panel-body">
            {step === 1 && <>
              <label className="lc-field"><span>Location name</span><input value={f.name} onChange={set("name")} maxLength={80} autoComplete="off" data-autofocus />
                <small>The business's other locations can't have the same name.</small></label>
              <label className="lc-field"><span>Address</span><input value={f.line1} onChange={set("line1")} maxLength={200} autoComplete="off" placeholder="Street and number" /></label>
              <div className="lc-fgrid">
                <label className="lc-field"><span>City</span><input value={f.city} onChange={set("city")} maxLength={200} /></label>
                <label className="lc-field"><span>State</span><input value={f.state} onChange={set("state")} maxLength={40} /></label>
                <label className="lc-field"><span>ZIP code</span><input value={f.postal} onChange={set("postal")} maxLength={20} inputMode="numeric" /></label>
              </div>
              <label className="lc-field"><span>Time zone</span>
                <select value={f.zone} onChange={set("zone")}>{[...new Set([mainTz, ...ZONES].filter(Boolean))].map((z) => <option key={z} value={z}>{zoneWord(z)} ({z.split("/").pop().replace(/_/g, " ")})</option>)}</select>
                <small>{zoneDiffers(f.zone, mainTz) ? "Different time zone from Main: its times will show their zone on admin screens." : "Same time zone as Main."}</small></label>
              <div className="lc-field"><span>Main, for reference</span><p className="lc-ro">{[b.address_line_1, b.city, b.state, b.postal_code].filter(Boolean).join(", ") || "No address saved"}, {zoneWord(mainTz)}</p></div>
            </>}
            {step === 2 && <>
              <fieldset className="lc-choice">
                <legend className="lc-legend">Start from</legend>
                <label><input type="radio" name="copy" checked={!f.copy} onChange={() => setF((x) => ({ ...x, copy: "" }))} /><b>The business's settings</b>
                  <small>Hours, closed days, greeting, transfers and services stay the same as the business's until you change them at {f.name.trim() || "this location"}.</small></label>
                {copyFrom.map((l) => (
                  <label key={l.id}><input type="radio" name="copy" checked={f.copy === l.id} onChange={() => setF((x) => ({ ...x, copy: l.id }))} /><b>What was changed at {l.name}</b>
                    <small>Copies {l.changed_settings.filter((k) => k !== "knowledge").join(", ")}. Location knowledge is never copied.</small></label>
                ))}
              </fieldset>
              <p className="lc-muted">Staff choose where they work on the People page. {terms.customers[0].toUpperCase() + terms.customers.slice(1)}, consent, templates and automations are shared by every location.</p>
            </>}
            {step === 3 && <>
              <p className="lc-muted">Every location answers on its own number.</p>
              <fieldset className="lc-choice">
                <legend className="zs-sr-only">How {f.name.trim() || "the location"} gets its number</legend>
                <label><input type="radio" name="num" checked={f.num === "new"} onChange={() => setF((x) => ({ ...x, num: "new" }))} /><b>New Zella Voice number</b>
                  <small>It becomes a number order. A platform admin who manages numbers orders it, and the Zella Voice owner approves it.</small></label>
                <label><input type="radio" name="num" checked={f.num === "forward"} onChange={() => setF((x) => ({ ...x, num: "forward" }))} /><b>Forward the location's own number</b>
                  <small>The location keeps its number and forwards calls to Zella Voice. A setup test call verifies it later.</small></label>
                {f.num === "forward" && <label className="lc-field"><span>Its number</span><input inputMode="tel" placeholder="+1 555 555 0190" value={f.fwd} onChange={set("fwd")} /></label>}
              </fieldset>
            </>}
            {step === 4 && <>
              <dl className="lc-kv">
                <div><dt>Name</dt><dd>{f.name}</dd></div>
                <div><dt>Address</dt><dd>{addressText(address)}</dd></div>
                <div><dt>Time zone</dt><dd>{zoneWord(f.zone)}</dd></div>
                <div><dt>Settings</dt><dd>{f.copy ? `Copied from ${open.find((l) => l.id === f.copy)?.name}` : "The business's, until changed here"}</dd></div>
                <div><dt>Number</dt><dd>{f.num === "new" ? "New Zella Voice number" : `Forwarded ${f.fwd.trim() || "number"}`}</dd></div>
              </dl>
              <div className="lc-cost">
                {paid ? <>
                  <span className="lc-muted">Extra location</span><span className="lc-cost-big">{price} a month</span>
                  <dl className="lc-tl"><div><dt>{plan} includes</dt><dd>{al.included} locations, all used</dd></div><div><dt>This one</dt><dd>1 extra location</dd></div><div><dt>Its phone number</dt><dd>Included</dd></div></dl>
                  <p>Charged by the day from the day it goes live. If it closes, the charge stops at the end of that billing period.</p>
                  <p>You're adding it for the business, so you send it for approval. The Zella Voice owner or partner approves it, and then {f.name.trim() || "it"} is added.</p>
                  <p className="lc-payoff">Nothing is charged yet: payments are off.</p>
                </> : <>
                  <span className="lc-cost-big">No extra cost</span>
                  <p>Uses 1 of the {al?.included} locations {plan} includes. Its phone number is included.</p>
                </>}
              </div>
              <Reason value={f.reason} onChange={(v) => setF((x) => ({ ...x, reason: v }))} label="What the business asked for" placeholder="Who asked, and how" bad={Boolean(err) && f.reason.trim().length < 3} />
              {err && <div className="owner-form-error" role="alert">{err}</div>}
            </>}
          </div>
          <div className="lc-panel-foot">
            {step > 1 ? <button type="button" className="owner-secondary-button" onClick={() => setStep(step - 1)} disabled={busy}>Back</button> : <span />}
            {step < 4
              ? <button type="button" className="owner-primary-button" onClick={() => setStep(step + 1)} disabled={(step === 1 && !can1) || (step === 3 && f.num === "forward" && !f.fwd.trim())}>Continue</button>
              : <button type="button" className="owner-primary-button" onClick={submit} disabled={busy}>{busy ? (paid ? "Sending…" : "Adding…") : paid ? "Send for approval" : "Add location"}</button>}
          </div>
          {step === 1 && !can1 && <p className="lc-panel-why">Add a name and an address to continue.</p>}
          {step === 3 && f.num === "forward" && !f.fwd.trim() && <p className="lc-panel-why">Add the number it forwards to continue.</p>}
        </aside>
      </div>
    </DialogFocus>, document.body);
}

// ---------------------------------------------------------------------------------------------------------------------
// Pause (LO4, AA18)
// ---------------------------------------------------------------------------------------------------------------------
export function PauseDialog({ l, al, terms, onClose, onDone }) {
  const [until, setUntil] = useState("open");
  const [date, setDate] = useState("");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const lines = pauseLines(l.name, terms, al);
  async function run() {
    if (reason.trim().length < 3) { setErr("Add a reason. Nothing was changed."); return; }
    if (until === "date" && !date) { setErr("Choose the date it resumes. Nothing was changed."); return; }
    setBusy(true); setErr("");
    try {
      const r = await api.pause(l.id, until === "date" ? `${date}T00:00:00` : null, reason.trim());
      onDone(`${l.name} paused. Callers hear it's closed for now and can leave a message.${Number.isFinite(r?.future_bookings) ? ` ${r.future_bookings} future ${terms.appointments} stay.` : ""}`);
    } catch (e) { setErr(errorWords(e.code, terms)); } finally { setBusy(false); }
  }
  return (
    <LocDialog title={`Pause ${l.name}?`} onClose={onClose} busy={busy}>
      <ul className="lc-does">{lines.yes.map((t) => <li key={t}>{t}</li>)}</ul>
      <ul className="lc-does is-no">{lines.no.map((t) => <li key={t}>{t}</li>)}</ul>
      <p className="lc-p">{lines.counts}</p>
      <fieldset className="lc-choice">
        <legend className="lc-legend">Until</legend>
        <label><input type="radio" name="until" checked={until === "open"} onChange={() => setUntil("open")} data-autofocus /><b>Until someone resumes it</b></label>
        <label><input type="radio" name="until" checked={until === "date"} onChange={() => setUntil("date")} /><b>Resume on a date</b>
          {until === "date" && <input type="date" className="lc-select" aria-label="Resume date" value={date} onChange={(e) => setDate(e.target.value)} />}</label>
      </fieldset>
      <Reason value={reason} onChange={setReason} bad={Boolean(err) && reason.trim().length < 3} />
      {err && <div className="owner-form-error" role="alert">{err}</div>}
      <div className="ic-actions">
        <button type="button" className="owner-secondary-button" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="button" className="owner-primary-button" onClick={run} disabled={busy}>{busy ? "Pausing…" : `Pause ${l.name}`}</button>
      </div>
    </LocDialog>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// Setting editors: greeting, transfers and location knowledge (zella_location_setting_set); "Use the business's
// setting" (zella_location_setting_reset). The server checks every value (SEC-13).
// ---------------------------------------------------------------------------------------------------------------------
function SettingDialog({ l, kind, value, terms, onClose, onDone }) {
  const [greeting, setGreeting] = useState(typeof value === "string" ? value : "");
  const [t, setT] = useState({ transfer_number: value?.transfer_number ?? "", fallback_number: value?.fallback_number ?? "" });
  const [qa, setQa] = useState(Array.isArray(value) && value.length ? value : [{ question: "", answer: "" }]);
  const title = { greeting: `Greeting at ${l.name}`, transfers: `Transfers at ${l.name}`, knowledge: `Location knowledge at ${l.name}` }[kind];
  const payload = () => kind === "greeting" ? greeting.trim()
    : kind === "transfers" ? Object.fromEntries(Object.entries(t).map(([k, v]) => [k, v.replace(/[^\d+]/g, "")]).filter(([, v]) => v))
      : qa.filter((x) => x.question.trim() || x.answer.trim()).map((x) => ({ question: x.question.trim(), answer: x.answer.trim() }));
  return (
    <ReasonDialog title={title} button="Save for this location" terms={terms} onClose={onClose}
      onRun={(r) => api.setSetting(l.id, kind, payload(), r)} onDone={() => onDone(`${title.replace(/ at .*/, "")} saved for ${l.name}. It now says Changed here.`)}>
      {kind === "greeting" && <label className="lc-field"><span>What callers hear first</span><textarea rows={3} maxLength={300} value={greeting} onChange={(e) => setGreeting(e.target.value)} data-autofocus /></label>}
      {kind === "transfers" && <>
        <label className="lc-field"><span>Transfer number</span><input inputMode="tel" value={t.transfer_number} onChange={(e) => setT({ ...t, transfer_number: e.target.value })} placeholder="+1 555 555 0190" data-autofocus /><small>A US number with its country code.</small></label>
        <label className="lc-field"><span>If nobody answers, try (optional)</span><input inputMode="tel" value={t.fallback_number} onChange={(e) => setT({ ...t, fallback_number: e.target.value })} /></label>
      </>}
      {kind === "knowledge" && <>
        {qa.map((x, i) => (
          <div key={i} className="lc-qa">
            <label className="lc-field"><span>Question {i + 1}</span><input value={x.question} maxLength={200} onChange={(e) => setQa(qa.map((y, j) => (j === i ? { ...y, question: e.target.value } : y)))} /></label>
            <label className="lc-field"><span>Answer {i + 1}</span><textarea rows={2} maxLength={1000} value={x.answer} onChange={(e) => setQa(qa.map((y, j) => (j === i ? { ...y, answer: e.target.value } : y)))} /></label>
          </div>
        ))}
        {qa.length < 20 && <button type="button" className="lc-link" onClick={() => setQa([...qa, { question: "", answer: "" }])}>Add another answer</button>}
      </>}
    </ReasonDialog>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// One location
// ---------------------------------------------------------------------------------------------------------------------
export function LocationDetail({ l, b, locs, terms, canManage, onBack, onTab, onCloseFlow, notice, setNotice }) {
  const [now] = useState(() => Date.now());
  const [tick, setTick] = useState(0);
  const reads = useLocationReads([l.id], `${locs.at}:${tick}`);
  const read = reads[l.id];
  const [dialog, setDialog] = useState(null);
  const items = locs.list?.items ?? [];
  const open = items.filter((x) => stateOf(x) !== "closed");
  const several = open.length > 1;
  const main = items.find((x) => x.is_main);
  const mainTz = main?.time_zone ?? b.timezone;
  const st = stateOf(l);
  const gl = read?.goLive ? goLiveView(read.goLive) : null;
  const settings = read?.settings?.settings ?? null;
  const setting = (k) => settings?.find((s) => s.key === k);
  const differs = zoneDiffers(l.time_zone, mainTz);
  const abbr = differs ? zoneAbbr(l.time_zone) : "";
  const num = l.numbers?.[0];
  const numberChoice = read?.goLive?.steps?.find((s) => s.step === "number")?.detail;
  const card = read?.card;
  const openV = openNowView(card?.open_now, abbr);
  const waitV = waitingView(card?.waiting);
  const staffV = staffView(card?.staff);
  const callsV = callsView(card?.calls_today, now);
  const cardBad = Boolean(read?.cardError);
  const canEdit = canManage && read?.settings?.can_edit === true && st !== "closed";
  const refresh = () => { setTick((x) => x + 1); locs.reload(); };
  const done = (text) => { setDialog(null); setNotice(text); refresh(); };

  const manage = canManage && st !== "closed" ? [
    { key: "rename", label: "Rename", detail: "Change the name callers and the team see.", run: () => setDialog({ kind: "rename" }) },
    ...(!l.is_main && st === "live" ? [{ key: "main", label: "Make main", detail: "Main is the location the business is named after.", run: () => setDialog({ kind: "main" }) }] : []),
    ...(st === "live" ? [{ key: "pause", label: "Pause", detail: "Calls are answered as closed for now; no new bookings.", run: () => setDialog({ kind: "pause" }) }] : []),
    ...(st === "paused" ? [{ key: "resume", label: "Resume", detail: "Starts taking bookings again.", run: () => setDialog({ kind: "resume" }) }] : []),
    { key: "close", label: "Close location", detail: "A full page flow with a typed confirmation.", danger: true, run: () => onCloseFlow(l.id) },
  ] : [];

  let next = null;
  if (st === "setup" && gl && !gl.main) {
    // the number step follows the location's number choice (zella_location_numbers.sql); the others, the step itself
    const v = gl.next === "number" && (numberChoice || !num)
      ? numberNext(numberChoice, { name: l.name, number: num?.e164, testCallsOn: gl.testCallsOn })
      : nextStepView(read.goLive, { name: l.name, number: num?.e164, numberActive: num?.status === "active", testCallsOn: gl.testCallsOn });
    const act = { phone: () => onTab("phone"), transfers: () => setDialog({ kind: "transfers" }), greeting: () => setDialog({ kind: "greeting" }),
      knowledge: () => setDialog({ kind: "knowledge" }), test_call: () => setDialog({ kind: "test_call" }), go_live: () => setDialog({ kind: "go_live" }),
      choose: () => setDialog({ kind: "choose" }), order: () => setDialog({ kind: "order" }) }[v.action];
    const showBtn = act && (v.action === "phone" || canEdit || (canManage && ["test_call", "go_live", "order", "choose"].includes(v.action)));
    next = <div className="lc-next"><div><h3>{v.title}</h3><p>{v.body}</p></div>{showBtn && <button type="button" className="owner-primary-button" onClick={act}>{v.button}</button>}</div>;
  } else if (st === "paused") {
    next = <div className="lc-next"><div><h3>Paused{l.paused_until ? ` until ${new Date(l.paused_until).toLocaleDateString("en-US", { month: "short", day: "numeric" })}` : ""}</h3>
      <p>Callers hear {l.name} is closed for now and can leave a message. No new {terms.appointments}.</p></div>
      {canManage && <button type="button" className="owner-primary-button" onClick={() => setDialog({ kind: "resume" })}>Resume {l.name}</button>}</div>;
  } else if (st === "live") {
    next = <div className="lc-next is-calm"><div><h3>Answering as {l.name}</h3><p>{l.is_main ? "Main uses the business's own go live checks, on Overview." : "All go live checks are done, including the owner's sign off."}</p></div></div>;
  }
  const chip = (k) => { const c = settingChip(setting(k)?.state); return c ? <span className={`lc-tag ${c.changed ? "is-changed" : "is-plain-mute"}`}>{c.text}</span> : null; };
  const bizLink = (k) => canEdit && setting(k)?.state === "changed_here"
    ? <button type="button" className="lc-link" onClick={() => setDialog({ kind: "reset", key: k })}>Use the business's setting</button> : null;
  const editBtn = (k, text) => canEdit ? <button type="button" className="lc-link" onClick={() => setDialog({ kind: k })}>{text}</button> : null;
  const today = weekdayIn(l.time_zone, now);
  const texting = gl?.steps?.find((s) => s.key === "texting");
  const hoursV = setting("hours")?.value;
  const closures = setting("closures")?.value ?? [];
  const trans = setting("transfers")?.value;
  const greet = setting("greeting")?.value;
  const know = setting("knowledge")?.value;
  const addr = setting("address")?.value;

  return (
    <div className="lc-stack">
      <button type="button" className="op-back lc-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Locations</button>
      {notice && <div className="lc-toast" role="status"><span>{notice}</span><button type="button" onClick={() => setNotice("")}>Dismiss</button></div>}
      <div className={`lc-hero is-${st}`}>
        <div>
          <span className="lc-eye">Location</span>
          <h2>{l.name}</h2>
          <div className="lc-chips"><StateTag state={st} />{several && l.is_main && <span className="lc-tag is-plain">Main</span>}<span className="lc-tag is-plain">{zoneWord(l.time_zone)}</span></div>
          <div className="lc-bign">{num ? formatPhone(num.e164) : "No number yet"}</div>
          {(num || numberChoice) && <div className="lc-hero-sub">{numberWords(num, read?.goLive)}</div>}
        </div>
        <div className="lc-hero-acts">
          <button type="button" className="owner-secondary-button" onClick={refresh}><Icon name="refresh" size="sm" />Refresh</button>
          <ManageMenu items={manage} id="lc-manage-list" label={`Manage ${l.name}`} />
        </div>
      </div>
      {!read && <div className="lc-stepper" aria-busy="true"><span className="lc-sk" /><p className="lc-muted" role="status">Loading {l.name}</p></div>}
      {read?.goLiveError && <div className="lc-errline" role="alert">The go live checks couldn't load. Nothing has changed. <button type="button" className="lc-link" onClick={refresh}>Try again</button></div>}
      {gl && !gl.main && (
        <ol className="lc-stepper" aria-label={`Go live checks, ${gl.label}`}>
          {gl.steps.map((s) => <li key={s.key} className={`is-${s.tone}`}><i /><b>{s.label}</b><span>{s.word}</span></li>)}
        </ol>
      )}
      {next}
      {st === "setup" && gl && !gl.main && !gl.testCallsOn && gl.next !== "test_call" && !(gl.next === "number" && numberChoice === "forward_unverified") && <div className="lc-warnline">Test call: blocked. The Setup test calls switch is off, so no test call can be placed to {num ? formatPhone(num.e164) : "its number"}. {l.name} can't go live until it's on. Only the Zella Voice owner and partner switch it on.</div>}
      {st === "setup" && card?.staff && Number(card.staff.bookable) === 0 && <div className="lc-warnline">No one can be booked at {l.name} yet. It can still go live: it answers and takes messages, with no {terms.appointments} until staff are added.</div>}
      <div className="lc-nums">
        {[["Open now", openV && { value: openV.value, note: openV.note }],
          ["Calls today", callsV && { value: callsV.value, note: st === "setup" ? "Not live yet" : callsV.note }],
          ["Waiting", waitV && { value: waitV.total, note: waitV.overdue ? waitV.overdueText : waitV.text, need: waitV.overdue > 0, small: waitV.backfill }],
          ["Staff", staffV && { value: staffV.value, note: staffV.note }]].map(([label, v]) => (v
          ? <Tile key={label} label={label} value={v.value} note={v.note} need={v.need} small={v.small} />
          : <Tile key={label} label={label} value={cardBad ? "?" : "…"} note={cardBad ? "Couldn't load" : "Loading"} />))}
      </div>
      {read?.settingsError && <div className="lc-errline" role="alert">{l.name}'s settings couldn't load. Nothing has changed. <button type="button" className="lc-link" onClick={refresh}>Try again</button></div>}
      {settings && (
        <div className="lc-two">
          <section className="lc-scard"><div className="lc-scard-h"><h3>Hours</h3>{chip("hours")}</div>
            <div className="lc-week">{weekRows(hoursV, abbr).map((r) => <div key={r.day} className={r.weekday === today ? "is-today" : ""}><span>{r.day}</span>{r.text}{r.weekday === today ? ", today" : ""}</div>)}</div>
            <p className="lc-muted">Closed days: {closures.length ? closures.map((c) => `${c.starts_on}${c.ends_on !== c.starts_on ? ` to ${c.ends_on}` : ""}${c.label ? ` (${c.label})` : ""}`).join(", ") : "none"}.</p>
            <p className="lc-muted">When {l.name} is closed, callers hear which location is open nearest and can leave a message for {l.name}.</p>
            <div className="lc-acts">{bizLink("hours")}</div></section>
          <section className="lc-scard"><div className="lc-scard-h"><h3>Number and texting</h3></div>
            <dl className="lc-kv">
              <div><dt>Number</dt><dd>{num ? formatPhone(num.e164) : "Not yet"}</dd></div>
              <div><dt>State</dt><dd>{num ? (num.status === "active" ? "Active" : "Not active yet") : "No number"}</dd></div>
              <div><dt>Texting</dt><dd>{texting ? textingWord({ state: texting.tone === "done" ? "done" : "to_do", detail: texting.detail }) : l.is_main ? "The business's registration" : "Couldn't load"}</dd></div>
            </dl>
            <p className="lc-muted">Every location answers on its own number. One texting registration covers all of the business's numbers.</p></section>
          <section className="lc-scard"><div className="lc-scard-h"><h3>Greeting</h3>{chip("greeting")}</div>
            {greet ? <p className="lc-bubble">"{greet}"</p> : <p className="lc-muted">No greeting yet.</p>}
            {l.is_main && <p className="lc-muted">Changing a setting here changes only the Main location. The business's settings are on Configuration.</p>}
            <div className="lc-acts">{bizLink("greeting")}{editBtn("greeting", "Edit greeting")}</div></section>
          <section className="lc-scard"><div className="lc-scard-h"><h3>Transfers</h3>{chip("transfers")}</div>
            {trans?.transfer_number ? <ol className="lc-ol"><li>{formatPhone(trans.transfer_number)}</li>{trans.fallback_number && <li>{formatPhone(trans.fallback_number)}, if nobody answers</li>}</ol> : <p className="lc-muted">No transfer number yet.</p>}
            <p className="lc-muted">If nobody answers: take a message and create 1 urgent callback.</p>
            <div className="lc-acts">{bizLink("transfers")}{editBtn("transfers", "Edit transfers")}</div></section>
          <section className="lc-scard"><div className="lc-scard-h"><h3>Location knowledge</h3>{chip("knowledge")}</div>
            {Array.isArray(know) && know.length ? <dl className="lc-kv is-stack">{know.map((k) => <div key={k.question}><dt>{k.question}</dt><dd>{k.answer}</dd></div>)}</dl> : <p className="lc-muted">No answers about {l.name} yet. Only answers written here are used for this location.</p>}
            <div className="lc-acts">{editBtn("knowledge", Array.isArray(know) && know.length ? "Edit location knowledge" : "Add location knowledge")}</div></section>
          <section className="lc-scard"><div className="lc-scard-h"><h3>Staff</h3></div>
            {staffV ? <>
              <p>{staffV.text}.{staffV.onlyHere ? ` ${staffV.onlyHere} work only here; the others work at every location.` : " Everyone works at every location."}</p>
              <p className="lc-muted">Someone who works at two locations can't be booked at both at once.</p>
            </> : <p className="lc-muted">{cardBad ? "Staff couldn't load." : "Loading staff"}</p>}
            <div className="lc-acts">{canEdit && <button type="button" className="lc-link" onClick={() => setDialog({ kind: "staff" })}>Change who works here</button>}</div></section>
          <section className="lc-scard"><div className="lc-scard-h"><h3>Address and time zone</h3>{chip("address")}</div>
            <p>{addressText(addr) || "No address saved"}</p><p>{zoneWord(l.time_zone)}</p>
            {differs && <p className="lc-warnline">{zoneWord(l.time_zone)}, not Main's {zoneWord(mainTz)}. Times for {l.name} show {abbr} on admin screens.</p>}
            <div className="lc-acts">{bizLink("address")}</div></section>
        </div>
      )}
      <section className="lc-scard"><div className="lc-scard-h"><h3>Waiting at {l.name}</h3></div>
        {waitV ? <>
          <p className={waitV.overdue ? "lc-hot" : undefined}>{waitV.text}{waitV.overdue ? `, ${waitV.overdueText}` : ""}.</p>
          {waitV.backfill && <p className="lc-small">{waitV.backfill}</p>}
          {waitV.total === 0 && st === "setup" && <p className="lc-muted">Callbacks and calls that need a person show here once {l.name} is live.</p>}
        </> : <p className="lc-muted">{cardBad ? "Couldn't load what's waiting. Nothing has changed." : "Loading"}</p>}
        <div><button type="button" className="lc-link" onClick={() => onTab("calls")}>See them in Calls</button></div></section>
      <History l={l} abbr={abbr} />

      {dialog?.kind === "pause" && <PauseDialog l={l} al={locs.allowance} terms={terms} onClose={() => setDialog(null)} onDone={done} />}
      {dialog?.kind === "rename" && <RenameDialog l={l} terms={terms} onClose={() => setDialog(null)} onDone={done} />}
      {dialog?.kind === "resume" && <ReasonDialog title={`Resume ${l.name}?`} lines={[`${l.name} starts taking ${terms.appointments} again.`]} button={`Resume ${l.name}`} terms={terms}
        onClose={() => setDialog(null)} onRun={(r) => api.resume(l.id, r)} onDone={() => done(`${l.name} resumed. It's taking ${terms.appointments} again.`)} />}
      {dialog?.kind === "main" && <ReasonDialog title={`Make ${l.name} the main location?`} lines={["Main is the location the business is named after. Only the label moves; nothing else changes."]} button="Make main" terms={terms}
        onClose={() => setDialog(null)} onRun={(r) => api.makeMain(l.id, r)} onDone={() => done(`${l.name} is now the main location.`)} />}
      {dialog?.kind === "test_call" && <ReasonDialog title={`Request a test call to ${l.name}?`} lines={[`The request is recorded. A test call goes only to ${num ? formatPhone(num.e164) : "its own number"}, and every test call is logged.`]} button="Request a test call" terms={terms}
        onClose={() => setDialog(null)} onRun={(r) => api.testCall(l.id, r)} onDone={() => done("Test call requested. Its result shows here once it's recorded.")} />}
      {dialog?.kind === "go_live" && <ReasonDialog title={`Put ${l.name} live?`} lines={[`Every go live check is done. ${l.name} starts answering as itself.`]} button="Go live" terms={terms}
        onClose={() => setDialog(null)} onRun={(r) => api.goLiveNow(l.id, r)} onDone={() => done(`${l.name} is live.`)} />}
      {dialog?.kind === "reset" && <ReasonDialog title="Use the business's setting?" lines={[`${l.name} goes back to the business's setting. What was changed here is removed.`]} button="Use the business's setting" terms={terms}
        onClose={() => setDialog(null)} onRun={(r) => api.resetSetting(l.id, dialog.key, r)} onDone={() => done(`${l.name} uses the business's setting again.`)} />}
      {dialog?.kind === "staff" && <StaffDialog l={l} businessId={b.id} terms={terms} onClose={() => setDialog(null)} onDone={done} />}
      {dialog?.kind === "choose" && <ChooseNumberDialog l={l} terms={terms} onClose={() => setDialog(null)} onDone={done} />}
      {dialog?.kind === "order" && <OrderNumberDialog l={l} terms={terms} onClose={() => setDialog(null)} onDone={done} />}
      {["greeting", "transfers", "knowledge"].includes(dialog?.kind) && <SettingDialog l={l} kind={dialog.kind} value={setting(dialog.kind)?.value} terms={terms} onClose={() => setDialog(null)} onDone={done} />}
    </div>
  );
}

// A location's history of changes (zella_location_history): folded, 10 at a time, newest first
function History({ l, abbr }) {
  const [state, setState] = useState({ items: [], next: null, status: "idle", error: "" });
  const load = (before) => {
    setState((x) => ({ ...x, status: "loading" }));
    api.history(l.id, before).then((r) => setState((x) => ({ items: before ? [...x.items, ...(r?.items ?? [])] : (r?.items ?? []), next: r?.next_before ?? null, status: "ready", error: "" })),
      (e) => setState((x) => ({ ...x, status: "error", error: errorWords(e.code) })));
  };
  return (
    <details className="lc-fold" onToggle={(e) => { if (e.currentTarget.open && state.status === "idle") load(null); }}>
      <summary>History of changes</summary>
      <div className="lc-list">
        {state.status === "loading" && !state.items.length && <p className="lc-muted" role="status">Loading the history</p>}
        {state.status === "error" && <p className="lc-errline" role="alert">The history couldn't load. {state.error} <button type="button" className="lc-link" onClick={() => load(null)}>Try again</button></p>}
        {state.status === "ready" && !state.items.length && <p className="lc-muted">No changes recorded for {l.name} yet.</p>}
        {state.items.map((h, i) => { const r = historyRow(h, l.time_zone, abbr); return <div key={`${h.at}${i}`} className="lc-li"><div><b>{r.title}</b><small>{r.meta}</small></div></div>; })}
        {state.next && <div><button type="button" className="lc-link" disabled={state.status === "loading"} onClick={() => load(state.next)}>{state.status === "loading" ? "Loading…" : "Show older changes"}</button></div>}
      </div>
    </details>
  );
}

// "Change who works here": each bookable staff member works at every location, or only here (zella_staff_locations_set;
// no rows = every location). The server has no read of each person's current links yet, so a person left on "Keep as
// it is" is not changed.
function StaffDialog({ l, businessId, terms, onClose, onDone }) {
  const [staff, setStaff] = useState(null);
  const [err, setErr] = useState("");
  const [pick, setPick] = useState({});
  useEffect(() => {
    callOwnerFunction("setup_load", { businessId }).then((r) => setStaff(r?.team ?? r?.setup?.team ?? []), (e) => setErr(errorWords(e?.message)));
  }, [businessId]);
  const changed = Object.entries(pick).filter(([, v]) => v !== "keep");
  return (
    <ReasonDialog title={`Who works at ${l.name}`} button="Save who works here" terms={terms} onClose={onClose} ready={changed.length > 0}
      onRun={async (r) => { for (const [id, v] of changed) await api.staffSet(id, v === "here" ? [l.id] : [], r); return changed.length; }}
      onDone={(n) => onDone(`Saved where ${n} ${n === 1 ? "person works" : "people work"}.`)}>
      <p className="lc-muted">Someone who works at every location can be booked at any of them, never at two at once.</p>
      {err && <div className="owner-form-error" role="alert">The team couldn't load. {err}</div>}
      {!staff && !err && <p className="lc-muted" role="status">Loading the team</p>}
      {staff?.length === 0 && <p className="lc-muted">No staff yet. Add them on the setup's Team step.</p>}
      {staff?.map((s) => (
        <label key={s.id} className="lc-field"><span>{s.name}</span>
          <select value={pick[s.id] ?? "keep"} onChange={(e) => setPick({ ...pick, [s.id]: e.target.value })}>
            <option value="keep">Keep as it is</option><option value="here">Works only at {l.name}</option><option value="all">Works at every location</option>
          </select></label>
      ))}
    </ReasonDialog>
  );
}

// choose how a location gets its number (zella_location_number_choose)
function ChooseNumberDialog({ l, terms, onClose, onDone }) {
  const [mode, setMode] = useState("new");
  const [fwd, setFwd] = useState("");
  return (
    <ReasonDialog title={`How ${l.name} gets its number`} button="Save the choice" terms={terms} onClose={onClose} ready={mode === "new" || Boolean(fwd.trim())}
      onRun={(r) => api.numberChoose(l.id, mode, mode === "forward" ? fwd.trim() : null, r)}
      onDone={() => onDone(mode === "new" ? `${l.name} gets a new Zella Voice number. It's waiting to be ordered.` : `${l.name} forwards its own number. A setup test call verifies it.`)}>
      <fieldset className="lc-choice">
        <legend className="zs-sr-only">The number</legend>
        <label><input type="radio" name="cn" checked={mode === "new"} onChange={() => setMode("new")} data-autofocus /><b>New Zella Voice number</b><small>Ordered through Number orders; the Zella Voice owner approves it.</small></label>
        <label><input type="radio" name="cn" checked={mode === "forward"} onChange={() => setMode("forward")} /><b>Forward the location's own number</b></label>
        {mode === "forward" && <label className="lc-field"><span>Its number</span><input inputMode="tel" placeholder="+1 555 555 0190" value={fwd} onChange={(e) => setFwd(e.target.value)} /></label>}
      </fieldset>
    </ReasonDialog>
  );
}

// order the chosen new number (zella_location_number_order; telephony.manage, approved by the owner on Number orders)
function OrderNumberDialog({ l, terms, onClose, onDone }) {
  const [number, setNumber] = useState("");
  const [key] = useState(() => (typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : null));
  return (
    <ReasonDialog title={`Order ${l.name}'s new number`} lines={["The order waits for the Zella Voice owner's approval. Nothing is bought until then."]} button="Send the order" terms={terms}
      onClose={onClose} ready={Boolean(number.trim()) && Boolean(key)} onRun={(r) => api.numberOrder(l.id, number.trim(), r, key)}
      onDone={() => onDone(`Order sent for ${formatPhone(number.trim())}. It lands at ${l.name} once it's approved and added.`)}>
      <label className="lc-field"><span>The number to order</span><input inputMode="tel" value={number} onChange={(e) => setNumber(e.target.value)} placeholder="+1 555 555 0190" data-autofocus />
        <small>A US number, chosen from the provider's available numbers.</small></label>
    </ReasonDialog>
  );
}

function RenameDialog({ l, terms, onClose, onDone }) {
  const [name, setName] = useState(l.name);
  return (
    <ReasonDialog title={`Rename ${l.name}`} button="Rename" terms={terms} onClose={onClose} ready={name.trim().length > 0 && name.trim() !== l.name}
      onRun={(r) => api.rename(l.id, name.trim(), r)} onDone={() => onDone(`${l.name} renamed to ${name.trim()}.`)}>
      <label className="lc-field"><span>New name</span><input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} data-autofocus /></label>
      <p className="lc-muted">Where the name is used: the team's screens, and a greeting or message written with it.</p>
    </ReasonDialog>
  );
}

// The section: the list, or one location from the address (/businesses/<id>/locations/<locationId>)
export default function LocationsTab({ businessId, b, term, canManage, locations: locs, locationId, onLocation, setTab, onCloseFlow }) {
  const [notice, setNotice] = useState("");
  const terms = termsOf(term);
  const l = locationId ? (locs.list?.items ?? []).find((x) => x.id === locationId) : null;
  if (locationId && l) {
    return <LocationDetail key={l.id} l={l} b={b} locs={locs} terms={terms} canManage={canManage} onBack={() => { setNotice(""); onLocation(null); }}
      onTab={setTab} onCloseFlow={onCloseFlow} notice={notice} setNotice={setNotice} />;
  }
  if (locationId && locs.status === "ready") {
    return <div className="lc-stack"><div className="lc-errline" role="alert">This location isn't one of this business's locations, or you can't see it. <button type="button" className="lc-link" onClick={() => onLocation(null)}>Open Locations</button></div></div>;
  }
  return <LocationsList businessId={businessId} b={b} locs={locs} terms={terms} canManage={canManage} onOpen={(id) => { setNotice(""); onLocation(id); }} notice={notice} setNotice={setNotice} />;
}
