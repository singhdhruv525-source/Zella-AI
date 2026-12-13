// The Locations pop-ups on the shared pop-up system (ui/Popup, owner decision MA3; the approved side panel mock-up,
// Direction A): Add location as a wide panel with its 4 steps, a live preview, the slot bar, the receipt, the
// approvals and the sent state; Pause as a narrow panel; every other change as a ReasonConfirm. Only the look is the
// pop-up system's: every rule, count and refusal is still the database's (NN-6), put into words by locations.js.
import { useState } from "react";
import { Popup, FootNote, Saving } from "../ui/Popup";
import { ReasonConfirm } from "../ui/ConfirmPopup";
import { Alert, ApprovalSlot, Approvals, Box, Done, Field, IconRow, IconRows, Mini, Minis, Receipt, Slots, StepTitle, Tag, Timeline, TimelineItem, What } from "../ui/PopupParts";
import { Icon } from "../BusinessUI";
import { moneyText } from "../lib/money.js";
import { formatPhone } from "../lib/format.js";
import { api } from "./locationsApi";
import { addGate, addGuardText, addResultOf, addUnknownWords, errorWords, failTitle, hoursText, locConfirmError, locConfirmTitle, outcomeUnknown, pauseLines, planName, slotNote, weekdayIn, zoneAbbr, zoneDiffers, zoneMidnight, zoneWord } from "./locations.js";
import { screenZone } from "../lib/time";
import { Card } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";

const ZONES = ["America/New_York", "America/Chicago", "America/Denver", "America/Phoenix", "America/Los_Angeles", "America/Anchorage", "Pacific/Honolulu"];
const price = (al) => moneyText(al?.extra_price_cents, al?.currency ?? "USD").replace(/\.00$/, "");

// A change with a reason (the server requires it and audits it): ReasonConfirm, with the server's refusal in words.
// onUnknown: called when the reply was lost, so the screen reads again instead of showing what may no longer be true.
export function LocConfirm({ title, icon = "task_alt", lines = [], button, danger = false, ready = true, onRun, onDone, onClose, onUnknown, terms, children = null }) {
  return (
    <ReasonConfirm title={title} icon={icon} tint={danger ? "danger" : "biz"} danger={danger} confirmLabel={button} ready={ready} onClose={onClose} errorTitle={locConfirmTitle}
      what={lines.length ? lines.map((t) => (Array.isArray(t) ? t : ["info", t])) : null}
      onConfirm={async (reason) => {
        let result;
        try { result = await onRun(reason); } catch (e) { if (outcomeUnknown(e?.code)) onUnknown?.(); throw locConfirmError(e, terms); }   // a lost reply: Not confirmed
        onDone(result);
      }}>
      {children}
    </ReasonConfirm>
  );
}

const bizEyebrow = (b, al) => <><span>{b.name}</span>{al?.tier && <span className="zp-chip">{planName(al.tier)}</span>}{b.city && <span>{b.city}</span>}</>;

// Pause (LO4, AA18): a narrow panel with what happens, until when, and the reason
export function PausePopup({ l, b, al, terms, onClose, onDone, onUnknown }) {
  const [until, setUntil] = useState("open");
  const [date, setDate] = useState("");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState("");
  const [errCode, setErrCode] = useState("");   // a lost reply is titled Not confirmed, never Not paused
  const lines = pauseLines(l.name, terms, al, l.is_extra);
  async function run() {
    if (reason.trim().length < 3) { setErr("Add a reason. Nothing was changed."); return; }
    if (until === "date" && !zoneMidnight(date, l.time_zone)) { setErr("Choose the date it resumes. Nothing was changed."); return; }
    setBusy(true); setErr("");
    try {
      // the chosen date's midnight in the location's own zone, sent with its offset (never read in the server's zone)
      const r = await api.pause(l.id, until === "date" ? zoneMidnight(date, l.time_zone) : null, reason.trim());
      onDone(`${l.name} paused. Callers hear it's closed for now and can leave a message.${Number.isFinite(r?.future_bookings) ? ` ${r.future_bookings} future ${terms.appointments} stay.` : ""}`);
    } catch (e) { if (outcomeUnknown(e.code)) onUnknown?.(); setErrCode(e.code ?? ""); setErr(errorWords(e.code, terms)); setBusy(false); }
  }
  return (
    <Popup size="narrow" tint="biz" icon="storefront" eyebrow={bizEyebrow(b, al)} title={`Pause ${l.name}`} sub={<Tag tone="on">Live now</Tag>}
      busy={busy} dirty={Boolean(reason.trim() || date)} onClose={onClose}
      footer={<>
        <button type="button" className="zp-btn ghost" data-safe onClick={onClose} disabled={busy}>Cancel</button>
        <span className="zp-sp" />
        {err && <FootNote bad>{err.replace(/ Nothing was changed\.$/, "")}</FootNote>}
        <button type="button" className="zp-btn" onClick={run} disabled={busy}>{busy ? <Saving>Pausing</Saving> : `Pause ${l.name}`}</button>
      </>}>
      <div className="zp-fg">
        <What items={[["call", lines.yes[0]], ["event", lines.yes[1]], ["event_busy", lines.no[0]], ["store", lines.counts]]} />
        <fieldset className="tw:m-0 tw:grid tw:min-w-0 tw:gap-2.5 tw:border-0 tw:p-0"><legend className="zp-h3">Until when?</legend>
          <div className="zp-opts">
            <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="pause" /></span><b>Until someone resumes it</b>
              <input type="radio" name="until" checked={until === "open"} onChange={() => setUntil("open")} /></label>
            <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="event" /></span><b>Resume on a date</b>
              <input type="radio" name="until" checked={until === "date"} onChange={() => setUntil("date")} /></label>
          </div></fieldset>
        {until === "date" && <Field label="Resume on" icon="event"><input type="date" value={date} onChange={(e) => setDate(e.target.value)} /></Field>}
        <Field label="Reason" icon="chat" hint="Kept in the audit log. At least 3 characters." error={err && reason.trim().length < 3 ? "Add a reason. Nothing was changed." : null}>
          <textarea rows={2} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Who asked, and why" />
        </Field>
        {err && reason.trim().length >= 3 && <Alert tone="d" title={failTitle(errCode, "Not paused")}>{err}</Alert>}
      </div>
    </Popup>
  );
}

const STEPS = [{ label: "Name and place", icon: "location_on" }, { label: "Settings", icon: "tune" }, { label: "Number", icon: "call" }, { label: "Review and cost", icon: "receipt_long" }];
const TITLES = [["Name and place", "Where callers will find it."], ["Settings", "Start from the business or a location."], ["Number", "How callers will reach it."], ["Review and cost", "Check it, then send it."]];

// Add a location (LO1, LO2, LO5, AA1, AA3; Direction A): the steps on the left, the card it will become and how a
// call will sound on the right, as you type. The cost and whether it is included or paid are the server's allowance;
// the add itself is zella_location_add_with_number, which decides included, paid request or refused.
// check and setCheck: the gate after an unknown outcome (addGate), held by the page (useLocations) so closing and
// opening this panel again never makes Add available before the list was checked
export function AddLocationPopup({ businessId, b, al, main, open, reads, terms, onClose, onDone, check = null, setCheck = () => {} }) {
  const mainTz = main?.time_zone ?? b.timezone ?? "America/New_York";
  const [i, setI] = useState(0);
  const [f, setF] = useState({ name: "", line1: "", city: "", state: "", postal: "", zone: mainTz, copy: "", num: "new", fwd: "", reason: "" });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState({ text: "", field: "" });
  const [sent, setSent] = useState(null);
  const set = (k) => (e) => setF((x) => ({ ...x, [k]: e.target.value }));
  const paid = al?.next === "paid";
  const plan = planName(al?.tier);
  const name = f.name.trim(), Nm = name || "New location";
  const can1 = name && f.line1.trim() && f.city.trim();
  const can3 = f.num === "new" || f.fwd.trim();
  const dirty = !sent && Boolean(f.name || f.line1 || f.city || f.reason || f.fwd);
  const copyFrom = open.filter((l) => !l.is_main && (l.changed_settings ?? []).length);
  const source = open.find((l) => l.id === f.copy) ?? main;
  // only the chosen source's own settings: never another location's in their place (UX-1)
  const srcRead = reads?.[source?.id];
  const srcSettings = srcRead?.settings?.settings ?? null;
  const srcState = srcSettings ? "ready" : srcRead && (srcRead.settingsError || srcRead.settings) ? "unavailable" : "loading";
  // "The business's settings" is read through Main, whose values are the business's only where Main hasn't changed
  // them: a setting Main changed is Main's own, so the business's can't be shown here (never Main's in its place)
  const srcItem = (k) => srcSettings?.find((s) => s.key === k);
  const mainOwn = (k) => !f.copy && srcItem(k)?.state === "changed_here";
  const srcValue = (k) => (mainOwn(k) ? undefined : srcItem(k)?.value);
  const differs = zoneDiffers(f.zone, mainTz);
  const abbr = differs ? zoneAbbr(f.zone) : "";
  const todayText = Array.isArray(srcValue("hours")) ? hoursText(srcValue("hours"), weekdayIn(f.zone)) : "";
  const address = { line1: f.line1.trim(), city: f.city.trim() || undefined, state: f.state.trim() || undefined, postal_code: f.postal.trim() || undefined, country: "US" };

  // after an unknown outcome: the list is read again, and Add waits until that read is checked (addGate)
  const gate = addGate(check);
  async function recheck() {
    setCheck("checking");
    const ok = (await onDone()) === true;
    setCheck(ok ? "ok" : "failed");
    setErr({ text: addUnknownWords(ok), field: "", unknown: true });
  }
  async function submit() {
    if (!gate.canAdd) return;
    if (f.reason.trim().length < 3) { setErr({ text: "Add what the business asked for. Nothing was sent.", field: "reason" }); return; }
    setBusy(true); setErr({ text: "", field: "" });
    try {
      const r = await api.addWithNumber(businessId, name, f.zone, address, f.copy || null, f.num, f.num === "forward" ? f.fwd.trim() : null, f.reason.trim());
      const out = addResultOf(r);
      // an answer that is neither added nor requested: the outcome isn't known, so read the list again (addGate)
      if (!out.ok) { await recheck(); return; }
      onDone();
      setSent({ requested: out.requested, number: out.number, at: new Date() });
    } catch (e) {
      if (outcomeUnknown(e.code)) { await recheck(); return; }
      const t = errorWords(e.code, terms);
      setErr({ text: t, field: e.code === "LOCATION_NAME_TAKEN" || e.code === "NAME_REQUIRED" ? "name" : "" });
    } finally { setBusy(false); }
  }

  const go = (n) => { if (busy || sent) return; if (n > 0 && !can1) return; if (n > 2 && !can3) return; setErr({ text: "", field: "" }); setI(n); };
  let why = `Step ${i + 1} of 4`, bad = false, primary;
  if (sent) primary = <button type="button" className="zp-btn" onClick={onClose}>Back to locations</button>;
  else if (i < 3) {
    const off = (i === 0 && !can1) || (i === 2 && !can3);
    if (i === 0 && !can1) why = "Add a name, street and city to continue.";
    if (i === 2 && !can3) why = "Add the number it forwards to continue.";
    primary = <button type="button" className="zp-btn" aria-disabled={off || undefined} onClick={() => !off && go(i + 1)}>Continue</button>;
  } else {
    if (busy) why = paid ? "Sending. Keep this panel open." : "Adding. Keep this panel open.";
    else if (check === "checking") why = gate.note;
    else if (err.text) { why = err.field === "reason" ? "Add what the business asked for." : `${err.unknown ? "Not confirmed" : "Not sent"}. See the note above.`; bad = true; }
    primary = gate.retry ? <button type="button" className="zp-btn" onClick={recheck} disabled={busy}>Try again</button>
      : <button type="button" className="zp-btn" onClick={submit} disabled={busy || !gate.canAdd}>{busy ? <Saving>{paid ? "Sending" : "Adding"}</Saving> : paid ? "Send for approval" : "Add location"}</button>;
  }

  const preview = (
    <>
      <div className="zp-cap"><Icon name="view_agenda" />On the Locations list</div>
      <Card className="tw:gap-0 tw:overflow-hidden tw:border-dashed tw:py-0" aria-label={`Preview of ${Nm}`} role="group">
        <div className="tw:flex tw:flex-col tw:gap-1.5 tw:bg-[var(--zella-warning-bg)] tw:px-4 tw:py-3">
          <div className="tw:flex tw:flex-wrap tw:justify-between tw:gap-1.5">
            {sent?.requested ? <StatusBadge tone="warning">Sent for approval</StatusBadge> : <StatusBadge tone="neutral">{sent ? "Setting up" : "Preview, not added yet"}</StatusBadge>}
            {f.city.trim() && <StatusBadge tone="neutral">{zoneWord(f.zone)}</StatusBadge>}
          </div>
          {name ? <div className="tw:text-xl tw:font-semibold tw:break-words">{name}</div> : <div className="tw:text-sm tw:text-muted-foreground">Its name shows up here as you type</div>}
          {i >= 2 && <div className="tw:text-sm">{f.num === "new" ? "New Zella Voice number" : `Forwards ${formatPhone(f.fwd.trim()) || "its own number"}`}</div>}
        </div>
        <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-3 tw:gap-y-2 tw:px-4 tw:py-3 tw:text-sm">
          {f.line1.trim() && f.city.trim() && <><dt className="tw:text-muted-foreground">Address</dt><dd className="tw:m-0">{f.line1.trim()}, {f.city.trim()}</dd></>}
          <dt className="tw:text-muted-foreground">Today</dt><dd className="tw:m-0">{todayText ? (todayText === "Closed" ? "Closed today" : `${todayText}${abbr ? ` ${abbr}` : ""}`) : srcState === "loading" ? "Loading" : srcState === "unavailable" ? "Couldn't load the hours" : mainOwn("hours") ? "The business's hours, not shown here" : "The business's hours"}</dd>
          <dt className="tw:text-muted-foreground">Go live</dt><dd className="tw:m-0"><span className="tw:mb-1 tw:flex tw:gap-0.5" aria-hidden="true">{Array.from({ length: 10 }, (_, k) => <i key={k} className={cn("tw:h-1.5 tw:flex-1 tw:rounded-full", k === 0 ? "tw:bg-[var(--zella-danger)]" : "tw:bg-border")} />)}</span>0 of 10 done, next: number</dd>
        </dl>
      </Card>
      <div className="zp-cap"><Icon name="graphic_eq" />How a call will sound</div>
      {!name ? <p className="tw:m-0 tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-subtle)] tw:px-3 tw:py-2 tw:text-sm tw:break-words tw:text-muted-foreground">Add a name and you'll see how the receptionist answers.</p>
        : srcState === "loading" ? <p className="zp-muted" role="status">Loading the greeting</p>
        : srcState === "unavailable" ? <p className="zp-muted">{source?.name ? `${source.name}'s` : "The"} greeting couldn't load, so it can't be shown here.</p>
        : mainOwn("greeting") ? <p className="zp-muted">It uses the business's greeting. {main?.name ?? "Main"} has its own, so the business's can't be shown here.</p>
        : srcValue("greeting") ? <><p className="tw:m-0 tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-subtle)] tw:px-3 tw:py-2 tw:text-sm tw:break-words">"{srcValue("greeting")}"</p><p className="zp-muted">{f.copy ? `${source.name}'s greeting, copied.` : "The business's greeting, the same until it's changed here."}</p></>
          : <p className="zp-muted">The business has no greeting yet.</p>}
    </>
  );

  let body;
  if (sent) {
    body = sent.requested ? (
      <Done title="Sent to the two Zella Voice owners for approval">
        <Tag tone="w">Sent for approval</Tag>
        <p className="zp-p">One approval is enough. Nothing is added or charged until then, and payments are off.</p>
        <Box title="What happens next"><Timeline label="What happens next">
          <TimelineItem state="done" title="Sent for approval" note={sent.at.toLocaleTimeString("en-US", { timeZone: screenZone(), hour: "numeric", minute: "2-digit" })} tag={<Tag tone="ok">Done</Tag>} />
          <TimelineItem state="now" icon="person" title="Either Zella Voice owner decides" note="It shows on the Locations list" tag={<Tag tone="c">Waiting</Tag>} />
          <TimelineItem icon="store" title={`${Nm} is added as setting up`} note="Then its number is chosen and its go live checks start" />
        </Timeline></Box>
      </Done>
    ) : (
      <Done title={`${Nm} added`}>
        <Tag tone="w">Setting up</Tag>
        <p className="zp-p">It isn't taking calls yet: its go live checks are to do.{sent.number?.status === "waiting_for_order" ? " Its new number is waiting to be ordered." : sent.number?.status === "forward_unverified" ? " Its own number is recorded; a setup test call verifies forwarding." : ""}</p>
      </Done>
    );
  } else if (i === 0) body = (
    <div className="zp-fg">
      <Field label="Location name" icon="store" hint="The name callers and the team will know it by. Try the street or the neighborhood." error={err.field === "name" ? err.text : null}>
        <input value={f.name} onChange={set("name")} maxLength={80} autoComplete="off" placeholder="Like Riverside or Downtown" />
      </Field>
      <Field label="Street address" icon="location_on"><input value={f.line1} onChange={set("line1")} maxLength={200} autoComplete="off" placeholder="Street and number" /></Field>
      <div className="tw:grid tw:gap-3 tw:sm:grid-cols-[2fr_1fr_1fr]">
        <Field label="City"><input value={f.city} onChange={set("city")} maxLength={200} /></Field>
        <Field label="State"><input value={f.state} onChange={set("state")} maxLength={40} /></Field>
        <Field label="ZIP code"><input value={f.postal} onChange={set("postal")} maxLength={20} inputMode="numeric" /></Field>
      </div>
      <Field label="Time zone" icon="public" hint={differs ? "Different from Main. Admin screens show its times with their zone." : "Same as Main, so times line up across the business."}>
        <select value={f.zone} onChange={set("zone")}>{[...new Set([mainTz, ...ZONES])].map((z) => <option key={z} value={z}>{zoneWord(z)} ({z.split("/").pop().replace(/_/g, " ")})</option>)}</select>
      </Field>
    </div>
  );
  else if (i === 1) body = (
    <fieldset className="tw:m-0 tw:grid tw:min-w-0 tw:gap-2.5 tw:border-0 tw:p-0"><legend className="zp-h3">Where should its settings start?</legend>
      <div className="zp-opts">
        <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="store" /></span><b>The business's settings</b>
          <input type="radio" name="copy" checked={!f.copy} onChange={() => setF((x) => ({ ...x, copy: "" }))} />
          <small>A good start for most new locations. Hours, closed days, greeting, transfers and services stay the business's until changed at {Nm}.</small></label>
        {copyFrom.map((l) => (
          <label key={l.id} className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="content_copy" /></span><b>What was changed at {l.name}</b>
            <input type="radio" name="copy" checked={f.copy === l.id} onChange={() => setF((x) => ({ ...x, copy: l.id }))} />
            <small>Copies {l.changed_settings.filter((k) => k !== "knowledge").map((k) => k.replace("_", " ")).join(", ")}. Location knowledge is never copied.</small></label>
        ))}
      </div>
      <p className="zp-muted">Staff choose where they work on the location's page. {terms.customers[0].toUpperCase() + terms.customers.slice(1)}, consent, templates and automations are shared by every location.</p>
    </fieldset>
  );
  else if (i === 2) body = (
    <div className="zp-fg">
      <Alert tone="n" icon="call" title="Every location answers on its own number">Its number is included with the location.</Alert>
      <fieldset className="tw:m-0 tw:grid tw:min-w-0 tw:gap-2.5 tw:border-0 tw:p-0"><legend className="zp-h3">How {Nm} gets its number</legend>
        <div className="zp-opts">
          <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="bolt" /></span><b>A new Zella Voice number</b>
            <input type="radio" name="num" checked={f.num === "new"} onChange={() => setF((x) => ({ ...x, num: "new" }))} />
            <small>It becomes a number order: a platform admin who manages numbers orders it, and a Zella Voice owner approves it.</small></label>
          <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="call" /></span><b>Its own number, forwarded</b>
            <input type="radio" name="num" checked={f.num === "forward"} onChange={() => setF((x) => ({ ...x, num: "forward" }))} />
            <small>A setup test call checks the forwarding before it goes live.</small></label>
        </div></fieldset>
      {f.num === "forward" && <Field label="Its number" icon="call" hint="A US number."><input inputMode="tel" placeholder="(555) 555 0190" value={f.fwd} onChange={set("fwd")} /></Field>}
    </div>
  );
  else {
    const used = Number(al?.used) || 0, inc = Number(al?.included) || 0;
    body = (
      <div className="zp-fg">
        {err.text && err.field !== "reason" && <Alert tone="d" title={err.unknown ? "Not confirmed" : "Not sent"}>{err.text}{err.field === "name" ? " Change the name on step 1." : ""}</Alert>}
        <div><Minis>
          <Mini tint="biz" label="Name" value={Nm} />
          <Mini tint="biz" label="Address" value={`${f.line1.trim() || "Not entered"}${f.city.trim() ? `, ${f.city.trim()}` : ""}`} />
          <Mini label="Settings" value={f.copy ? `Copied from ${source?.name}` : "The business's"} />
          <Mini label="Number" value={f.num === "new" ? "New Zella Voice number" : formatPhone(f.fwd.trim()) || "Its own, forwarded"} />
        </Minis></div>
        <Slots label={`${plan} includes ${inc} locations, ${used} used. ${Nm} ${paid ? "is a paid extra location" : "is included"}.`}
          items={[...open.map((l) => ({ name: l.name, note: slotNote(l, price(al)) })),
            ...Array.from({ length: Math.max(0, inc - used - 1) }, () => ({ name: "Free", note: "Included", icon: "add" })),
            { name: Nm, note: paid ? `Paid, ${price(al)} a month` : "Included", icon: "location_on", paid }]} />
        <div className="tw:grid tw:items-start tw:gap-3">
          {paid ? (
            <Receipt label="Cost" head="Extra location" big={price(al)} unit="a month" chip={<span className="zp-chip">{plan}</span>} stamp="Nothing is charged yet: payments are off."
              lines={[{ icon: "store", label: `${plan} includes ${inc} locations`, value: "All used" }, { icon: "location_on", label: `${Nm}, 1 extra location`, value: `${price(al)} a month` },
                { icon: "call", label: "Its phone number", value: "Included" },
                { icon: "calendar_month", label: "Charged by the day", value: "From go live", note: "From the day it goes live. If it closes, the charge stops at the end of that billing period.", total: true }]} />
          ) : (
            <Receipt label="Cost" head="Included location" big="No extra cost" chip={<span className="zp-chip">{plan}</span>}
              lines={[{ icon: "store", label: `${plan} includes ${inc} locations`, value: `${used} used` }, { icon: "call", label: "Its phone number", value: "Included" }]} />
          )}
          {paid ? (
            <Box title="How it gets approved">
              <Approvals><ApprovalSlot name="Either Zella Voice owner" note="Approves paid locations" /></Approvals>
              <Timeline label="How it gets approved">
                <TimelineItem state="now" icon="send" title="You send it for approval" note="With what the business asked for" tag={<Tag tone="c">Now</Tag>} />
                <TimelineItem icon="person" title="Either Zella Voice owner approves" note="Nothing is added or charged before this" />
                <TimelineItem icon="store" title={`${Nm} is added as setting up`} note="Go live checks start, number first" />
              </Timeline>
            </Box>
          ) : (
            <Box title="What happens"><IconRows>
              <IconRow icon="store" label="Added as" value="Setting up" />
              <IconRow icon="checklist" label="Then" value="Its go live checks, number first" />
            </IconRows></Box>
          )}
        </div>
        <Field label="What the business asked for" icon="chat" hint="Kept in the business's history. At least 3 characters." error={err.field === "reason" ? err.text : null}>
          <textarea rows={2} maxLength={300} value={f.reason} onChange={set("reason")} placeholder="Who asked, and how" disabled={busy} />
        </Field>
      </div>
    );
  }

  return (
    <Popup size="wide" tint="biz" icon="storefront" eyebrow={bizEyebrow(b, al)} title="Add a location" steps={sent ? null : STEPS} step={i} onStep={go}
      preview={preview} busy={busy} dirty={dirty} onClose={onClose} guard={{ title: "Leave without adding?", text: addGuardText(check !== null),
        rows: <IconRows><IconRow icon="store" label="Location" value={Nm} /><IconRow icon="location_on" label="Address" value={f.line1.trim() || "Not entered yet"} /></IconRows> }}
      footer={<>
        {i > 0 && !sent ? <button type="button" className="zp-btn ghost" onClick={() => go(i - 1)} disabled={busy}>Back</button> : <span />}
        <FootNote bad={bad}>{sent ? "You can close this panel now." : why}</FootNote>
        {primary}
      </>}>
      {!sent && <StepTitle icon={STEPS[i].icon} title={TITLES[i][0]} sub={TITLES[i][1]} />}
      {body}
    </Popup>
  );
}
