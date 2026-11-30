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
          const body = <><b>{row.count.toLocaleString()}</b> {row.label.toLowerCase()}{urgent && <span className="sp-chip-word">, urgent</span>}</>;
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
