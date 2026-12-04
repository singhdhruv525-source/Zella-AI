// Needs you as one row of chips (needsYou.js rows): each opens the page that handles it; urgent ones say so in words.
import "./spaces.css";
import { navigate } from "../../router";
import { URGENT } from "../needsYou";

const go = (path) => (event) => {
  if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  navigate(path);
};

export default function NeedsChips({ rows, title = "Needs you", status }) {
  return (
    <nav className="sp-needs" aria-label={title}>
      <span className="sp-needs-title">{title}</span>
      {status && <span className="sp-needs-status" role="status">{status}</span>}
      {!status && !rows.length && <span className="sp-needs-none">Nothing is waiting for you right now.</span>}
      <ul>
        {rows.map((row) => {
          const urgent = URGENT.has(row.kind);
          // the label names a list ("Documents to review"), so its count follows as a badge and reads right for 1 too
          const body = <><span>{urgent ? `${row.label}, urgent` : row.label}</span><b className="sp-chip-n">{row.count.toLocaleString()}</b></>;
          return (
            <li key={row.kind}>
              {row.path
                ? <a className={`sp-chip${urgent ? " is-urgent" : ""}`} href={row.path} onClick={go(row.path)}>{body}</a>
                : <a className="sp-chip" href="#blocked-from-going-live">{body}</a>}
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
