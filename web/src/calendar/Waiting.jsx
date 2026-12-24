// Requests to approve and the waitlist, over the Calendar (D-376). The server says which request's time is still open and which open time fits
// someone waiting (zella_calendar_waiting); an offer goes by text through the waitlist's own rules (zella_waitlist_offer, REQ-WL-03 to 06).
import { useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { explain } from "../BusinessShared";
import { initials } from "../BusinessUI";
import { formatDay, formatTime } from "../businessTime";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { SMALL } from "./parts";
import { asked, dayWords, lengthWords, nameOf } from "./calendarModel";

const OFFER = { OFFERS_OFF: "Waitlist offers are off for this business. Call instead.", SLOT_TAKEN: "This time is no longer available. Nothing was sent.", NOT_REACHABLE: "Texting isn't available for this person. Call instead.", NOT_WAITING: "This person is no longer on the waitlist.", NOT_ASKED_FOR: "This time doesn't match their request. Call instead.", BAD_TIME: "This time can't be offered.", TOO_LATE: "A text wouldn't arrive in time. Call instead." };
const at = (iso, tz) => `${dayWords(iso, tz).replace(/^(Today|Tomorrow|Yesterday)$/, (w) => w.toLowerCase())}, ${formatTime(iso, tz)}`;

export function Waiting({ load, workspace, term, canEdit, waitlist, onOpen, onOpenPerson, onClose, onChanged }) {
  const tz = workspace.timezone, d = load.data, [busy, setBusy] = useState(""), [problem, setProblem] = useState("");
  async function run(id, work, words) {
    setBusy(id); setProblem("");
    let res;
    try { res = await work(); } catch (e) { res = { error: e }; }
    setBusy("");
    if (res.error) { const code = Object.keys(OFFER).find((k) => (res.error.message ?? "").includes(k)); setProblem(code ? OFFER[code] : explain(res.error)); load.reload(); return; }
    onChanged(words(res.data));
  }
  const wants = (w) => [w.title, w.party_size && `${w.party_size} ${w.party_size === 1 ? term("customer").toLowerCase() : term("customers").toLowerCase()}`, !w.party_size && lengthWords(w.minutes), w.staff_name && `with ${w.staff_name}`, w.earliest_at && w.latest_at ? `${formatDay(w.earliest_at, tz)} to ${formatDay(w.latest_at, tz)}` : w.latest_at ? `until ${formatDay(w.latest_at, tz)}` : w.earliest_at ? `from ${formatDay(w.earliest_at, tz)}` : null].filter(Boolean).join(", ");
  return (
    <Panel title={waitlist ? "Requests and waitlist" : "Requests"} description={waitlist ? "Approve requests and offer available times" : "Approve requests or choose a new time"} busy={Boolean(busy)} onClose={onClose}>
      {load.error && <Notice tone="warning" icon="history" role="alert" title={d ? "Showing the last loaded data" : "This didn't load"} action={<Button variant="outline" onClick={load.reload}>Try again</Button>}>{load.error}</Notice>}
      {!d && !load.error && <StateView state="loading" rows={4} />}
      {problem && <Notice tone="warning" icon="error" role="alert" title="Nothing was changed">{problem}</Notice>}
      {d && <section aria-label="Requests" className="tw:flex tw:flex-col tw:gap-3"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Requests ({d.requests.n})</h3>
        {!d.requests.n && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No requests</p>}
        {d.requests.rows.map((r) => <Card key={r.id} className="tw:gap-3 tw:p-4"><div><p className="tw:m-0 tw:text-sm tw:font-semibold">{nameOf(r)}</p><p className="tw:m-0 tw:text-sm">{[r.title, r.staff_name && `with ${r.staff_name}`].filter(Boolean).join(" ")}, {at(r.start_time, tz)}</p><p className={`tw:m-0 ${SMALL}`}>{asked(r.how)}</p></div>
          <StatusBadge tone={r.open ? "success" : "warning"} className="tw:self-start">{r.open ? "Available" : "Not available"}</StatusBadge>
          <div className="tw:flex tw:flex-wrap tw:gap-2">{canEdit && r.open && <Button disabled={Boolean(busy)} onClick={() => run(r.id, () => supabase.rpc("zella_confirm_requested_appointment", { p_appointment_id: r.id, p_start: r.start_time, p_duration_minutes: r.minutes, p_staff_id: r.staff_id ?? null }), () => `Booked for ${at(r.start_time, tz)}.`)}>{busy === r.id ? "Booking…" : "Approve"}</Button>}<Button variant="outline" disabled={Boolean(busy)} onClick={() => onOpen(r)}>{canEdit ? (r.open ? "View" : "Choose a new time") : "View"}</Button></div></Card>)}
        {d.requests.n > d.requests.rows.length && <p className={`tw:m-0 ${SMALL}`}>Showing the first {d.requests.rows.length}.</p>}</section>}
      {d && waitlist && <section aria-label="Waitlist" className="tw:flex tw:flex-col tw:gap-3"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Waitlist ({d.waitlist.n})</h3>
        {!d.waitlist.n && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The waitlist is empty</p>}
        {d.waitlist.rows.map((w) => <div key={w.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3"><Avatar aria-hidden="true"><AvatarFallback>{initials(nameOf(w))}</AvatarFallback></Avatar>
          <div className="tw:min-w-0 tw:flex-1 tw:basis-40"><button type="button" onClick={() => onOpenPerson(w.customer_id)} className="tw:cursor-pointer tw:border-0 tw:bg-transparent tw:p-0 tw:text-left tw:text-sm tw:font-medium tw:text-foreground tw:outline-none tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">{nameOf(w)}</button><p className={`tw:m-0 ${SMALL}`}>{wants(w)}</p>
            <p className="tw:m-0 tw:text-xs">{w.status === "offered" ? `Offered ${at(w.offered_start, tz)}. Expires ${at(w.offer_expires_at, tz)}` : w.fits ? `Available ${at(w.fits.start, tz)}${w.fits.staff_name ? ` with ${w.fits.staff_name}` : ""}` : "No availability yet"}</p></div>
          {canEdit && w.status === "waiting" && w.fits && w.can_offer && <Button variant="outline" disabled={Boolean(busy)} onClick={() => run(w.id, () => supabase.rpc("zella_waitlist_offer", { p_entry_id: w.id, p_start: w.fits.start, p_staff_id: w.fits.staff_id ?? null }), (x) => (new Date(x.sends_at) > new Date(Date.now() + 60000) ? `The offer will be sent by text ${at(x.sends_at, tz)}.` : "The offer will be sent by text shortly."))}>{busy === w.id ? "Offering…" : "Offer time"}</Button>}</div>)}
        {d.waitlist.n > d.waitlist.rows.length && <p className={`tw:m-0 ${SMALL}`}>Showing the first {d.waitlist.rows.length}.</p>}</section>}
    </Panel>
  );
}
