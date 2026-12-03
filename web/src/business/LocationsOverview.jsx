// The platform Overview's Locations card (approved mock-up MA2 view 8, D3): shown only once a business has 2 or more
// locations. Only the Locations pilot business can (LO14), so the card is its list (zella_location_pilot_state and
// zella_locations_list): how many are live, and which are still not live after 7 days, oldest first.
// s: the page's usePilotLocations() read, so the page's Refresh reloads it too. A list that couldn't be read shows as
// not available with Try again; a failed refresh keeps the last list, marked as possibly out of date (UX-1).
import { useState } from "react";
import { overviewView } from "./locations.js";
import "./locations.css";

export default function LocationsOverview({ s, onOpenBusiness }) {
  // mountedAt only until the first good snapshot; after that the card's clock is the snapshot's own time (overviewView)
  const [mountedAt] = useState(() => Date.now());
  const v = overviewView(s, mountedAt);
  const c = v.card;
  const retry = <button type="button" className="lc-link" onClick={() => s.reload()}>Try again</button>;
  if (v.kind === "loading") {
    return (
      <section className="lc-scard" aria-labelledby="lc-ov-title" aria-busy="true">
        <div className="lc-scard-h"><h2 id="lc-ov-title" className="lc-title2">Locations</h2></div>
        <p className="lc-muted" role="status">Checking the Locations pilot</p>
      </section>
    );
  }
  if (v.kind === "unavailable") {
    return (
      <section className="lc-scard" aria-labelledby="lc-ov-title">
        <div className="lc-scard-h"><h2 id="lc-ov-title" className="lc-title2">Locations</h2></div>
        <p className="lc-muted">{v.text}</p>
      </section>
    );
  }
  if (v.kind === "pilot_error" || v.kind === "list_error" || v.kind === "refresh_error") {
    return (
      <section className="lc-scard" aria-labelledby="lc-ov-title">
        <div className="lc-scard-h"><h2 id="lc-ov-title" className="lc-title2">Locations</h2></div>
        <p className="lc-errline" role="status">{v.kind === "pilot_error" ? "The Locations pilot couldn't be checked." : v.kind === "refresh_error" ? "Couldn't refresh the Locations pilot's list." : "The Locations pilot's list couldn't be loaded."} {retry}</p>
      </section>
    );
  }
  if (!c) return null;
  return (
    <section className="lc-scard" aria-labelledby="lc-ov-title">
      <div className="lc-scard-h"><h2 id="lc-ov-title" className="lc-title2">Locations</h2><span className="lc-muted">Shown once any business has 2 or more</span></div>
      {v.stale && <p className="lc-warnline" role="status">Couldn't refresh. These numbers may be out of date. {retry}</p>}
      <div className="lc-nums lc-ovnums">
        <div className="lc-num"><span>Businesses with several</span><b>{c.several}</b><small>The Locations pilot</small></div>
        <div className="lc-num"><span>Locations live</span><b>{c.live}</b></div>
        <div className={`lc-num${c.tooLong ? " is-need" : ""}`}><span>Not live over 7 days</span><b>{c.tooLong}</b>{c.tooLong > 0 && <small>Oldest first below</small>}</div>
      </div>
      {c.rows.length > 0 && <div>{c.rows.map((r) => (
        <div key={r.id} className="lc-ovrow"><div><b>{r.title}</b><div className="lc-muted">Still setting up</div></div><b className="lc-days">{r.days}</b></div>
      ))}</div>}
      <div><button type="button" className="lc-link" onClick={() => onOpenBusiness?.(s.pilot.business_id)}>Open {s.pilot.business_name ?? "the business"}</button></div>
    </section>
  );
}
