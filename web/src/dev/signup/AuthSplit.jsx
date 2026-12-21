// Development only: the one split layout for every Zella Voice sign-in and sign-up screen (owner, 21 Dec 2026: the
// owner liked the sign-up's split screen and wants it for everyone: business sign-in, sign-up, the Zella Voice admin,
// and invite setup). From the owner's shadcn UI Kit register v1 (auth split layout, read only): a panel on the left and
// a centred column, max-w-sm, on the right. The panel is the Zella Voice midnight with the real logo (light) and a
// looping live call: the caller's words and Ava's replies appear line by line, then the booking drops into a mini
// calendar, and it starts again after a pause. Made-up data only. Still when the person asks for reduced motion. On a
// phone the panel is hidden and the logo sits above the form.
import { useEffect, useState } from "react";
import { Icon } from "@/Icon";

const CALL = [
  ["caller", "Hi, my kitchen sink is completely blocked."],
  ["ava", "I'm sorry about that. I can book a plumber for you. Is it leaking anywhere?"],
  ["caller", "No, just not draining."],
  ["ava", "Then it isn't an emergency. Tuesday at 10:00 AM is free. Does that work?"],
  ["caller", "Perfect, thanks."],
  ["ava", "You're booked for drain cleaning on Tuesday at 10:00 AM. You'll get a text to confirm."],
];
const BOOKED = CALL.length;          // the frame where the booking card drops in
const FRAMES = CALL.length + 3;      // then a short pause before it starts again

const DAYS = [["Mon", "22"], ["Tue", "23"], ["Wed", "24"], ["Thu", "25"], ["Fri", "26"]];

function Wave({ live }) {
  return (
    <span className="tw:flex tw:h-4 tw:items-end tw:gap-0.5" aria-hidden="true">
      {[0.5, 0.9, 0.6, 1, 0.7, 0.4, 0.8].map((h, i) => (
        <span key={i} className={`tw:w-0.5 tw:rounded-full tw:bg-[var(--zella-live)] ${live ? "tw:motion-safe:animate-pulse" : ""}`} style={{ height: `${h * 100}%`, animationDelay: `${i * 120}ms` }} />
      ))}
    </span>
  );
}

// frame: show one fixed frame (for screenshots); otherwise it plays, or stays finished for reduced motion
export function LiveCall({ frame }) {
  const [step, setStep] = useState(frame ?? 0);
  const [still] = useState(() => typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
  useEffect(() => {
    if (frame !== undefined || still) return undefined;
    const t = setInterval(() => setStep((s) => (s + 1) % FRAMES), 1400);
    return () => clearInterval(t);
  }, [frame, still]);
  const shown = still ? BOOKED : step;
  const lines = CALL.slice(0, Math.min(shown + 1, CALL.length));
  const booked = shown >= BOOKED;
  return (
    <div className="tw:grid tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-sheen)] tw:bg-[var(--zella-sheen)] tw:p-4" aria-label="Example of a call Ava answers" role="img">
      <div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-sm">
        <span className="tw:flex tw:items-center tw:gap-2">
          <span className="tw:relative tw:flex tw:size-2.5"><span className="tw:absolute tw:inline-flex tw:size-full tw:rounded-full tw:bg-[var(--zella-live)] tw:opacity-60 tw:motion-safe:animate-ping" /><span className="tw:relative tw:inline-flex tw:size-2.5 tw:rounded-full tw:bg-[var(--zella-live)]" /></span>
          {booked ? "Call ended, booked" : "Ava is answering"}
        </span>
        <span className="tw:flex tw:items-center tw:gap-2 tw:opacity-80"><Wave live={!booked} /><span className="tw:tabular-nums">0:{String(12 + Math.min(shown, CALL.length) * 6).padStart(2, "0")}</span></span>
      </div>
      <div className="tw:grid tw:min-h-[236px] tw:content-start tw:gap-2">
        {lines.map(([who, t], i) => (
          <div key={i} className={`tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:px-3 tw:py-2 tw:text-sm ${who === "ava" ? "tw:bg-[var(--zella-on-primary)] tw:text-[var(--zella-text)]" : "tw:ml-auto tw:bg-[var(--zella-live)] tw:text-[var(--zella-on-coral)]"}`}>
            <span className="tw:mb-0.5 tw:block tw:text-xs tw:font-semibold tw:opacity-70">{who === "ava" ? "Ava" : "Caller"}</span>{t}
          </div>
        ))}
      </div>
      <div className="tw:grid tw:grid-cols-5 tw:gap-1.5 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-sheen)] tw:p-2 tw:text-center tw:text-xs">
        {DAYS.map(([d, n]) => (
          <div key={d} className={`tw:relative tw:grid tw:min-h-[52px] tw:content-start tw:gap-0.5 tw:rounded-[var(--zella-radius-sm)] tw:p-1 ${d === "Tue" && booked ? "tw:bg-[var(--zella-on-primary)] tw:text-[var(--zella-text)]" : ""}`}>
            <span className="tw:opacity-70">{d}</span><span className="tw:font-semibold">{n}</span>
            {d === "Tue" && booked ? <span className="tw:mt-0.5 tw:rounded-[var(--zella-radius-sm)] tw:bg-[var(--zella-live)] tw:px-1 tw:text-[10px] tw:font-semibold tw:text-[var(--zella-on-coral)]">10:00 AM</span> : null}
          </div>
        ))}
      </div>
      {booked ? (
        <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-on-primary)] tw:p-3 tw:text-sm tw:text-[var(--zella-text)] tw:shadow-[var(--zella-shadow-pop)]">
          <span className="tw:grid tw:size-8 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"><Icon name="event_available" size="sm" /></span>
          <span><span className="tw:block tw:font-semibold">Booked: Tuesday 10:00 AM</span><span className="tw:text-[var(--zella-text-2)]">Drain cleaning, Example Pipe Pros</span></span>
        </div>
      ) : <div className="tw:h-[56px]" aria-hidden="true" />}
    </div>
  );
}

const PROMISES = [["support_agent", "Every call answered, day and night"], ["event_available", "Bookings straight into your calendar"], ["bolt", "Live after a quick review by Zella Voice"]];

// title, lead: the form's heading; eyebrow: a small line above it (a step, or "Zella Voice admin"); frame: a fixed
// frame of the live call (screenshots)
export function AuthSplit({ eyebrow, title, lead, children, frame, admin = false }) {
  return (
    <div className="zv tw:grid tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground tw:lg:grid-cols-2">
      <aside className="tw:relative tw:hidden tw:flex-col tw:gap-8 tw:bg-primary tw:p-10 tw:text-primary-foreground tw:lg:flex">
        <img src="/brand/zella-voice-logo-sidebar-white.png" alt="Zella Voice" className="tw:h-9 tw:w-fit" />
        <div className="tw:mx-auto tw:grid tw:w-full tw:max-w-[460px] tw:flex-1 tw:content-center tw:gap-8">
          <LiveCall frame={frame} />
          <div className="tw:grid tw:gap-5">
            <p className="tw:text-[length:var(--zella-text-xl)] tw:font-semibold tw:leading-snug">"Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?"</p>
            <ul className="tw:grid tw:gap-3">
              {PROMISES.map(([icon, t]) => <li key={t} className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><span className="tw:grid tw:size-8 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-sheen)]"><Icon name={icon} size="sm" /></span>{t}</li>)}
            </ul>
          </div>
        </div>
        <p className="tw:text-xs tw:opacity-60">{admin ? "Zella Voice admin. Only Zella Voice staff can sign in here." : "Example call with made up details."}</p>
      </aside>
      <main className="tw:flex tw:items-center tw:justify-center tw:p-4 tw:py-10">
        <div className="tw:flex tw:w-full tw:max-w-sm tw:flex-col tw:gap-6">
          <img src="/brand/zella-voice-logo-sidebar.png" alt="Zella Voice" className="tw:mx-auto tw:h-9 tw:w-auto tw:lg:hidden" />
          <div className="tw:grid tw:gap-1 tw:text-center">
            {eyebrow ? <div className="tw:mb-2 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider tw:text-muted-foreground">{eyebrow}</div> : null}
            <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">{title}</h1>
            {lead ? <p className="tw:text-muted-foreground">{lead}</p> : null}
          </div>
          {children}
        </div>
      </main>
    </div>
  );
}
