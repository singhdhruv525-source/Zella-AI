// The Businesses list's industry filter as chips in each industry's own colors: "All" plus each industry with
// businesses (and the chosen one, always). A radio group: arrow keys move the choice; the row scrolls on its own.
import { useRef } from "react";
import "./spaces.css";
import { identityOf } from "./identity.js";

// industries: [{ id, name, is_active, identity, businesses? }]; value: the chosen id or ""; total: all businesses.
export default function IndustryFilterChips({ industries, value, onChange, total }) {
  const box = useRef(null);
  const shown = (industries ?? []).filter((i) => i.id === value || !Number.isInteger(i.businesses) || i.businesses > 0);
  const options = [{ id: "", name: "All", businesses: total }, ...shown];
  const move = (e) => {
    if (e.key !== "ArrowRight" && e.key !== "ArrowLeft") return;
    e.preventDefault();
    const at = options.findIndex((o) => o.id === value);
    const next = options[(at + (e.key === "ArrowRight" ? 1 : options.length - 1)) % options.length];
    onChange(next.id);
    box.current?.querySelector(`[data-id="${next.id}"]`)?.focus();
  };
  return (
    <div className="sp-ind-chips" role="radiogroup" aria-label="Industry" ref={box} onKeyDown={move}>
      {options.map((o) => {
        const id = o.id ? identityOf(o) : null;
        const checked = o.id === value;
        return (
          <button key={o.id || "all"} type="button" role="radio" aria-checked={checked} tabIndex={checked ? 0 : -1} data-id={o.id}
            className={`sp-ind-chip${checked ? " is-on" : ""}`} onClick={() => onChange(o.id)}
            style={id ? { "--ind-tint": id.tint, "--ind-deep": id.deep, "--ind-ink": id.ink } : undefined}>
            {id && <span className="sp-ind-dot" aria-hidden="true" />}
            <span>{o.is_active === false ? `${o.name} (retired)` : o.name}</span>
            {Number.isInteger(o.businesses) && <b>{o.businesses.toLocaleString("en-US")}</b>}
          </button>
        );
      })}
    </div>
  );
}
