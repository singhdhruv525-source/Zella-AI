// The Overview's greeting band: the greeting by the admin's own clock, the date, one sentence from real counts and at
// most one celebration from a real event (greeting.js).
import "./spaces.css";
import { celebrationOf, daySentence, greetingFor } from "./greeting.js";

// date: the moment the page shows (the caller keeps it in state, so rendering stays pure)
export default function GreetingBand({ date, timeZone, live, callsToday, waiting, events }) {
  const day = new Intl.DateTimeFormat("en-US", { weekday: "long", month: "long", day: "numeric", timeZone: safeZone(timeZone) }).format(date);
  const cheer = celebrationOf(events, date);
  const sentence = daySentence({ live, callsToday, waiting });
  return (
    <section className="sp-greet" aria-label="Today">
      <svg className="sp-greet-sun" viewBox="0 0 200 200" aria-hidden="true" focusable="false">
        <circle cx="100" cy="100" r="58" className="sp-sun-outer" /><circle cx="100" cy="100" r="40" className="sp-sun-inner" />
        <g className="sp-sun-rays" strokeWidth="6" strokeLinecap="round"><path d="M100 14v16M100 170v16M14 100h16M170 100h16M39 39l11 11M150 150l11 11M39 161l11-11M150 50l11-11" /></g>
      </svg>
      <div className="sp-greet-date">{day}</div>
      <h2 className="sp-greet-title">{greetingFor(date, timeZone)}</h2>
      {sentence && <p className="sp-greet-text">{sentence}</p>}
      {cheer && (
        <p className="sp-cheer">
          <span className="sp-cheer-mark" aria-hidden="true">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round"><path d="M5 12l5 5 9-10" /></svg>
          </span>
          {cheer}
        </p>
      )}
    </section>
  );
}

function safeZone(tz) {
  try { new Intl.DateTimeFormat("en-US", { timeZone: tz }); return tz; } catch { return "UTC"; }
}
