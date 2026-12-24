import { useCallback, useState } from "react";
import "./authSplit.css";
import { LiveCallDemo, prefersStillMotion } from "./LiveCallDemo";
import { RECEPTIONIST } from "../receptionistName";

// The one sign-in layout for every Zella Voice sign-in (owner, 21 Dec 2026: the owner liked the sign-up's split
// screen and wants it for everyone): business sign-in, the email link and password pages, and the Zella Voice admin.
// From the owner's shadcn UI Kit register v1 (auth split layout, read only): a dark panel on the left with the
// Zella Voice logo and a looping live call (made-up data), and the form centred on the right. On a phone the panel is
// hidden and the logo sits above the form. Plain CSS with the shared tokens (authSplit.css), not the kit's Tailwind
// stylesheet: sign-in pages ship without kit.css (UX-22). Only the layout lives here; every page keeps its own
// sign-in logic.
//
// admin: the Zella Voice admin's wording on the panel. logoUrl: a logo set in platform settings (else the brand files).
// frame: a fixed frame of the live call (screenshots and tests).
const PROMISES = [
  ["☎", "Every call answered, day and night"],
  ["▦", "Bookings straight into your calendar"],
  ["✦", "Live after a quick review by Zella Voice"],
];

export function AuthSplit({ admin = false, logoUrl, frame, children }) {
  // the call plays once, then Play again (WCAG 2.2.2); a fixed frame or reduced motion never plays, so no button
  const [run, setRun] = useState(0);
  const [done, setDone] = useState(false);
  const onDone = useCallback(() => setDone(true), []);
  const canReplay = done && frame === undefined && !prefersStillMotion();
  return (
    <div className="zv-auth" data-admin={admin ? "true" : undefined}>
      <aside className="zv-auth-panel">
        <p className="zv-auth-sr">Zella Voice answers your business calls with an AI receptionist.</p>
        <div className="zv-auth-panel-body" aria-hidden="true">
          {logoUrl
            ? <span className="zv-auth-logo-chip"><img src={logoUrl} alt="" /></span>
            : <img className="zv-auth-logo" src="/brand/zella-voice-logo-sidebar-white.png" alt="" />}
          <div className="zv-auth-story">
            <LiveCallDemo frame={frame} run={run} onDone={onDone} />
            <p className="zv-auth-quote">"Thanks for calling Example Pipe Pros, this is {RECEPTIONIST}. Is this an emergency, or can I help you book a visit?"</p>
            <ul className="zv-auth-promises">
              {PROMISES.map(([mark, text]) => <li key={text}><span className="zv-auth-promise-mark">{mark}</span>{text}</li>)}
            </ul>
          </div>
          <p className="zv-auth-foot">{admin ? "Zella Voice admin. For Zella Voice staff only." : "Example call with made up details."}</p>
        </div>
        {canReplay ? <button type="button" className="zv-auth-replay" onClick={() => { setDone(false); setRun((n) => n + 1); }}>Play again</button> : null}
      </aside>
      <div className="zv-auth-main">
        <img className="zv-auth-logo-mobile" src={logoUrl || "/brand/zella-voice-logo-sidebar.png"} alt="Zella Voice" />
        {children}
      </div>
    </div>
  );
}
