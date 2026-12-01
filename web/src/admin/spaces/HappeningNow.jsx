// Happening now: the newest real events across the platform, in plain words, each opening its business.
import "./spaces.css";
import { happeningWords } from "./happening.js";
import { timeAgo } from "../../ownerFormat";

export default function HappeningNow({ events, status, onOpenBusiness }) {
  return (
    <section className="sp-now" aria-labelledby="sp-now-title">
      <h2 id="sp-now-title" className="sp-now-title"><span className="sp-live-dot" aria-hidden="true" />Happening now</h2>
      {status ? <p className="sp-now-empty" role="status">{status}</p>
        : !events.length ? <p className="sp-now-empty">Nothing yet. New businesses, go lives, suspensions, uploaded documents and answered calls show here as they happen.</p>
        : (
          <ul className="sp-now-list">
            {events.map((e, i) => (
              <li key={`${e.code}-${e.at}-${i}`}>
                {e.business_id && onOpenBusiness
                  ? <button type="button" className="sp-now-item" onClick={() => onOpenBusiness(e.business_id)}>{happeningWords(e)}</button>
                  : <span className="sp-now-item">{happeningWords(e)}</span>}
                <span className="sp-now-when">{timeAgo(e.at)}</span>
              </li>
            ))}
          </ul>
        )}
    </section>
  );
}
