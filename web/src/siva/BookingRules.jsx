// Settings, Booking rules (D-380): what the AI receptionist and online booking keep to when they offer times. Live as soon as it is saved, as a version of its
// own on the receptionist's page; a draft waiting there takes these rules too (zella_booking_rules_save).
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { explain, useLoad } from "../BusinessShared";
import { ARRIVAL_WINDOW_OPTIONS } from "../onboardingConfig";
import { Box, H, NOTE } from "./parts";
import { CHANGED, refused } from "./sivaModel";
import { call } from "./useDraft";

export const BOOKING = [["default_minutes", "Appointment length, in minutes", 5, 480], ["buffer_minutes", "Gap between appointments, in minutes", 0, 120], ["min_notice_hours", "Shortest notice, in hours", 0, 720], ["max_days_ahead", "Book up to, in days", 1, 365]];
// what is saved: a whole number within its range, or null for no limit; the name of the first one that is wrong
export function bookingValues(form) {
  const out = { notes: form.notes.trim(), arrival_window_minutes: Number(form.arrival_window_minutes) || 0 };
  for (const [k, l, lo, hi] of BOOKING) { const t = String(form[k]).trim(), n = Number(t); if (t && !(Number.isInteger(n) && n >= lo && n <= hi)) return { wrong: k, why: `${l.split(",")[0]} is a whole number from ${lo} to ${hi}.` }; out[k] = t ? n : null; }
  return { rules: out };
}

function Form({ businessId, page, onSaved, onNotice }) {
  const id = useId(), r = page.live?.appointment_rules ?? {}, off = !page.can_change, [busy, setBusy] = useState(false), [problem, setProblem] = useState(null);
  const start = { ...Object.fromEntries(BOOKING.map(([k]) => [k, String(r[k] ?? "")])), arrival_window_minutes: String(r.arrival_window_minutes ?? 0), notes: r.notes ?? "" }, [f, setF] = useState(start), set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const dirty = Object.keys(start).some((k) => start[k] !== f[k]);
  async function save(e) {
    e.preventDefault(); const { rules, wrong, why } = bookingValues(f); if (wrong) return setProblem({ wrong, why });
    setBusy(true); setProblem(null);
    try { onSaved(await call("zella_booking_rules_save", { p_business_id: businessId, p_rules: rules, p_state: page.state })); onNotice("Saved. New bookings keep to these rules."); }
    catch (x) { setBusy(false); setProblem({ why: String(x?.message).includes(CHANGED) ? "Someone else changed these settings. Load the page again, then make your change." : refused(x, explain) }); }
  }
  return (
    <form noValidate onSubmit={save}><Box title="Booking rules" sub="Used for every time offered to a customer. Leave a box empty for no limit.">
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">{BOOKING.map(([k, l, lo, hi]) => <div key={k} className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={`${id}${k}`}>{l}</Label><Input id={`${id}${k}`} type="number" inputMode="numeric" min={lo} max={hi} className={H} disabled={off || busy} value={f[k]} onChange={set(k)} aria-invalid={problem?.wrong === k || undefined} /></div>)}
        <div className="tw:flex tw:flex-col tw:gap-2 tw:sm:col-span-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><Label htmlFor={`${id}w`}>Times offered</Label><NativeSelect id={`${id}w`} className={`${H} tw:w-full`} disabled={off || busy} value={f.arrival_window_minutes} onChange={set("arrival_window_minutes")}>{ARRIVAL_WINDOW_OPTIONS.map(([v, l]) => <NativeSelectOption key={v} value={String(v)}>{l}</NativeSelectOption>)}</NativeSelect></div>
        <div className="tw:flex tw:flex-col tw:gap-2 tw:sm:col-span-2"><Label htmlFor={`${id}n`}>Booking notes</Label><Textarea id={`${id}n`} rows={3} maxLength={2000} disabled={off || busy} value={f.notes} onChange={set("notes")} aria-describedby={`${id}nn`} /><p id={`${id}nn`} className={NOTE}>What callers may be told about booking.</p></div></div>
      {problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem.why}</p>}
      {off ? <Notice icon="lock">Only an owner or admin can change these settings.</Notice> : <div className="tw:flex tw:justify-end tw:gap-2">{dirty && <Button type="button" variant="outline" className={H} disabled={busy} onClick={() => { setF(start); setProblem(null); }}>Discard</Button>}<Button type="submit" className={H} disabled={busy || !dirty}>{busy ? "Saving…" : "Save"}</Button></div>}
    </Box></form>
  );
}
export function BookingRules({ businessId, onNotice }) {
  const { data, error, reload } = useLoad(() => call("zella_siva_page", { p_business_id: businessId }), [businessId]), [after, setAfter] = useState(null), page = after ?? data;
  return <div className="zv">{error && !page ? <StateView state="error" title="The booking rules didn't load" onRetry={reload} /> : !page ? <StateView state="loading" rows={4} /> : !page.agent ? <StateView state="empty" title="Not set up yet" detail="Zella Voice creates your AI receptionist during setup." /> : <Form key={page.state} businessId={businessId} page={page} onSaved={setAfter} onNotice={onNotice} />}</div>;
}
