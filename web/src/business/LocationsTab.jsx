// The business page's Locations section (approved mock-up MA2, owner decisions LO1 to LO15, AA3, AA6, AA10, AA11):
// the list of a business's locations sorted by what needs action first, one location's page, Add location, Pause and
// the small dialogs from Manage. Every number and state comes from the database functions in locationsApi.js; the
// screens never decide (NN-6, ARC-2). What the server doesn't send yet shows as "Not available yet", never 0 (UX-1).
// Words: locations.js (pure, tested in web/tests/locations.test.mjs).
import { useEffect, useMemo, useRef, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { Icon } from "../BusinessUI";
import { formatPhone } from "../lib/format.js";
import { moneyText } from "../lib/money.js";
import ManageMenu from "./ManageMenu";
import { AddLocationPopup, LocConfirm, PausePopup } from "./LocationPopups";
import { Alert, Field } from "../ui/PopupParts";
import { api, useLocationReads } from "./locationsApi";
import {
  STATE_WORD, STATE_TONE, stateOf, sortForAction, allowanceView, slotsOf, addMode, zoneWord, zoneAbbr, zoneDiffers, settingChip,
  goLiveView, nextStepView, textingWord, weekRows, weekdayIn, readErrorWords, termsOf, cardRows, holdLine, historyCursor, numberRoute, requestsNotice,
  sortCards, waitingView, openNowView, staffView, callsView, numberModeWord, numberNext, historyRow,
  holdTarget,
} from "./locations.js";
import "./locations.css";
import { screenZone } from "../lib/time";

const addressText = (a) => (a ? [a.line1, a.line2, a.city, [a.state, a.postal_code].filter(Boolean).join(" ")].filter(Boolean).join(", ") : "");
const timeAt = (ms) => new Date(ms).toLocaleTimeString("en-US", { timeZone: screenZone(), hour: "numeric", minute: "2-digit" });

export function StateTag({ state }) {
  return <span className={`lc-tag is-${STATE_TONE[state] ?? "neutral"}`}>{STATE_WORD[state] ?? STATE_WORD.unknown}</span>;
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

// a plain click opens the location in the page; a click with a modifier key, a middle click or the browser's own link
// actions (copy, open in a new tab) use its real address
const plainClick = (e) => e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey;

function LocationCard({ businessId, l, read, mainTz, several, onOpen }) {
  const st = stateOf(l);
  // a card read that came back empty is a failed read too: its rows say "Couldn't load", never left out (UX-1)
  const rows = cardRows({ loc: l, goLive: read?.goLive, goLiveError: Boolean(read?.goLiveError), card: read?.card, cardError: Boolean(read && (read.cardError || !read.card)), mainTz });
  const num = l.numbers?.[0];
  const mode = numberWords(num, read?.goLive);
  return (
    <article className={`lc-card is-${st}`}>
      <div className="lc-card-top">
        <div className="lc-card-chips">
          <span className="lc-chips"><StateTag state={st} />{several && l.is_main && <span className="lc-tag is-plain">Main</span>}</span>
          {zoneDiffers(l.time_zone, mainTz) && <span className="lc-tag is-plain">{zoneWord(l.time_zone)}</span>}
        </div>
        <a className="lc-card-open" href={`/businesses/${businessId}/locations/${l.id}`} onClick={(e) => { if (!plainClick(e)) return; e.preventDefault(); onOpen(l.id); }}>{l.name}</a>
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
  // a card that failed, or came back empty, leaves the totals unknown: never a 0 that leaves a location out (UX-1)
  const cardFailed = open.some((l) => reads[l.id] && (reads[l.id].cardError || !reads[l.id].card));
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
      {canManage && requestsNotice(locs.requests) && <div className="lc-warnline" role="status">{requestsNotice(locs.requests)} <button type="button" className="lc-link" onClick={locs.reload}>Try again</button></div>}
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
        {shown.map((l) => <LocationCard key={l.id} businessId={businessId} l={l} read={reads[l.id]} mainTz={mainTz} several={open.length > 1} onOpen={onOpen} />)}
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
                <div><button type="button" className="lc-link" onClick={() => onOpen(c.id)}><b>{c.name}</b></button>
                  <small>Closed {c.closed_at ? new Date(c.closed_at).toLocaleDateString("en-US", { timeZone: screenZone(), month: "short", day: "numeric" }) : ""}.{" "}
                    {hs.length ? hs.map(holdLine).join(" ") : locs.holds ? "No number held." : "Number holds couldn't load."}</small></div>
              </div>
            );
          })}
        </div>
      </details>
      {adding && <AddLocationPopup businessId={businessId} b={b} al={al} main={main} open={open} reads={reads} terms={terms}
        onClose={() => setAdding(false)} onDone={() => locs.reload()} check={locs.addCheck ?? null} setCheck={locs.setAddCheck} />}
      {cancelReq && <LocConfirm title={`Cancel the request for ${cancelReq.name}?`} lines={["Nothing was added or charged for it. Canceling ends the request."]} button="Cancel request"
        terms={terms} onClose={() => setCancelReq(null)} onRun={(r) => api.cancelRequest(cancelReq.id, r)} onUnknown={locs.reload}
        onDone={() => { setCancelReq(null); setNotice(`Request for ${cancelReq.name} canceled. Nothing was added or charged.`); locs.reload(); }} />}
      {holdOpen && <HoldDialog h={holdOpen} open={open} terms={terms} onClose={() => setHoldOpen(null)} onUnknown={locs.reload}
        onDone={(t) => { setHoldOpen(null); setNotice(t); locs.reload(); }} />}
    </div>
  );
}

function HoldDialog({ h, open, terms, onClose, onDone, onUnknown }) {
  const [choice, setChoice] = useState("keep");
  const [target, setTarget] = useState(holdTarget(open));
  const words = { keep: "kept as an extra number on the main location", move: "moved", release: "marked to be released" };
  return (
    <LocConfirm title={`${formatPhone(h.e164)}: keep, move or release?`} lines={["The 30 days are over. Only the business's owner chooses: say who asked, in the reason."]}
      button="Save the choice" terms={terms} onClose={onClose} onUnknown={onUnknown} ready={choice !== "move" || Boolean(target)}
      onRun={(r) => api.decideNumber(h.id, choice, choice === "move" ? target : null, r)}
      onDone={() => onDone(`${formatPhone(h.e164)} ${words[choice]}.`)}>
      <fieldset className="lc-plain">
        <legend className="zs-sr-only">What happens to the number</legend>
        <div className="zp-opts">
          {[["keep", "Keep it as an extra number", "store"], ["move", "Move it to another location", "swap_horiz"], ["release", "Release it", "call_end"]].map(([k, t, ic]) => (
            <label key={k} className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name={ic} /></span><b>{t}</b>
              <input type="radio" name="hold" value={k} checked={choice === k} onChange={() => setChoice(k)} /></label>
          ))}
        </div>
      </fieldset>
      {choice === "move" && <Field label="Move to" icon="location_on"><select value={target} onChange={(e) => setTarget(e.target.value)}>
        {open.map((l) => <option key={l.id} value={l.id}>{l.name}</option>)}</select></Field>}
    </LocConfirm>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// Setting editors: greeting, transfers and location knowledge (zella_location_setting_set); "Use the business's
// setting" (zella_location_setting_reset). The server checks every value (SEC-13).
// ---------------------------------------------------------------------------------------------------------------------
function SettingDialog({ l, kind, value, terms, onClose, onDone, onUnknown }) {
  const [greeting, setGreeting] = useState(typeof value === "string" ? value : "");
  const [t, setT] = useState({ transfer_number: value?.transfer_number ?? "", fallback_number: value?.fallback_number ?? "" });
  const [qa, setQa] = useState(Array.isArray(value) && value.length ? value : [{ question: "", answer: "" }]);
  const title = { greeting: `Greeting at ${l.name}`, transfers: `Transfers at ${l.name}`, knowledge: `Location knowledge at ${l.name}` }[kind];
  const payload = () => kind === "greeting" ? greeting.trim()
    : kind === "transfers" ? Object.fromEntries(Object.entries(t).map(([k, v]) => [k, v.replace(/[^\d+]/g, "")]).filter(([, v]) => v))
      : qa.filter((x) => x.question.trim() || x.answer.trim()).map((x) => ({ question: x.question.trim(), answer: x.answer.trim() }));
  return (
    <LocConfirm title={title} button="Save for this location" terms={terms} onClose={onClose} onUnknown={onUnknown}
      onRun={(r) => api.setSetting(l.id, kind, payload(), r)} onDone={() => onDone(`${title.replace(/ at .*/, "")} saved for ${l.name}. It now says Changed here.`)}>
      {kind === "greeting" && <Field label="What callers hear first" icon="chat"><textarea rows={3} maxLength={300} value={greeting} onChange={(e) => setGreeting(e.target.value)} /></Field>}
      {kind === "transfers" && <>
        <Field label="Transfer number" icon="call" hint="A US number with its country code."><input inputMode="tel" value={t.transfer_number} onChange={(e) => setT({ ...t, transfer_number: e.target.value })} placeholder="+1 555 555 0190" /></Field>
        <Field label="If nobody answers, try (optional)" icon="call"><input inputMode="tel" value={t.fallback_number} onChange={(e) => setT({ ...t, fallback_number: e.target.value })} /></Field>
      </>}
      {kind === "knowledge" && <>
        {qa.map((x, i) => (
          <div key={i} className="lc-qa">
            <Field label={`Question ${i + 1}`}><input value={x.question} maxLength={200} onChange={(e) => setQa(qa.map((y, j) => (j === i ? { ...y, question: e.target.value } : y)))} /></Field>
            <Field label={`Answer ${i + 1}`}><textarea rows={2} maxLength={1000} value={x.answer} onChange={(e) => setQa(qa.map((y, j) => (j === i ? { ...y, answer: e.target.value } : y)))} /></Field>
          </div>
        ))}
        {qa.length < 20 && <button type="button" className="zp-link" onClick={() => setQa([...qa, { question: "", answer: "" }])}>Add another answer</button>}
      </>}
    </LocConfirm>
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// One location
// ---------------------------------------------------------------------------------------------------------------------
export function LocationDetail({ l, b, locs, terms, canManage, onBack, onTab, onCloseFlow, notice, setNotice }) {
  const [tick, setTick] = useState(0);   // when this page last asked for a read again (a Refresh, a save)
  const reads = useLocationReads([l.id], `${locs.at}:${tick}`);
  // the clock is the latest read's time, so today's weekday and the calls today follow midnight after a Refresh
  const now = Math.max(Number(locs.at) || 0, tick) || undefined;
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
  const cardBad = Boolean(read && (read.cardError || !read.card));
  const canEdit = canManage && read?.settings?.can_edit === true && st !== "closed";
  const refresh = () => { setTick(Date.now()); locs.reload(); };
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
    // only the choice states numberNext has words for; an assigned or verified number that isn't active yet goes to
    // nextStepView ("isn't active yet"), never "has no number yet"
    const v = gl.next === "number" && numberRoute(numberChoice, Boolean(num)) === "numberNext"
      ? numberNext(numberChoice, { name: l.name, number: num?.e164, testCallsOn: gl.testCallsOn })
      : nextStepView(read.goLive, { name: l.name, number: num?.e164, numberActive: num?.status === "active", testCallsOn: gl.testCallsOn });
    const act = { phone: () => onTab("phone"), transfers: () => setDialog({ kind: "transfers" }), greeting: () => setDialog({ kind: "greeting" }),
      knowledge: () => setDialog({ kind: "knowledge" }), test_call: () => setDialog({ kind: "test_call" }), go_live: () => setDialog({ kind: "go_live" }),
      choose: () => setDialog({ kind: "choose" }), order: () => setDialog({ kind: "order" }) }[v.action];
    const showBtn = act && (v.action === "phone" || canEdit || (canManage && ["test_call", "go_live", "order", "choose"].includes(v.action)));
    next = <div className="lc-next"><div><h3>{v.title}</h3><p>{v.body}</p></div>{showBtn && <button type="button" className="owner-primary-button" onClick={act}>{v.button}</button>}</div>;
  } else if (st === "paused") {
    next = <div className="lc-next"><div><h3>Paused{l.paused_until ? ` until ${new Date(l.paused_until).toLocaleDateString("en-US", { timeZone: screenZone(), month: "short", day: "numeric" })}` : ""}</h3>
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
      {/* the name, state and number here come from the list: a refresh of it that failed is said here too (UX-1) */}
      {locs.status === "stale" && (
        <div className="lc-warnline" role="status">Couldn't refresh at {timeAt(locs.failedAt)}. Showing what loaded at {timeAt(locs.at)}. <button type="button" className="lc-link" onClick={refresh}>Try again</button></div>
      )}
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
      <History l={l} abbr={abbr} gen={`${locs.at}:${tick}`} />

      {dialog?.kind === "pause" && <PausePopup l={l} b={b} al={locs.allowance} terms={terms} onClose={() => setDialog(null)} onDone={done} onUnknown={refresh} />}
      {dialog?.kind === "rename" && <RenameDialog l={l} terms={terms} onClose={() => setDialog(null)} onDone={done} onUnknown={refresh} />}
      {dialog?.kind === "resume" && <LocConfirm title={`Resume ${l.name}?`} lines={[`${l.name} starts taking ${terms.appointments} again.`]} button={`Resume ${l.name}`} terms={terms} onUnknown={refresh}
        onClose={() => setDialog(null)} onRun={(r) => api.resume(l.id, r)} onDone={() => done(`${l.name} resumed. It's taking ${terms.appointments} again.`)} />}
      {dialog?.kind === "main" && <LocConfirm title={`Make ${l.name} the main location?`} lines={["Main is the location the business is named after. Only the label moves; nothing else changes."]} button="Make main" terms={terms} onUnknown={refresh}
        onClose={() => setDialog(null)} onRun={(r) => api.makeMain(l.id, r)} onDone={() => done(`${l.name} is now the main location.`)} />}
      {dialog?.kind === "test_call" && <LocConfirm title={`Request a test call to ${l.name}?`} lines={[`The request is recorded. A test call goes only to ${num ? formatPhone(num.e164) : "its own number"}, and every test call is logged.`]} button="Request a test call" terms={terms} onUnknown={refresh}
        onClose={() => setDialog(null)} onRun={(r) => api.testCall(l.id, r)} onDone={() => done("Test call requested. Its result shows here once it's recorded.")} />}
      {dialog?.kind === "go_live" && <LocConfirm title={`Put ${l.name} live?`} lines={[`Every go live check is done. ${l.name} starts answering as itself.`]} button="Go live" terms={terms} onUnknown={refresh}
        onClose={() => setDialog(null)} onRun={(r) => api.goLiveNow(l.id, r)} onDone={() => done(`${l.name} is live.`)} />}
      {dialog?.kind === "reset" && <LocConfirm title="Use the business's setting?" lines={[`${l.name} goes back to the business's setting. What was changed here is removed.`]} button="Use the business's setting" terms={terms} onUnknown={refresh}
        onClose={() => setDialog(null)} onRun={(r) => api.resetSetting(l.id, dialog.key, r)} onDone={() => done(`${l.name} uses the business's setting again.`)} />}
      {dialog?.kind === "staff" && <StaffDialog l={l} businessId={b.id} terms={terms} onClose={() => setDialog(null)} onDone={done} onUnknown={refresh} />}
      {dialog?.kind === "choose" && <ChooseNumberDialog l={l} terms={terms} onClose={() => setDialog(null)} onDone={done} onUnknown={refresh} />}
      {dialog?.kind === "order" && <OrderNumberDialog l={l} terms={terms} onClose={() => setDialog(null)} onDone={done} onUnknown={refresh} />}
      {["greeting", "transfers", "knowledge"].includes(dialog?.kind) && <SettingDialog l={l} kind={dialog.kind} value={setting(dialog.kind)?.value} terms={terms} onClose={() => setDialog(null)} onDone={done} onUnknown={refresh} />}
    </div>
  );
}

// A location's history of changes (zella_location_history): folded, 10 at a time, newest first. gen changes with every
// refresh of the location (a saved change, Refresh): what was read before is dropped, and read again from the first page
// when the fold is open, or when it next opens.
function History({ l, abbr, gen }) {
  const [state, setState] = useState({ items: [], next: null, status: "idle", error: "", gen });
  const fold = useRef(null);
  const asked = useRef(0);
  const load = (before) => {
    const mine = ++asked.current;
    setState((x) => ({ ...x, status: "loading" }));
    api.history(l.id, before).then((r) => { if (mine === asked.current) setState((x) => ({ ...x, items: before ? [...x.items, ...(r?.items ?? [])] : (r?.items ?? []), next: historyCursor(r), status: "ready", error: "" })); },
      (e) => { if (mine === asked.current) setState((x) => ({ ...x, status: "error", error: readErrorWords(e.code) })); });
  };
  if (state.gen !== gen) setState({ items: [], next: null, status: "idle", error: "", gen });
  useEffect(() => {
    if (state.status === "idle" && fold.current?.open) load(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [state.status, gen]);
  return (
    <details ref={fold} className="lc-fold" onToggle={(e) => { if (e.currentTarget.open && state.status === "idle") load(null); }}>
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
    // a missing team list is unavailable, never "no staff" (UX-1)
    callOwnerFunction("setup_load", { businessId }).then((r) => {
      const team = Array.isArray(r?.team) ? r.team : Array.isArray(r?.setup?.team) ? r.setup.team : null;
      if (team) setStaff(team); else setErr("The team list wasn't in the answer. Nothing was changed. Close this and try again.");
    }, (e) => setErr(readErrorWords(e?.message)));
  }, [businessId]);
  const changed = Object.entries(pick).filter(([, v]) => v !== "keep");
  return (
    <LocConfirm title={`Who works at ${l.name}`} button="Save who works here" terms={terms} onClose={onClose} ready={changed.length > 0}
      onRun={async (r) => {
        // one save per person: if one fails, the ones before it are saved, so say so and refresh (never "nothing changed")
        let saved = 0;
        try { for (const [id, v] of changed) { await api.staffSet(id, v === "here" ? [l.id] : [], r); saved++; } }
        catch (e) {
          if (!saved) throw e;
          onDone(`Saved where ${saved} of ${changed.length} people work, then this stopped: ${errorWords(e.code, terms).replace(/ Nothing was changed\.$/, "")} The others weren't saved. Open Change who works here again for them.`);
          return null;
        }
        return changed.length;
      }}
      onDone={(n) => { if (n !== null) onDone(`Saved where ${n} ${n === 1 ? "person works" : "people work"}.`); }}>
      <p className="zp-muted">Someone who works at every location can be booked at any of them, never at two at once.</p>
      {err && <Alert tone="d" title="The team couldn't load">{err}</Alert>}
      {!staff && !err && <p className="lc-muted" role="status">Loading the team</p>}
      {staff?.length === 0 && <p className="lc-muted">No staff yet. Add them on the setup's Team step.</p>}
      {staff?.map((s) => (
        <Field key={s.id} label={s.name} icon="person">
          <select value={pick[s.id] ?? "keep"} onChange={(e) => setPick({ ...pick, [s.id]: e.target.value })}>
            <option value="keep">Keep as it is</option><option value="here">Works only at {l.name}</option><option value="all">Works at every location</option>
          </select></Field>
      ))}
    </LocConfirm>
  );
}

// choose how a location gets its number (zella_location_number_choose)
function ChooseNumberDialog({ l, terms, onClose, onDone, onUnknown }) {
  const [mode, setMode] = useState("new");
  const [fwd, setFwd] = useState("");
  return (
    <LocConfirm title={`How ${l.name} gets its number`} button="Save the choice" terms={terms} onClose={onClose} onUnknown={onUnknown} ready={mode === "new" || Boolean(fwd.trim())}
      onRun={(r) => api.numberChoose(l.id, mode, mode === "forward" ? fwd.trim() : null, r)}
      onDone={() => onDone(mode === "new" ? `${l.name} gets a new Zella Voice number. It's waiting to be ordered.` : `${l.name} forwards its own number. A setup test call verifies it.`)}>
      <fieldset className="lc-plain">
        <legend className="zs-sr-only">The number</legend>
        <div className="zp-opts">
          <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="bolt" /></span><b>A new Zella Voice number</b>
            <input type="radio" name="cn" checked={mode === "new"} onChange={() => setMode("new")} /><small>Ordered through Number orders; the Zella Voice owner approves it.</small></label>
          <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="call" /></span><b>Its own number, forwarded</b>
            <input type="radio" name="cn" checked={mode === "forward"} onChange={() => setMode("forward")} /><small>A setup test call verifies it.</small></label>
        </div>
      </fieldset>
      {mode === "forward" && <Field label="Its number" icon="call"><input inputMode="tel" placeholder="(555) 555 0190" value={fwd} onChange={(e) => setFwd(e.target.value)} /></Field>}
    </LocConfirm>
  );
}

// order the chosen new number (zella_location_number_order; telephony.manage, approved by the owner on Number orders)
function OrderNumberDialog({ l, terms, onClose, onDone, onUnknown }) {
  const [number, setNumber] = useState("");
  const [key] = useState(() => (typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : null));
  return (
    <LocConfirm title={`Order ${l.name}'s new number`} lines={["The order waits for the Zella Voice owner's approval. Nothing is bought until then."]} button="Send the order" terms={terms}
      onClose={onClose} onUnknown={onUnknown} ready={Boolean(number.trim()) && Boolean(key)} onRun={(r) => api.numberOrder(l.id, number.trim(), r, key)}
      onDone={() => onDone(`Order sent for ${formatPhone(number.trim())}. It lands at ${l.name} once it's approved and added.`)}>
      <Field label="The number to order" icon="call" hint="A US number, chosen from the provider's available numbers."><input inputMode="tel" value={number} onChange={(e) => setNumber(e.target.value)} placeholder="+1 555 555 0190" /></Field>
    </LocConfirm>
  );
}

function RenameDialog({ l, terms, onClose, onDone, onUnknown }) {
  const [name, setName] = useState(l.name);
  return (
    <LocConfirm title={`Rename ${l.name}`} button="Rename" terms={terms} onClose={onClose} onUnknown={onUnknown} ready={name.trim().length > 0 && name.trim() !== l.name}
      onRun={(r) => api.rename(l.id, name.trim(), r)} onDone={() => onDone(`${l.name} renamed to ${name.trim()}.`)}>
      <Field label="New name" icon="store"><input value={name} maxLength={80} onChange={(e) => setName(e.target.value)} /></Field>
      <p className="zp-muted">Where the name is used: the team's screens, and a greeting or message written with it.</p>
    </LocConfirm>
  );
}

// The section: the list, or one location from the address (/businesses/<id>/locations/<locationId>)
// locNotice and setLocNotice: the page's confirmation line, held by the business page so a close's confirmation shows
// on this list after the close flow (else held here)
export default function LocationsTab({ businessId, b, term, canManage, locations: locs, locationId, onLocation, setTab, onCloseFlow, locNotice, setLocNotice }) {
  const [ownNotice, setOwnNotice] = useState("");
  const notice = setLocNotice ? locNotice : ownNotice;
  const setNotice = setLocNotice ?? setOwnNotice;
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
