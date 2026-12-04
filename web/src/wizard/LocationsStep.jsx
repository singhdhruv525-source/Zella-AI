// The setup wizard's Locations step (approved mock-up MA2 view 7, D2): after Plan and pricing and Add ons, shown only
// when the server says this business can have more than one location (wizardProgress.js visibleSteps). The earlier
// steps set up the main location; this step only adds others. Optional: a business can go live with its main location
// and add the rest from its page. Save and continue adds each new one with zella_location_add, which decides whether it
// is included, a paid request for the owner or partner to approve, or refused (AA1, AA3, LO1); nothing here decides.
import { useCallback, useEffect, useRef, useState } from "react";
import { api } from "../business/locationsApi";
import { addFailureWords, addLocations, allowanceView, errorWords, latestReads, pendingRequestsView, planName, stateOf, zoneDiffers, zoneWord } from "../business/locations.js";
import { moneyText } from "../lib/money.js";
import "../business/locations.css";

const ZONES = ["America/New_York", "America/Chicago", "America/Denver", "America/Phoenix", "America/Los_Angeles", "America/Anchorage", "Pacific/Honolulu"];
const blank = (tz) => ({ name: "", line1: "", city: "", state: "", zone: tz ?? "America/New_York", num: "new", fwd: "", open: true });

// saving: the wizard is saving this step; every field and Add or Remove waits until it finishes, so nothing typed
// meanwhile is cleared without being saved
export default function LocationsStep({ businessId, saveRef, onDirty, onGoTo, saving = false }) {
  const [al, setAl] = useState(null);
  const [list, setList] = useState(null);
  const [err, setErr] = useState("");
  const [forms, setForms] = useState([]);
  const [reason, setReason] = useState("");
  // the paid requests waiting for approval, read after a lost answer: { status: "unread" | "loading" | "done", value }
  // (value null: the read failed). Only the newest read is shown; while one runs the step says it is checking.
  const [requests, setRequests] = useState({ status: "unread" });
  // a fresh reader for each effect setup, stopped only by its own cleanup: StrictMode runs cleanup and setup twice in
  // development, so a reader made once and stopped in a cleanup would never publish again
  const reader = useRef(null);
  useEffect(() => {
    const r = latestReads(() => api.requests(businessId), setRequests);
    reader.current = r;
    return () => { r.stop(); if (reader.current === r) reader.current = null; };
  }, [businessId]);
  const readRequests = useCallback(() => reader.current?.(), []);
  // each read has a generation: only the newest may publish, so an older read that answers late never replaces a newer
  // list (and none publishes after the step is gone). Resolves with the list it read, or null.
  const gen = useRef(0);
  const live = useRef(true);
  useEffect(() => { live.current = true; return () => { live.current = false; gen.current += 1; }; }, []);
  const load = useCallback(() => {
    const mine = ++gen.current;
    const current = () => live.current && mine === gen.current;
    return Promise.all([api.allowance(businessId), api.list(businessId)]).then(
      ([a, l]) => { if (current()) { setErr(""); setAl(a); setList(l); } return l; },
      (e) => { if (current()) setErr(errorWords(e.code)); return null; });
  }, [businessId]);
  useEffect(() => { load(); }, [load]);
  useEffect(() => { onDirty?.(forms.length > 0); }, [forms, onDirty]);
  const items = (list?.items ?? []).filter((l) => stateOf(l) !== "closed");
  const main = items.find((l) => l.is_main);
  const mainTz = main?.time_zone ?? "America/New_York";

  // Save and continue: add each new location in order. A refusal stops there and says which were added (UX-2).
  useEffect(() => {
    if (!saveRef) return undefined;
    saveRef.current = async () => {
      if (!forms.length) return true;
      const bad = forms.findIndex((f) => !f.name.trim() || !f.line1.trim());
      if (bad >= 0) throw new Error(`Location ${bad + 2} needs a name and an address. Nothing was changed for it.`);
      const noFwd = forms.findIndex((f) => f.num === "forward" && !f.fwd.trim());
      if (noFwd >= 0) throw new Error(`Location ${noFwd + 2} forwards its own number: add that number. Nothing was changed for it.`);
      if (reason.trim().length < 3) throw new Error("Add what the business asked for. Nothing was changed.");
      const r = await addLocations(forms, {
        add: (f) => api.addWithNumber(businessId, f.name.trim(), f.zone, { line1: f.line1.trim(), city: f.city.trim() || undefined, state: f.state.trim() || undefined, country: "US" }, null,
          f.num, f.num === "forward" ? f.fwd.trim() : null, reason.trim()),
        read: load,
      });
      if (r.failed) {
        // the forms that went through go; the one that stopped and the rest stay, never cleared on a name match
        setForms((x) => x.slice(r.done.length));
        // a paid request that went through shows only among the requests, so read them too and show them below the list
        if (r.lost) readRequests();
        throw new Error(addFailureWords(r, errorWords));
      }
      // the wizard hears it now: the step change may unmount this step before the forms effect runs
      setForms([]); setReason(""); onDirty?.(false); setRequests({ status: "unread" }); load();
      return true;
    };
    return () => { saveRef.current = null; };
  }, [saveRef, forms, reason, businessId, load, readRequests, onDirty]);

  if (err && !al) return <div className="owner-form-error" role="alert">Locations didn't load. {err} <button type="button" className="owner-secondary-button" onClick={load}>Try again</button></div>;
  if (!al || !list) return <p className="lc-muted" role="status">Loading locations…</p>;
  // a refresh that failed after an earlier load: the earlier list stays, marked as possibly out of date (UX-1)
  const staleNote = err ? <p className="lc-warnline" role="alert">Couldn't refresh the locations, so this list may be out of date. {err} <button type="button" className="lc-link" onClick={load}>Try again</button></p> : null;
  const av = allowanceView(al);
  const price = moneyText(al.extra_price_cents, al.currency ?? "USD").replace(/\.00$/, "");
  const total = items.length + forms.length;
  const slots = [];
  for (let i = total; i < al.included; i += 1) slots.push({ key: `inc${i}`, title: `Location ${i + 1}`, tag: "Included" });
  if (al.extras_allowed && (al.most === null || total < al.most)) slots.push({ key: "extra", title: "Extra location", tag: `${price} a month` });
  const set = (i, k, v) => setForms((x) => x.map((f, j) => (j === i ? { ...f, [k]: v } : f)));

  return (
    <div className="lc-stack">
      <section className="lc-fcard" aria-labelledby="lc-wiz-h">
        <h2 id="lc-wiz-h">Locations</h2>
        {staleNote}
        <p className="lc-p">{av.plan} includes {al.included} location{al.included === 1 ? "" : "s"}. Add the others now, or later from the business page.</p>
        {items.map((l) => (
          <div key={l.id} className="lc-wform is-saved">
            <div className="lc-wform-h"><b>{l.name}</b>{l.is_main ? <span className="lc-tag is-plain-mute">Main</span> : <span className="lc-tag is-plain-mute">{stateOf(l) === "setup" ? "Added, setting up" : "Added"}</span>}</div>
            <span className="lc-muted">{zoneWord(l.time_zone)}. {l.is_main ? "Set up by the earlier steps." : "Uses the business's settings until changed on its page."}</span>
            {l.is_main && <div><button type="button" className="lc-link" onClick={() => onGoTo?.("business")}>Change on the Business step</button></div>}
          </div>
        ))}
        {requests.status !== "unread" && (
          <div className="lc-wform is-saved" aria-label="Waiting for approval">
            <div className="lc-wform-h"><b>Waiting for approval</b></div>
            {requests.status === "loading" ? <span className="lc-muted" role="status">Checking requests waiting for approval…</span>
              : pendingRequestsView(requests.value).state === "error"
                ? <span className="lc-errline" role="status">The requests waiting for approval couldn't be loaded. <button type="button" className="lc-link" onClick={() => readRequests()}>Try again</button></span>
                : pendingRequestsView(requests.value).items.length
                  ? pendingRequestsView(requests.value).items.map((q) => <span key={q.id} className="lc-muted">{q.name}, an extra location sent to the Zella Voice owner or partner for approval.</span>)
                  : <span className="lc-muted">No requests are waiting for approval.</span>}
          </div>
        )}
        {forms.map((f, i) => (
          <div key={i} className="lc-wform">
            <div className="lc-wform-h"><b>{f.name.trim() || "New location"}</b><button type="button" className="lc-link" disabled={saving} onClick={() => setForms((x) => x.filter((_, j) => j !== i))}>Remove</button></div>
            <div className="lc-fgrid is-two">
              <label className="lc-field"><span>Name</span><input disabled={saving} value={f.name} maxLength={80} onChange={(e) => set(i, "name", e.target.value)} /></label>
              <label className="lc-field"><span>Address</span><input disabled={saving} value={f.line1} maxLength={200} onChange={(e) => set(i, "line1", e.target.value)} placeholder="Street and number" /></label>
              <label className="lc-field"><span>City</span><input disabled={saving} value={f.city} maxLength={200} onChange={(e) => set(i, "city", e.target.value)} /></label>
              <label className="lc-field"><span>Time zone</span>
                <select disabled={saving} value={f.zone} onChange={(e) => set(i, "zone", e.target.value)}>{[...new Set([mainTz, ...ZONES])].map((z) => <option key={z} value={z}>{zoneWord(z)} ({z.split("/").pop().replace(/_/g, " ")})</option>)}</select>
                <small>{zoneDiffers(f.zone, mainTz) ? "Different time zone from Main: times show their zone" : "Same time zone as Main"}</small></label>
            </div>
            <fieldset className="lc-choice is-row"><legend className="lc-legend">Number</legend>
              <label className="lc-check"><input disabled={saving} type="radio" name={`wn${i}`} checked={f.num === "new"} onChange={() => set(i, "num", "new")} /> New Zella Voice number</label>
              <label className="lc-check"><input disabled={saving} type="radio" name={`wn${i}`} checked={f.num === "forward"} onChange={() => set(i, "num", "forward")} /> Forward its own</label>
              {f.num === "forward" && <input disabled={saving} className="lc-select" aria-label={`Location ${i + 2}, its number`} inputMode="tel" placeholder="(555) 555 0190" value={f.fwd} onChange={(e) => set(i, "fwd", e.target.value)} />}
            </fieldset>
            <p className="lc-muted">Uses the business's hours, greeting, transfers and services until changed on its page.{items.length + i + 1 > al.included ? ` Extra location, ${price} a month: sent to the Zella Voice owner or partner for approval.` : ""}</p>
          </div>
        ))}
        {slots.map((s) => (
          <button key={s.key} type="button" className="lc-slot" disabled={saving} onClick={() => setForms((x) => [...x, blank(mainTz)])}>
            <b>{s.title}</b><span className={`lc-tag ${s.tag === "Included" ? "is-changed" : "is-plain-mute"}`}>{s.tag}</span><span className="lc-muted">Add</span>
          </button>
        ))}
        {forms.length > 0 && (
          <label className="lc-field"><span>What the business asked for</span><textarea disabled={saving} rows={2} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Who asked, and how" />
            <small>Kept in the business's history. At least 3 characters.</small></label>
        )}
      </section>
      <section className="lc-scard"><h3>Each month</h3>
        <dl className="lc-tl"><div><dt>Locations</dt><dd>{Math.min(total, al.included)} of {al.included} included</dd></div>
          {total > al.included && <div><dt>{total - al.included} extra location{total - al.included > 1 ? "s" : ""}, number included</dt><dd>{price} a month each</dd></div>}</dl>
        <p className="lc-payoff">Nothing is charged yet: payments are off. {planName(al.tier)} prices come from the price list.</p></section>
    </div>
  );
}
