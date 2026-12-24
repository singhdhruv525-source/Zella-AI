import { useEffect, useState } from "react";
import { RECEPTIONIST } from "../receptionistName";

// The live call on the sign-in panel (owner, 21 Dec 2026): a made-up call where the caller's words and the receptionist's replies
// appear line by line, then the booking drops into a small calendar. It plays once and stops on the booking (WCAG
// 2.2.2); AuthSplit offers Play again (run counts the plays). Made-up data only. With reduced motion it shows the
// finished call as a still picture and never plays. Decorative: the panel around it is hidden
// from screen readers (AuthSplit gives them one sentence instead).
const CALL = [
  ["caller", "Hi, my kitchen sink is completely blocked."],
  ["ava", "I'm sorry about that. I can book a plumber for you. Is it leaking anywhere?"],
  ["caller", "No, just not draining."],
  ["ava", "Then it isn't an emergency. Tuesday at 10:00 AM is free. Does that work?"],
  ["caller", "Perfect, thanks."],
  ["ava", "You're booked for drain cleaning on Tuesday at 10:00 AM. You'll get a text to confirm."],
];
const BOOKED = CALL.length;       // the frame where the booking card drops in, and where it stops
const DAYS = [["Mon", "22"], ["Tue", "23"], ["Wed", "24"], ["Thu", "25"], ["Fri", "26"]];

function prefersStill() {
  try { return typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches; }
  catch { return false; }
}

export const prefersStillMotion = prefersStill;

// frame: one fixed frame (screenshots, tests); otherwise it plays once from the start each time run changes and calls
// onDone at the booking, or stays finished for reduced motion
export function LiveCallDemo({ frame, run = 0, onDone }) {
  const [step, setStep] = useState(frame ?? 0);
  const [still] = useState(prefersStill);
  useEffect(() => {
    if (frame !== undefined || still) return undefined;
    let n = 0;
    setStep(0);
    const t = setInterval(() => {
      n += 1;
      setStep(n);
      if (n >= BOOKED) { clearInterval(t); onDone?.(); }
    }, 1400);
    return () => clearInterval(t);
  }, [frame, still, run, onDone]);
  const shown = frame ?? (still ? BOOKED : step);
  const lines = CALL.slice(0, Math.min(shown + 1, CALL.length));
  const booked = shown >= BOOKED;
  const seconds = 12 + Math.min(shown, CALL.length) * 6;
  return (
    <div className="zv-call">
      <div className="zv-call-head">
        <span className="zv-call-status">
          <span className={`zv-call-dot${booked ? "" : " is-live"}`} />
          {booked ? "Call ended, booked" : `${RECEPTIONIST} is answering`}
        </span>
        <span className="zv-call-time">
          <span className={`zv-call-wave${booked ? "" : " is-live"}`}>
            {[0.5, 0.9, 0.6, 1, 0.7, 0.4, 0.8].map((h, i) => <span key={i} style={{ height: `${h * 100}%`, animationDelay: `${i * 120}ms` }} />)}
          </span>
          0:{String(seconds).padStart(2, "0")}
        </span>
      </div>
      <div className="zv-call-lines">
        {lines.map(([who, text], i) => (
          <div key={i} className={`zv-call-line ${who === "ava" ? "is-ava" : "is-caller"}`}>
            <span className="zv-call-who">{who === "ava" ? RECEPTIONIST : "Caller"}</span>{text}
          </div>
        ))}
      </div>
      <div className="zv-call-week">
        {DAYS.map(([d, n]) => (
          <div key={d} className={`zv-call-day${d === "Tue" && booked ? " is-booked" : ""}`}>
            <span className="zv-call-dayname">{d}</span><span className="zv-call-daynum">{n}</span>
            {d === "Tue" && booked ? <span className="zv-call-slot">10:00 AM</span> : null}
          </div>
        ))}
      </div>
      {booked ? (
        <div className="zv-call-booked">
          <span className="zv-call-booked-mark">✓</span>
          <span><strong>Booked: Tuesday 10:00 AM</strong><span>Drain cleaning, Example Pipe Pros</span></span>
        </div>
      ) : <div className="zv-call-booked-space" />}
    </div>
  );
}
