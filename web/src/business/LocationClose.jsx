// Closing a location (approved mock-up MA2 view 5; LO9, LO13, SEC-18, UX-6): a full page flow in the setup builder's
// layout, with a typed confirmation. zella_location_close_preview says which future bookings fit at another location
// and why the others clash; zella_location_close_move moves what fits and the open callbacks, and cancels the clashes
// only when chosen (customers told through queued messages, or drafts a person approves in a regulated industry, COM-5).
// The database still refuses the close while the location is main or anything is left (zella_location_close).
import { useEffect, useMemo, useRef, useState } from "react";
import { Icon } from "../BusinessUI";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";
import { Notice, StatCard } from "./kit";
import { EMPTY, formatPhone } from "../lib/format.js";
import { api } from "./locationsApi";
import { BeforeAfter, CheckRow, Field, TypedConfirm, What } from "../ui/PopupParts";
import "../ui/popup.css";
import { clashIds, clashWord, closeBilling, closeMoveWords, closeTiles, closedAfterUnknown, errorWords, outcomeUnknown, stateOf, termsOf } from "./locations.js";

// the reason the server requires and audits, in the pop-up system's field
function Reason({ value, onChange, placeholder = "Who asked, and why", bad = false }) {
  return (
    <Field label="Reason" icon="chat" hint="Kept in the business's history. At least 3 characters." error={bad ? "Add a reason of at least 3 characters." : null}>
      <textarea rows={2} maxLength={300} value={value} onChange={(e) => onChange(e.target.value)} placeholder={placeholder} />
    </Field>
  );
}

// the flow's small parts in the kit's look: a box inside the step's card, a quiet line, a select field
function Box({ title, tag, children }) {
  return (
    <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:p-4 tw:text-sm">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">{title}</h3>{tag}</div>
      {children}
    </div>
  );
}
const Muted = ({ children, role }) => <p role={role} className="tw:m-0 tw:text-sm tw:text-muted-foreground">{children}</p>;
const SELECT = "tw:h-[var(--zella-tap-min)] tw:w-full tw:rounded-[var(--zella-radius-control)] tw:border tw:border-input tw:bg-background tw:px-3 tw:text-sm tw:text-foreground tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:disabled:opacity-50";
function Pick({ label, note, children }) {
  return <label className="tw:flex tw:min-w-0 tw:flex-col tw:gap-2 tw:text-sm"><span className="tw:font-medium">{label}</span>{children}{note && <span className="tw:text-muted-foreground">{note}</span>}</label>;
}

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
  const [memTick, setMemTick] = useState(0);   // read the team again after a save that stopped part way
  useEffect(() => { api.members(businessId).then((m) => setMembers(m?.members ?? []), () => setMembers(null)); }, [businessId, said, memTick]);
  // where bookings and callbacks move: another live location of the same business
  const liveOthers = others.filter((o) => stateOf(o) === "live");
  const [target, setTarget] = useState("");
  const to = target || liveOthers[0]?.id || "";
  const toName = others.find((o) => o.id === to)?.name ?? "another location";
  // each preview is kept with the destination (and save) it was read for: until the read for the destination now chosen
  // has answered, the preview is loading, so no move or cancel can go out against clashes the admin didn't see
  const [pv, setPv] = useState({ key: "", value: undefined });
  const [pvTry, setPvTry] = useState(0);   // Try again after a preview that couldn't load
  const pvKey = `${to}|${said}|${pvTry}`;
  const preview = pv.key === pvKey ? pv.value : undefined;   // undefined: loading; null: couldn't load
  const [card, setCard] = useState(undefined);
  // the choice to cancel the clashes belongs to the one preview it was made on: a preview read again (another
  // destination, after a save, Try again) starts unticked, so it is never carried to clashes not shown when it was ticked
  const [cancelOn, setCancelOn] = useState(null);
  const cancelClashes = Boolean(preview) && cancelOn === preview;
  const setCancelClashes = (v) => setCancelOn(v ? preview : null);
  const [moveReason, setMoveReason] = useState("");
  useEffect(() => {
    let on = true;
    (to ? api.closePreview(locationId, to) : Promise.reject(new Error("none"))).then((p) => on && setPv({ key: pvKey, value: p }), () => on && setPv({ key: pvKey, value: null }));
    return () => { on = false; };
  }, [locationId, to, said, pvKey]);
  useEffect(() => { let on = true; api.card(locationId).then((c) => on && setCard(c), () => on && setCard(null)); return () => { on = false; }; }, [locationId, said]);
  // a close whose reply was lost, then read as closed: it went through, so say so instead of offering Close again (PR #184)
  const [closeTried, setCloseTried] = useState(false);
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
    return <section className="owner-page zv"><Notice tone={locs.status === "loading" ? "info" : "danger"} alert={locs.status !== "loading"}
      action={<span className="tw:flex tw:gap-2">{locs.status === "error" && <Button type="button" variant="outline" size="sm" onClick={() => locs.reload()}>Try again</Button>}<Button type="button" variant="outline" size="sm" onClick={onBack}>Back</Button></span>}>
      {locs.status === "loading" ? "Loading the location…" : locs.status === "error" ? "The location didn't load. Nothing was changed." : "This location isn't open, or you can't see it. Nothing was changed."}</Notice></section>;
  }
  const word = l.name;
  // text: words for the toast, or a function of what the server answered
  // after: what to do once it went through (Make it main clears the shared reason, so it never pre-fills the Close reason)
  async function act(fn, text, after) {
    setBusy(true); setErr("");
    try { const r = await fn(); after?.(); setSaid(typeof text === "function" ? text(r) : text); await locs.reload(); }
    // clashes that changed since the preview: nothing moved, and the preview is read again (its choice starts unticked)
    // a lost reply (PR #184): it may have gone through, so the list and the preview are read again
    catch (e) { setErr(errorWords(e.code, terms)); if (e.code === "CLASHES_CHANGED") setPvTry((t) => t + 1); if (outcomeUnknown(e.code)) { setPvTry((t) => t + 1); locs.reload(); } }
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
      if (outcomeUnknown(e.code)) { setCloseTried(true); locs.reload(); }   // read again: closedAfterUnknown(closeTried, l)
    } finally { setBusy(false); }
  }
  const blocked1 = l.is_main || open.length === 1;
  const billing = closeBilling(l, l.name, locs.allowance);
  const nums = l.numbers ?? [];
  // closing holds active numbers only (zella_location_close), so only those are shown as held
  const held = nums.filter((x) => x?.status === "active");
  const tiles = closeTiles(preview, card?.staff, nums.length);
  // no other live location: nothing to compare with and no read was made, so the value is empty, not "Not available"
  const tile = (v, bad, none = false) => (v === null ? (bad ? (none ? EMPTY : "Not available") : "…") : v);
  const tileNote = preview === null ? (to ? "Couldn't load" : "No live location to compare") : undefined;
  const bookings = preview?.bookings ?? [];
  const clashes = bookings.filter((x) => !x.fits);
  // past 500 bookings the preview is partial (complete: false) and the move refuses to cancel any (TOO_MANY_TO_PREVIEW)
  const partial = preview?.complete === false;
  // the preview lists 500 at most; the server moves every one that fits, so a cut list never states an exact count
  const fitsText = partial ? `${tiles.fits} or more` : String(tiles.fits);
  const clashText = partial ? `${clashes.length} or more` : String(clashes.length);   // only the first 500 were read
  const regulated = preview?.regulated === true;
  const when = (iso) => new Date(iso).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit", timeZone: l.time_zone || "America/New_York" });
  // the toast says what the server moved and canceled, never the preview's counts; cancel is sent only from the
  // appointments step, where the clashes it cancels are on screen
  const moveItems = (cancel) => { if (preview) act(() => api.closeMove(l.id, to, cancel === true && cancelClashes, moveReason.trim(), clashIds(preview, cancel === true && cancelClashes)), (r) => closeMoveWords(r, toName, terms)); };
  // one save per team member: if one fails, the ones before it are already saved, so say so and read the team again
  async function saveMembers() {
    setBusy(true); setErr("");
    let saved = 0;
    try {
      for (const m of onlyHere) { const dest = moveTo[m.member_id] ?? others[0]?.id; await api.memberSet(m.member_id, dest === "all" ? [] : [dest], reason.trim()); saved++; }
      setReason(""); setSaid("Their locations are changed."); await locs.reload();
    } catch (e) {
      const why = errorWords(e.code, terms);
      setErr(saved ? `Saved for ${saved} of ${onlyHere.length} team members, then this stopped: ${why.replace(/ Nothing was changed\.$/, " The rest weren't saved.")} The list below shows what is saved now.` : why);
      if (saved) setMemTick((t) => t + 1);
    } finally { setBusy(false); }
  }
  const told = regulated ? `Each message to the ${terms.customers} is a draft a person approves before anything is sent.`
    : `The ${terms.customers} are told by text or email within the contact hours, only where they can be reached, with a way to reply STOP.`;

  let body = null;
  if (n === 1) body = <>
    <Notice tone="warning" icon="person">You're closing this for the business. Only the business's owner can ask for it. Say who asked, in the reason on the last step.</Notice>
    <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:xl:grid-cols-4">
      <StatCard label={`Future ${terms.appointments}`} value={tile(tiles.future, preview === null, !to)} note={tileNote} />
      <StatCard label="Numbers" value={nums.length} />
      <StatCard label="People only here" value={tile(tiles.peopleOnly, card === null)} note={card === null ? "Couldn't load" : undefined} />
      <StatCard label="Open callbacks" value={tile(tiles.callbacks, preview === null, !to)} note={tileNote} />
    </div>
    {l.is_main && open.length > 1 && <>
      <Pick label="Choose the new main location first">
        <select className={SELECT} value={newMain} onChange={(e) => setNewMain(e.target.value)}><option value="">Choose a location</option>
          {others.filter((o) => stateOf(o) === "live").map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}</select></Pick>
      {newMain && <><Reason value={reason} onChange={setReason} />
        <div><Button type="button" variant="outline" disabled={busy || !canManage || reason.trim().length < 3}
          onClick={() => act(() => api.makeMain(newMain, reason.trim()), `${others.find((o) => o.id === newMain)?.name} is now the main location.`, () => setReason(""))}>Make it main</Button></div></>}
    </>}
    {open.length === 1 && <Notice tone="danger" icon="block">A business always has one location. To stop the business, use Manage on the business.</Notice>}
  </>;
  const destSelect = (
    <Pick label="Move them to" note="Same time, same staff where they also work there. Only a live location of this business.">
      <select className={SELECT} value={to} disabled={busy} onChange={(e) => { setTarget(e.target.value); setCancelOn(null); }}>{liveOthers.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}</select>
    </Pick>
  );
  // after a change of destination the choice stays on screen while that destination's preview loads
  if (n === 2) body = preview === undefined ? <>{pv.value?.bookings?.length > 0 && destSelect}<Muted role="status">{pv.value ? `Checking what fits at ${toName}` : `Loading the ${terms.appointments}`}</Muted></>
    : preview === null ? (to ? <>{destSelect}<Notice tone="danger" alert action={<Button type="button" variant="outline" size="sm" disabled={busy} onClick={() => setPvTry((t) => t + 1)}>Try again</Button>}>The {terms.appointments} at {toName} couldn't load, so nothing can move yet. Nothing has changed.</Notice></>
      : <Notice tone="danger" alert>No other live location to move them to. Nothing has changed.</Notice>)
    : !bookings.length ? <Muted>No future {terms.appointments} at {word}. Nothing to move.</Muted> : <>
    <p className="tw:m-0 tw:text-sm">{tiles.future} future {terms.appointments} at {word}. Nothing is canceled without a choice here.</p>
    {destSelect}
    <Box title={`${fitsText} that fit at ${toName}`}><p className="tw:m-0">They move to {toName}. {told}</p></Box>
    {clashes.length > 0 && <Box title={`${clashText} that clash`} tag={<StatusBadge tone="warning">Can't move</StatusBadge>}>
      <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0">{clashes.map((c) => <li key={c.appointment_id}>{when(c.start_time)}: {clashWord(c.clash, toName)}.</li>)}</ul>
      <CheckRow checked={cancelClashes && !partial} onChange={setCancelClashes} disabled={busy || partial}>Cancel these {clashes.length} and tell the {terms.customers}</CheckRow>
      {partial && <Muted>More than 500 {terms.appointments} wait here, so not every clash could be shown. Move the ones that fit first, then come back to cancel the rest.</Muted>}
      {!(cancelClashes && !partial) && <Muted>Left as they are, they stay at {word}, and closing is refused until they're moved or canceled.</Muted>}</Box>}
    {partial && clashes.length === 0 && <Muted>Only the first 500 of the {terms.appointments} waiting here were checked. Any of the rest that clash stay at {word}, and closing is refused until they're moved or canceled. Move these first, then come back.</Muted>}
    {regulated && <Box title="Drafts for you to approve"><p className="tw:m-0">This industry is sensitive, so nothing is sent: each message becomes a draft. A person approves it, within the contact hours and only where the {terms.customers} can be reached.</p></Box>}
    <Reason value={moveReason} onChange={setMoveReason} placeholder="Who asked, and how" />
    <div><Button type="button" variant="outline" disabled={busy || !canManage || !preview || moveReason.trim().length < 3}
      onClick={() => moveItems(!partial)}>
      {cancelClashes && !partial && clashes.length ? `Move ${tiles.fits} and cancel ${clashes.length}` : partial ? `Move all that fit to ${toName}` : `Move ${tiles.fits} to ${toName}`}</Button></div>
  </>;
  if (n === 3) body = <>
    {held.length ? held.map((x) => (
      <Box key={x.id} title={formatPhone(x.e164)} tag={<StatusBadge tone="neutral">Held 30 days</StatusBadge>}>
        <p className="tw:m-0">The number is held for 30 days. Callers hear that {word} has closed and which location is open nearest.</p>
        <p className="tw:m-0">After 30 days the business owner chooses: keep it as an extra number, move it to another location or release it. That choice shows as a task on the Locations list.</p></Box>
    )) : <Muted>{word} has no active number to hold.</Muted>}
    <Muted>There's nothing to choose here today.</Muted>
  </>;
  if (n === 4) body = <>
    <Box title={!members ? "People" : `${onlyHere.length} ${onlyHere.length === 1 ? "person works" : "people work"} only at ${word}`}>
      {members === undefined && <Muted role="status">Loading team members</Muted>}
      {members === null && <p role="alert" className="tw:m-0 tw:text-[var(--zella-danger)]">Team members couldn't load. Nothing has changed.</p>}
      {members && onlyHere.length === 0 && <Muted>No one works only here.</Muted>}
      {onlyHere.map((m, i) => (
        <Pick key={m.member_id} label={`Team member ${i + 1}, ${m.role}`}>
          <select className={SELECT} value={moveTo[m.member_id] ?? others[0]?.id ?? ""} onChange={(e) => setMoveTo({ ...moveTo, [m.member_id]: e.target.value })}>
            {others.map((o) => <option key={o.id} value={o.id}>Works at {o.name}</option>)}<option value="all">Works at every location</option></select></Pick>
      ))}
      {onlyHere.length > 0 && <><Reason value={reason} onChange={setReason} />
        <div><Button type="button" variant="outline" disabled={busy || !canManage || reason.trim().length < 3}
          onClick={saveMembers}>Save where they work</Button></div></>}
    </Box>
    {card?.staff && Number(card.staff.staff_only_here) > 0 && <Box title={`${card.staff.staff_only_here} staff work only at ${word}`}>
      <Muted>Their {terms.appointments} move with step 2. Change where they work on another location's page: Change who works here.</Muted></Box>}
    <Box title={preview ? `${tiles.callbacks} open callback${tiles.callbacks === 1 ? "" : "s"}` : "Open callbacks"}>
      {preview === undefined && <Muted role="status">Loading</Muted>}
      {preview === null && <Muted>Couldn't load. Nothing has changed.{to && <> <Button type="button" variant="link" size="sm" className="tw:h-auto tw:px-0" disabled={busy} onClick={() => setPvTry((t) => t + 1)}>Try again</Button></>}</Muted>}
      {preview && tiles.callbacks === 0 && <Muted>None.</Muted>}
      {preview && tiles.callbacks > 0 && <>
        <p className="tw:m-0">They move to {toName} with the {terms.appointments} on step 2{bookings.length ? "" : ", or here"}.</p>
        {!bookings.length && <>{destSelect}<Reason value={moveReason} onChange={setMoveReason} />
          <div><Button type="button" variant="outline" disabled={busy || !canManage || moveReason.trim().length < 3} onClick={() => moveItems(false)}>Move them to {toName}</Button></div></>}
      </>}</Box>
  </>;
  if (n === 5) body = <>
    <What danger items={[["event_busy", `${word} stops taking ${terms.appointments} and moves to Closed locations.`],
      held.length > 0 && ["call", `${held.map((x) => formatPhone(x.e164)).join(", ")} held for 30 days, then the owner chooses.`],
      ["history", "History stays under Closed locations."], ["receipt_long", billing]]} />
    <BeforeAfter label={word} now={stateOf(l) === "paused" ? "Paused" : stateOf(l) === "setup" ? "Setting up" : "Live"} after="Closed" afterNote="History kept, read only" danger />
    <Reason value={reason} onChange={setReason} placeholder="Who asked, and how" bad={Boolean(err) && reason.trim().length < 3} />
    <TypedConfirm word={l.name} value={typed} onChange={setTyped} verb="close it" disabled={busy} />
  </>;

  return (
    <section className="owner-page zv zp-parts tw:flex tw:flex-col tw:gap-4">
      <div><Button type="button" variant="ghost" size="sm" className="tw:-ms-2 tw:text-muted-foreground" onClick={onBack}><Icon name="arrow_back" size="sm" />{word}</Button></div>
      <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-[220px_minmax(0,1fr)] tw:xl:grid-cols-[220px_minmax(0,1fr)_280px] tw:[&>*]:min-w-0">
        <Card className="tw:gap-2 tw:px-4 tw:py-4">
          <span className="tw:px-2 tw:text-xs tw:text-muted-foreground" aria-hidden="true">Close {word}</span>
          <ol className="tw:m-0 tw:flex tw:list-none tw:gap-1 tw:overflow-x-auto tw:p-0 tw:lg:flex-col" aria-label="Close steps">
            {steps.map((s, i) => (
              <li key={s} aria-current={i + 1 === n ? "step" : undefined}
                className={cn("tw:flex tw:shrink-0 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:px-2 tw:py-2 tw:text-sm tw:whitespace-nowrap", i + 1 === n ? "tw:bg-[var(--zella-subtle)] tw:font-semibold tw:text-foreground" : "tw:text-muted-foreground")}>
                <span className={cn("tw:flex tw:size-6 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:border tw:text-xs", i + 1 < n && "tw:border-primary tw:bg-primary tw:text-primary-foreground")} aria-hidden="true">{i + 1 < n ? "✓" : i + 1}</span>
                <span>{i + 1 < n && <span className="tw:sr-only">Done: </span>}{s}</span>
              </li>
            ))}
          </ol>
        </Card>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          {said && <Notice tone="success" action={<Button type="button" variant="ghost" size="sm" onClick={() => setSaid("")}>Dismiss</Button>}>{said}</Notice>}
          <Card className="tw:gap-4 tw:px-6" aria-labelledby="lc-close-h">
            <div><span className="tw:text-sm tw:text-muted-foreground">Step {n} of 5: {steps[n - 1]}</span>
              <h2 id="lc-close-h" className="tw:m-0 tw:text-xl tw:font-semibold">{steps[n - 1]}</h2></div>
            {body}
            {err && <p className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]" role="alert">{err}</p>}
            <div className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2 tw:border-t tw:pt-4">
              {n > 1 ? <Button type="button" variant="outline" onClick={() => { setErr(""); setN(n - 1); }} disabled={busy}>Back</Button>
                : <Button type="button" variant="outline" onClick={onBack} disabled={busy}>Cancel</Button>}
              {n < 5 ? <Button type="button" onClick={() => { setErr(""); setN(n + 1); }} disabled={busy || (n === 1 && blocked1)}
                aria-describedby={n === 1 && blocked1 ? "lc-close-why" : undefined}>Continue</Button>
                : <Button type="button" variant="destructive" onClick={closeIt} disabled={busy || !canManage}>{busy ? "Closing…" : `Close ${word}`}</Button>}
            </div>
            {n === 1 && blocked1 && <p id="lc-close-why" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{l.is_main ? "Make another location main first." : "A business always has one location."}</p>}
          </Card>
        </div>
        <Card className="tw:gap-3 tw:px-6 tw:lg:col-span-2 tw:xl:col-span-1" role="complementary" aria-label="What happens">
          <h2 className="tw:m-0 tw:text-base tw:font-semibold">What happens</h2>
          <What items={[["event_busy", `${word} stops taking ${terms.appointments} and moves to Closed locations.`],
            preview && bookings.length > 0 && ["swap_horiz", `${fitsText} ${terms.appointments} move to ${toName}${clashes.length ? `, ${clashText} ${cancelClashes ? "canceled" : "clash"}` : ""}`],
            preview && tiles.callbacks > 0 && ["phone_callback", `${tiles.callbacks} callback${tiles.callbacks === 1 ? "" : "s"} move${tiles.callbacks === 1 ? "s" : ""}`],
            held.length > 0 && ["call", held.length === 1 ? "Number held 30 days" : `${held.length} numbers held 30 days`], ["receipt_long", billing]]} />
          <Muted>{terms.customers[0].toUpperCase() + terms.customers.slice(1)} and their consent stay with the business.</Muted>
        </Card>
      </div>
    </section>
  );
}
