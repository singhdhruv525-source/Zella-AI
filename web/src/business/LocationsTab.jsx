// The business page's Locations section (approved mock-up MA2, owner decisions LO1 to LO15, AA3, AA6, AA10, AA11):
// the list of a business's locations sorted by what needs action first, one location's page, Add location, Pause and
// the small dialogs from Manage. Every number and state comes from the database functions in locationsApi.js; the
// screens never decide (NN-6, ARC-2). What the server doesn't send yet shows as "Not available yet", never 0 (UX-1).
// Words: locations.js (pure, tested in web/tests/locations.test.mjs).
import { Children, useEffect, useMemo, useRef, useState } from "react";
import { callOwnerFunction } from "../wizard/api";
import { Icon } from "../BusinessUI";
import { formatPhone } from "../lib/format.js";
import { moneyText } from "../lib/money.js";
import { AddLocationPopup, LocConfirm, PausePopup } from "./LocationPopups";
import { Alert, Field } from "../ui/PopupParts";
import { api, useLocationReads } from "./locationsApi";
import {
  STATE_WORD, STATE_TONE, stateOf, sortForAction, allowanceView, slotsOf, addMode, zoneWord, zoneAbbr, zoneDiffers, settingChip,
  goLiveView, nextStepView, textingWord, weekRows, weekdayIn, readErrorWords, termsOf, cardRows, holdLine, historyCursor, numberRoute, requestsNotice,
  sortCards, waitingView, openNowView, openNowTotal, metricGap, staffView, callsView, numberModeWord, numberNext, historyRow,
  holdTarget,
} from "./locations.js";
import { screenZone } from "../lib/time";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";
import { BodyState, EmptyBlock, Facts, Notice, RowMenu, Section, StatCard, Timeline } from "./kit";
import { wentLive } from "./sectionKit.js";

const addressText = (a) => (a ? [a.line1, a.line2, a.city, [a.state, a.postal_code].filter(Boolean).join(" ")].filter(Boolean).join(", ") : "");
// the pause ends at midnight in the location's own zone (PausePopup, zoneMidnight), so its day is read there
const zoneDay = (iso, zone) => {
  const opts = { month: "short", day: "numeric" };
  try { return new Date(iso).toLocaleDateString("en-US", { ...opts, timeZone: zone || screenZone() }); }
  catch { return new Date(iso).toLocaleDateString("en-US", { ...opts, timeZone: screenZone() }); }
};
const timeAt = (ms) => new Date(ms).toLocaleTimeString("en-US", { timeZone: screenZone(), hour: "numeric", minute: "2-digit" });

export function StateTag({ state }) {
  return <StatusBadge tone={STATE_TONE[state] ?? "neutral"}>{STATE_WORD[state] ?? STATE_WORD.unknown}</StatusBadge>;
}

// the go live steps as a small bar (each step's word is in the cell's text and on the location's page, UX-14)
const STEP_BAR = { done: "tw:bg-primary", next: "tw:bg-[var(--zella-danger)]", warn: "tw:bg-[var(--zella-warning)]", blocked: "tw:bg-[var(--zella-warning)]" };
function GoBar({ steps }) {
  return <span className="tw:mb-1 tw:flex tw:gap-0.5" aria-hidden="true">{steps.map((s) => <i key={s.key} className={cn("tw:h-1.5 tw:min-w-2 tw:flex-1 tw:rounded-full", STEP_BAR[s.tone] ?? "tw:bg-border")} />)}</span>;
}

// the number's words: how it was chosen (the go-live number step's detail), else whether it is active
const numberWords = (num, goLive) => {
  const mode = numberModeWord(goLive?.steps?.find((s) => s.step === "number")?.detail);
  return mode || (num ? (num.status === "active" ? "Number active" : "Number not active yet") : "");
};

// a plain click opens the location in the page; a click with a modifier key, a middle click or the browser's own link
// actions (copy, open in a new tab) use its real address
// numbers come oldest first and include paused ones; the one a location answers on is its active number (CodeAnt on #816)
const shownNumber = (l) => l.numbers?.find((n) => n?.status === "active") ?? l.numbers?.[0];

const plainClick = (e) => e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey;

// one row's cell from the location's card read (locations.js cardRows): its words, or "Couldn't load" (UX-1)
function RowCell({ row, loading }) {
  if (loading) return <span className="tw:text-muted-foreground">Loading…</span>;
  if (!row) return <span className="tw:text-muted-foreground">Not available</span>;   // the server didn't send it (DESIGN_SYSTEM, Writing)
  return (
    <span className={cn("tw:block tw:min-w-36 tw:whitespace-normal", row.tone === "error" && "tw:font-medium tw:text-[var(--zella-danger)]", row.tone === "hot" && "tw:font-medium tw:text-[var(--zella-danger)]")}>
      {row.bar && <GoBar steps={row.bar} />}{row.text}{row.small && <span className="tw:block tw:text-xs tw:text-muted-foreground">{row.small}</span>}
    </span>
  );
}

function LocationRow({ businessId, l, read, mainTz, several, onOpen }) {
  const st = stateOf(l);
  // a card read that came back empty is a failed read too: its rows say "Couldn't load", never left out (UX-1)
  const rows = read ? cardRows({ loc: l, goLive: read.goLive, goLiveError: Boolean(read.goLiveError), card: read.card, cardError: Boolean(read.cardError || !read.card), mainTz }) : [];
  const by = Object.fromEntries(rows.map((r) => [r.label, r]));
  const num = shownNumber(l);
  const mode = numberWords(num, read?.goLive);
  const href = `/businesses/${businessId}/locations/${l.id}`;
  return (
    <TableRow className="tw:cursor-pointer" onClick={(e) => { if (e.target.closest("a")) return; onOpen(l.id); }}>
      <TableCell className="tw:ps-6 tw:py-3 tw:whitespace-normal">
        <a className="tw:font-medium tw:text-foreground tw:underline-offset-4 tw:hover:underline tw:rounded-sm tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring" href={href}
          onClick={(e) => { if (!plainClick(e)) return; e.preventDefault(); onOpen(l.id); }}>{l.name}</a>
        <span className="tw:mt-1 tw:flex tw:flex-wrap tw:gap-1">
          {several && l.is_main && <StatusBadge tone="neutral">Main</StatusBadge>}
          {zoneDiffers(l.time_zone, mainTz) && <StatusBadge tone="neutral">{zoneWord(l.time_zone)}</StatusBadge>}
        </span>
        {/* on a phone the number folds under the name (UX-21) */}
        <span className="tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">{num ? formatPhone(num.e164) : mode || "No number yet"}</span>
      </TableCell>
      <TableCell><StateTag state={st} /></TableCell>
      <TableCell className="tw:hidden tw:md:table-cell">
        {num ? <><span className="tw:block tw:tabular-nums">{formatPhone(num.e164)}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{mode}</span></> : <span className="tw:text-muted-foreground">{mode || "No number yet"}</span>}
      </TableCell>
      <TableCell className="tw:hidden tw:lg:table-cell"><RowCell row={by.Today} loading={!read} /></TableCell>
      <TableCell className="tw:hidden tw:lg:table-cell"><RowCell row={by.Staff} loading={!read} /></TableCell>
      <TableCell className="tw:hidden tw:xl:table-cell">
        <RowCell row={by["Go live"]} loading={!read} />
        {by.Texting && <span className="tw:block tw:text-sm tw:text-muted-foreground">Texting: {by.Texting.text}</span>}
      </TableCell>
      <TableCell className="tw:hidden tw:xl:table-cell"><RowCell row={by.Waiting} loading={!read} /></TableCell>
      <TableCell className="tw:pe-6"><Icon name="chevron_right" size="sm" className="tw:text-muted-foreground" /></TableCell>
    </TableRow>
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
  const openNow = openNowTotal(Object.values(cardsById));
  const waits = Object.values(cardsById).map((c) => waitingView(c.waiting)).filter(Boolean);
  // a location whose count the server didn't send leaves the total unknown, never a short sum (UX-1)
  const waitsKnown = Object.values(cardsById).every((c) => waitingView(c.waiting));
  const waitTotal = waits.reduce((n, w) => n + w.total, 0), overdue = waits.reduce((n, w) => n + w.overdue, 0);
  const backfill = waits.find((w) => w.backfill)?.backfill ?? "";
  const pending = (locs.requests?.items ?? []).filter((r) => r.status === "requested");
  const due = (locs.holds?.items ?? []).filter((h) => h.status === "decision_due");
  // before live the header's Continue setup is the one primary action (UX-7); after live, Add location is
  const afterLive = wentLive(b);

  const addButton = (add.mode === "included" || add.mode === "paid") && <Button type="button" size="sm" variant={afterLive ? "default" : "outline"} onClick={() => setAdding(true)}><Icon name="add" size="sm" />Add location</Button>;
  const description = locs.list
    ? `${open.length} location${open.length === 1 ? "" : "s"}, ${live} live.${av ? ` ${av.plan} includes ${al.included}.` : ""} Sorted by what needs action first.`
    : "The business's locations, sorted by what needs action first.";
  const why = add.text && (
    <p className="tw:m-0 tw:border-t tw:px-6 tw:py-3 tw:text-sm tw:text-muted-foreground">{add.text}{add.mode === "limit" && <> <a className="tw:font-medium tw:text-foreground tw:underline tw:underline-offset-4" href={`/businesses/${businessId}/billing`}>Open Billing</a></>}</p>
  );
  const tiles = (cells) => <div className="tw:grid tw:grid-cols-2 tw:gap-4 tw:xl:grid-cols-4">{cells}</div>;

  if (locs.status === "loading") {
    return (
      <div className="tw:flex tw:flex-col tw:gap-4" aria-busy="true">
        {tiles(["Locations", "Live", "Open now", "Waiting"].map((t) => <StatCard key={t} label={t} value="…" note="Loading" />))}
        <Section flush title="Locations" description={description}><BodyState state="loading" rows={3} /></Section>
      </div>
    );
  }
  if (locs.status === "error") {
    return (
      <div className="tw:flex tw:flex-col tw:gap-4">
        {tiles(["Locations", "Live", "Open now", "Waiting"].map((t) => <StatCard key={t} label={t} value="Not available" note="Couldn't load" />))}
        <Section flush title="Locations" description={description}>
          <BodyState state="error" title="Locations couldn't load" detail="Nothing has changed." onRetry={locs.reload} />
        </Section>
      </div>
    );
  }

  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {notice && <Notice tone="success" action={<Button type="button" variant="ghost" size="sm" onClick={() => setNotice("")}>Dismiss</Button>}>{notice}</Notice>}
      {canManage && requestsNotice(locs.requests) && (
        <Notice tone="warning" icon="warning" action={<Button type="button" variant="outline" size="sm" onClick={locs.reload}>Try again</Button>}>{requestsNotice(locs.requests)}</Notice>
      )}
      {locs.status === "stale" && (
        <Notice tone="warning" icon="history" action={<Button type="button" variant="outline" size="sm" onClick={locs.reload}>Try again</Button>}>
          Couldn't refresh at {timeAt(locs.failedAt)}. Showing what loaded at {timeAt(locs.at)}.
        </Notice>
      )}
      {tiles(<>
        <StatCard label="Locations" value={av?.value ?? "Not available"} note={av?.note ?? "Couldn't load"} />
        <StatCard label="Live" value={live} note={[setup ? `${setup} setting up` : "", paused ? `${paused} paused` : ""].filter(Boolean).join(", ") || "All live"} />
        {!allRead ? <StatCard label="Open now" value="…" note="Loading" /> : cardFailed || openNow === null ? <StatCard label="Open now" value="Not available" note={cardFailed ? "Couldn't load" : "Not sent for every location"} />
          : <StatCard label="Open now" value={openNow} note="Each on its own clock" />}
        {!allRead ? <StatCard label="Waiting" value="…" note="Loading" /> : cardFailed || !waitsKnown ? <StatCard label="Waiting" value="Not available" note={cardFailed ? "Couldn't load" : "Not sent for every location"} />
          : <StatCard label="Waiting" value={waitTotal} tone={overdue > 0 ? "danger" : undefined} note={overdue ? `${overdue} overdue` : "Callbacks due and calls needing a person"}>
            {backfill && <span className="tw:text-xs tw:text-muted-foreground">{backfill}</span>}
          </StatCard>}
      </>)}
      {av && (
        <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-4 tw:text-sm">
          <b>{av.plan}</b>
          <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-1" aria-hidden="true">
            {slots.slots.map((s, i) => <i key={i} className={cn("tw:size-3 tw:rounded-sm tw:border", s === "used" ? "tw:border-primary tw:bg-primary" : s === "extra" ? "tw:border-[var(--zella-warning)] tw:bg-[var(--zella-warning)]" : "tw:border-[var(--zella-border-strong)]")} />)}
            {slots.more && <span className="tw:text-xs tw:text-muted-foreground">{slots.more}</span>}
          </span>
          <span className="tw:text-muted-foreground">{av.strip}</span>
        </Card>
      )}
      {pending.map((r) => (
        <Notice key={r.id} tone="info" icon="schedule" title={`${r.name}: sent for approval.`}
          action={<><StatusBadge tone="warning">Sent for approval</StatusBadge>{canManage && <Button type="button" variant="ghost" size="sm" onClick={() => setCancelReq(r)}>Cancel request</Button>}</>}>
          Paid extra location, {moneyText(r.price_cents, r.currency ?? "USD").replace(/\.00$/, "")} a month. Waiting for either Zella Voice owner. Nothing is added or charged until then.
        </Notice>
      ))}
      {due.map((h) => (
        <Notice key={h.id} tone="warning" icon="call" title={`${h.location_name}'s number: the owner chooses.`}
          action={canManage && <Button type="button" variant="outline" size="sm" onClick={() => setHoldOpen(h)}>Choose for the owner</Button>}>
          {holdLine(h)}
        </Notice>
      ))}
      <Section flush title="Locations" description={description} action={addButton}>
        {open.length === 0 ? (
          <EmptyBlock icon="store" title="No open locations">A business always has one; if none shows, try again.</EmptyBlock>
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead className="tw:ps-6">Location</TableHead><TableHead>Status</TableHead><TableHead className="tw:hidden tw:md:table-cell">Number</TableHead>
                <TableHead className="tw:hidden tw:lg:table-cell">Today</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Staff</TableHead>
                <TableHead className="tw:hidden tw:xl:table-cell">Go live</TableHead><TableHead className="tw:hidden tw:xl:table-cell">Waiting</TableHead>
                <TableHead className="tw:w-14 tw:pe-6"><span className="tw:sr-only">Open</span></TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {shown.map((l) => <LocationRow key={l.id} businessId={businessId} l={l} read={reads[l.id]} mainTz={mainTz} several={open.length > 1} onOpen={onOpen} />)}
            </TableBody>
          </Table>
        )}
        {why}
      </Section>
      <Card className="tw:gap-0 tw:py-0">
        <details className="tw:group">
          <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:list-none tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:px-6 tw:py-3 tw:text-sm tw:font-semibold tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&::-webkit-details-marker]:hidden">
            Closed locations ({closed.length})<Icon name="expand_more" size="sm" className="tw:motion-safe:transition-transform tw:group-open:rotate-180" />
          </summary>
          <div className="tw:flex tw:flex-col tw:divide-y tw:border-t tw:px-6 tw:py-2 tw:text-sm">
            {closed.length === 0 && <p className="tw:m-0 tw:py-2 tw:text-muted-foreground">None closed. A closed location's history stays here.</p>}
            {closed.map((c) => {
              const hs = (locs.holds?.items ?? []).filter((h) => h.location_id === c.id);
              return (
                <div key={c.id} className="tw:py-2">
                  <Button type="button" variant="link" size="sm" className="tw:h-auto tw:px-0 tw:font-semibold" onClick={() => onOpen(c.id)}>{c.name}</Button>
                  <span className="tw:block tw:text-muted-foreground">Closed {c.closed_at ? new Date(c.closed_at).toLocaleDateString("en-US", { timeZone: screenZone(), month: "short", day: "numeric" }) : ""}.{" "}
                    {hs.length ? hs.map(holdLine).join(" ") : locs.holds ? "No number held." : "Number holds couldn't load."}</span>
                </div>
              );
            })}
          </div>
        </details>
      </Card>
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
      <fieldset className="tw:m-0 tw:grid tw:min-w-0 tw:gap-2.5 tw:border-0 tw:p-0">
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
          <div key={i} className="tw:grid tw:gap-2 tw:border-b tw:pb-2">
            <Field label={`Question ${i + 1}`}><input value={x.question} maxLength={200} onChange={(e) => setQa(qa.map((y, j) => (j === i ? { ...y, question: e.target.value } : y)))} /></Field>
            <Field label={`Answer ${i + 1}`}><textarea rows={2} maxLength={1000} value={x.answer} onChange={(e) => setQa(qa.map((y, j) => (j === i ? { ...y, answer: e.target.value } : y)))} /></Field>
          </div>
        ))}
        {qa.length < 20 && <button type="button" className="zp-link" onClick={() => setQa([...qa, { question: "", answer: "" }])}>Add another answer</button>}
      </>}
    </LocConfirm>
  );
}

// a line of a location card's text, and its actions row (only when there is one)
const P = ({ children, quiet }) => <p className={cn("tw:m-0 tw:mt-2 tw:text-sm tw:first:mt-0", quiet && "tw:text-muted-foreground")}>{children}</p>;
const Acts = ({ children }) => (Children.toArray(children).length ? <div className="tw:mt-3 tw:flex tw:flex-wrap tw:gap-2">{children}</div> : null);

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
  const num = shownNumber(l);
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
  // before the business goes live the header's Continue setup is the one primary action (UX-7)
  const mainVariant = wentLive(b) ? "default" : "outline";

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
    next = <Notice tone="warning" icon="flag" title={`${v.title}.`.replace(/\.\.$/, ".")} action={showBtn && <Button type="button" variant={mainVariant} size="sm" onClick={act}>{v.button}</Button>}>{v.body}</Notice>;
  } else if (st === "paused") {
    next = <Notice tone="warning" icon="pause_circle" title={`Paused${l.paused_until ? ` until ${zoneDay(l.paused_until, l.time_zone)}` : ""}.`}
      action={canManage && <Button type="button" variant={mainVariant} size="sm" onClick={() => setDialog({ kind: "resume" })}>Resume {l.name}</Button>}>
      Callers hear {l.name} is closed for now and can leave a message. No new {terms.appointments}.
    </Notice>;
  } else if (st === "live") {
    next = <Notice tone="success" title={`Answering as ${l.name}.`}>{l.is_main ? "Main uses the business's own go live checks, on Overview." : "All go live checks are done, including the owner's sign off."}</Notice>;
  }
  const chip = (k) => { const c = settingChip(setting(k)?.state); return c ? <StatusBadge tone={c.changed ? "info" : "neutral"}>{c.text}</StatusBadge> : null; };
  const bizLink = (k) => canEdit && setting(k)?.state === "changed_here"
    ? <Button type="button" variant="outline" size="sm" onClick={() => setDialog({ kind: "reset", key: k })}>Use the business's setting</Button> : null;
  const editBtn = (k, text) => canEdit ? <Button type="button" variant="outline" size="sm" onClick={() => setDialog({ kind: k })}>{text}</Button> : null;
  const today = weekdayIn(l.time_zone, now);
  const texting = gl?.steps?.find((s) => s.key === "texting");
  const hoursV = setting("hours")?.value;
  const closures = setting("closures")?.value ?? [];
  const trans = setting("transfers")?.value;
  const greet = setting("greeting")?.value;
  const know = setting("knowledge")?.value;
  const addr = setting("address")?.value;

  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div><Button type="button" variant="ghost" size="sm" className="tw:-ms-2 tw:text-muted-foreground" onClick={onBack}><Icon name="arrow_back" size="sm" />Locations</Button></div>
      {notice && <Notice tone="success" action={<Button type="button" variant="ghost" size="sm" onClick={() => setNotice("")}>Dismiss</Button>}>{notice}</Notice>}
      {/* the name, state and number here come from the list: a refresh of it that failed is said here too (UX-1) */}
      {locs.status === "stale" && (
        <Notice tone="warning" icon="history" action={<Button type="button" variant="outline" size="sm" onClick={refresh}>Try again</Button>}>Couldn't refresh at {timeAt(locs.failedAt)}. Showing what loaded at {timeAt(locs.at)}.</Notice>
      )}
      <Card data-part="location-hero" className="tw:flex-row tw:flex-wrap tw:items-start tw:justify-between tw:gap-4 tw:px-6">
        <div className="tw:min-w-0 tw:flex-[1_1_260px]">
          <span className="tw:text-sm tw:text-muted-foreground">Location</span>
          <h2 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em] tw:break-words">{l.name}</h2>
          <div className="tw:mt-2 tw:flex tw:flex-wrap tw:gap-1.5"><StateTag state={st} />{several && l.is_main && <StatusBadge tone="neutral">Main</StatusBadge>}<StatusBadge tone="neutral">{zoneWord(l.time_zone)}</StatusBadge></div>
          <div className="tw:mt-3 tw:text-lg tw:font-semibold tw:tabular-nums">{num ? formatPhone(num.e164) : "No number yet"}</div>
          {(num || numberChoice) && <div className="tw:text-sm tw:text-muted-foreground">{numberWords(num, read?.goLive)}</div>}
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button type="button" variant="outline" onClick={refresh}><Icon name="refresh" size="sm" />Refresh</Button>
          <RowMenu text="Manage" label={`Manage ${l.name}`} items={manage} />
        </div>
      </Card>
      {!read && <Card className="tw:px-6"><BodyState state="loading" rows={2} /><span className="tw:sr-only" role="status">Loading {l.name}</span></Card>}
      {read?.goLiveError && <Notice tone="danger" alert action={<Button type="button" variant="outline" size="sm" onClick={refresh}>Try again</Button>}>The go live checks couldn't load. Nothing has changed.</Notice>}
      {gl && !gl.main && (
        <Card className="tw:px-6">
          <ol className="tw:m-0 tw:grid tw:list-none tw:grid-cols-2 tw:gap-3 tw:p-0 tw:sm:grid-cols-5" aria-label={`Go live checks, ${gl.label}`}>
            {gl.steps.map((s) => (
              <li key={s.key} className="tw:flex tw:min-w-0 tw:flex-col tw:gap-1 tw:text-sm">
                <i className={cn("tw:h-1.5 tw:rounded-full", STEP_BAR[s.tone] ?? "tw:bg-border")} aria-hidden="true" />
                <b className="tw:font-semibold">{s.label}</b>
                <span className={cn("tw:text-xs", s.tone === "next" ? "tw:font-semibold tw:text-[var(--zella-danger)]" : s.tone === "warn" || s.tone === "blocked" ? "tw:font-semibold tw:text-[var(--zella-warning)]" : "tw:text-muted-foreground")}>{s.word}</span>
              </li>
            ))}
          </ol>
        </Card>
      )}
      {next}
      {st === "setup" && gl && !gl.main && !gl.testCallsOn && gl.next !== "test_call" && !(gl.next === "number" && numberChoice === "forward_unverified") && <Notice tone="warning" icon="block">Test call: blocked. The Setup test calls switch is off, so no test call can be placed to {num ? formatPhone(num.e164) : "its number"}. {l.name} can't go live until it's on. Only the two Zella Voice owners switch it on.</Notice>}
      {st === "setup" && card?.staff && Number(card.staff.bookable) === 0 && <Notice tone="warning" icon="person_off">No one can be booked at {l.name} yet. It can still go live: it answers and takes messages, with no {terms.appointments} until staff are added.</Notice>}
      <div className="tw:grid tw:grid-cols-2 tw:gap-4 tw:xl:grid-cols-4">
        {[["Open now", openV && { value: openV.value, note: openV.note }],
          ["Calls today", callsV && { value: callsV.value, note: st === "setup" ? "Not live yet" : callsV.note }],
          ["Waiting", waitV && { value: waitV.total, note: waitV.overdue ? waitV.overdueText : waitV.text, need: waitV.overdue > 0, small: waitV.backfill }],
          ["Staff", staffV && { value: staffV.value, note: staffV.note }]].map(([label, v]) => (v
          ? <StatCard key={label} label={label} value={v.value} note={v.note} tone={v.need ? "danger" : undefined}>{v.small && <span className="tw:text-xs tw:text-muted-foreground">{v.small}</span>}</StatCard>
          : <StatCard key={label} label={label} {...metricGap(read)} />))}
      </div>
      {read?.settingsError && <Notice tone="danger" alert action={<Button type="button" variant="outline" size="sm" onClick={refresh}>Try again</Button>}>{l.name}'s settings couldn't load. Nothing has changed.</Notice>}
      {settings && (
        <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-2 tw:[&>*]:min-w-0">
          <Section title="Hours" action={chip("hours")}>
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0 tw:text-sm">
              {weekRows(hoursV, abbr).map((r) => <li key={r.day} className={cn("tw:flex tw:justify-between tw:gap-3", r.weekday === today && "tw:font-semibold")}><span>{r.day}</span><span>{r.text}{r.weekday === today ? ", today" : ""}</span></li>)}
            </ul>
            <P quiet>Closed days: {closures.length ? closures.map((c) => `${c.starts_on}${c.ends_on !== c.starts_on ? ` to ${c.ends_on}` : ""}${c.label ? ` (${c.label})` : ""}`).join(", ") : "none"}.</P>
            <P quiet>When {l.name} is closed, callers hear which location is open nearest and can leave a message for {l.name}.</P>
            <Acts>{bizLink("hours")}</Acts>
          </Section>
          <Section title="Number and texting">
            <Facts rows={[
              ["Number", num ? formatPhone(num.e164) : "Not yet"],
              ["State", num ? (num.status === "active" ? "Active" : "Not active yet") : "No number"],
              ["Texting", texting ? textingWord({ state: texting.tone === "done" ? "done" : "to_do", detail: texting.detail }) : l.is_main ? "The business's registration" : "Couldn't load"],
            ]} />
            <P quiet>Every location answers on its own number. One texting registration covers all of the business's numbers.</P>
          </Section>
          <Section title="Greeting" action={chip("greeting")}>
            {greet ? <blockquote className="tw:m-0 tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-subtle)] tw:px-3 tw:py-2 tw:text-sm tw:break-words">"{greet}"</blockquote> : <P quiet>No greeting yet.</P>}
            {l.is_main && <P quiet>Changing a setting here changes only the Main location. The business's settings are on Configuration.</P>}
            <Acts>{bizLink("greeting")}{editBtn("greeting", "Edit greeting")}</Acts>
          </Section>
          <Section title="Transfers" action={chip("transfers")}>
            {trans?.transfer_number ? <ol className="tw:m-0 tw:ps-5 tw:text-sm"><li>{formatPhone(trans.transfer_number)}</li>{trans.fallback_number && <li>{formatPhone(trans.fallback_number)}, if nobody answers</li>}</ol> : <P quiet>No transfer number yet.</P>}
            <P quiet>If nobody answers: take a message and create 1 urgent callback.</P>
            <Acts>{bizLink("transfers")}{editBtn("transfers", "Edit transfers")}</Acts>
          </Section>
          <Section title="Location knowledge" action={chip("knowledge")}>
            {Array.isArray(know) && know.length
              ? <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:text-sm">{know.map((k) => <div key={k.question}><dt className="tw:font-medium">{k.question}</dt><dd className="tw:m-0 tw:break-words tw:text-muted-foreground">{k.answer}</dd></div>)}</dl>
              : <P quiet>No answers about {l.name} yet. Only answers written here are used for this location.</P>}
            <Acts>{editBtn("knowledge", Array.isArray(know) && know.length ? "Edit location knowledge" : "Add location knowledge")}</Acts>
          </Section>
          <Section title="Staff">
            {staffV ? <>
              <P>{staffV.text}.{staffV.onlyHere ? ` ${staffV.onlyHere} work only here; the others work at every location.` : " Everyone works at every location."}</P>
              <P quiet>Someone who works at two locations can't be booked at both at once.</P>
            </> : <P quiet>{cardBad ? "Staff couldn't load." : card ? "Staff isn't available." : "Loading staff"}</P>}
            <Acts>{canEdit && <Button key="staff" type="button" variant="outline" size="sm" onClick={() => setDialog({ kind: "staff" })}>Change who works here</Button>}</Acts>
          </Section>
          <Section title="Address and time zone" action={chip("address")}>
            <P>{addressText(addr) || "No address saved"}</P><P>{zoneWord(l.time_zone)}</P>
            {differs && <P quiet>{zoneWord(l.time_zone)}, not Main's {zoneWord(mainTz)}. Times for {l.name} show {abbr} on admin screens.</P>}
            <Acts>{bizLink("address")}</Acts>
          </Section>
        </div>
      )}
      <Section title={`Waiting at ${l.name}`} action={<Button type="button" variant="outline" size="sm" onClick={() => onTab("calls")}>See them in Calls</Button>}>
        {waitV ? <>
          <P><span className={waitV.overdue ? "tw:font-semibold tw:text-[var(--zella-danger)]" : undefined}>{waitV.text}{waitV.overdue ? `, ${waitV.overdueText}` : ""}.</span></P>
          {waitV.backfill && <P quiet>{waitV.backfill}</P>}
          {waitV.total === 0 && st === "setup" && <P quiet>Callbacks and calls that need a person show here once {l.name} is live.</P>}
        </> : <P quiet>{cardBad ? "Couldn't load what's waiting. Nothing has changed." : card ? "What's waiting wasn't sent for this location." : "Loading"}</P>}
      </Section>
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
    // g: the refresh this read was asked for; an answer that arrives after a newer one is dropped
    const mine = ++asked.current, g = gen;
    setState((x) => ({ ...x, status: "loading" }));
    api.history(l.id, before).then((r) => { if (mine === asked.current) setState((x) => (x.gen !== g ? x : { ...x, items: before ? [...x.items, ...(r?.items ?? [])] : (r?.items ?? []), next: historyCursor(r), status: "ready", error: "" })); },
      (e) => { if (mine === asked.current) setState((x) => (x.gen !== g ? x : { ...x, status: "error", error: readErrorWords(e.code), retry: before })); });
  };
  if (state.gen !== gen) setState({ items: [], next: null, status: "idle", error: "", gen });
  useEffect(() => {
    if (state.status === "idle" && fold.current?.open) load(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [state.status, gen]);
  return (
    <Card className="tw:gap-0 tw:py-0">
      <details ref={fold} className="tw:group" onToggle={(e) => { if (e.currentTarget.open && state.status === "idle") load(null); }}>
        <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:list-none tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:px-6 tw:py-3 tw:text-sm tw:font-semibold tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&::-webkit-details-marker]:hidden">
          History of changes<Icon name="expand_more" size="sm" className="tw:motion-safe:transition-transform tw:group-open:rotate-180" />
        </summary>
        <div className="tw:flex tw:flex-col tw:gap-2 tw:border-t tw:px-6 tw:py-3 tw:text-sm">
          {state.status === "loading" && !state.items.length && <p className="tw:m-0 tw:text-muted-foreground" role="status">Loading the history</p>}
          {state.status === "error" && <p className="tw:m-0 tw:text-[var(--zella-danger)]" role="alert">The history couldn't load. {state.error} <Button type="button" variant="outline" size="sm" onClick={() => load(state.retry ?? null)}>Try again</Button></p>}
          {state.status === "ready" && !state.items.length && <p className="tw:m-0 tw:text-muted-foreground">No changes recorded for {l.name} yet.</p>}
          {state.items.length > 0 && <Timeline items={state.items.map((h, i) => { const r = historyRow(h, l.time_zone, abbr); return { key: `${h.at}${i}`, title: r.title, meta: r.meta }; })} />}
          {state.next && <div><Button type="button" variant="outline" size="sm" disabled={state.status === "loading"} onClick={() => load(state.next)}>{state.status === "loading" ? "Loading…" : "Show older changes"}</Button></div>}
        </div>
      </details>
    </Card>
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
      {!staff && !err && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Loading the team</p>}
      {staff?.length === 0 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No staff yet. Add them on the setup's Team step.</p>}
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
      <fieldset className="tw:m-0 tw:grid tw:min-w-0 tw:gap-2.5 tw:border-0 tw:p-0">
        <legend className="zs-sr-only">The number</legend>
        <div className="zp-opts">
          <label className="zp-opt"><span className="zp-oi" aria-hidden="true"><Icon name="bolt" /></span><b>A new Zella Voice number</b>
            <input type="radio" name="cn" checked={mode === "new"} onChange={() => setMode("new")} /><small>Ordered through Number orders; a Zella Voice owner approves it.</small></label>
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
    <LocConfirm title={`Order ${l.name}'s new number`} lines={["The order waits for a Zella Voice owner's approval. Nothing is bought until then."]} button="Send the order" terms={terms}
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
    return <Notice tone="danger" alert action={<Button type="button" variant="outline" size="sm" onClick={() => onLocation(null)}>Open Locations</Button>}>This location isn't one of this business's locations, or you can't see it.</Notice>;
  }
  return <LocationsList businessId={businessId} b={b} locs={locs} terms={terms} canManage={canManage} onOpen={(id) => { setNotice(""); onLocation(id); }} notice={notice} setNotice={setNotice} />;
}
