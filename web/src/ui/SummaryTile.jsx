// A summary figure: label, the figure, and a trend when there is an earlier figure. A figure that didn't load shows a
// small note with Try again (docs/DESIGN_SYSTEM.md, CRM building blocks).
import { Icon } from "../Icon";
import { tileState } from "./blocksLogic";

const TREND_WORD = { up: "Up from last period", down: "Down from last period", flat: "Same as last period" };
const TREND_ICON = { up: "trending_up", down: "trending_down", flat: "trending_flat" };

export function SummaryTile({ label, value, previous, loaded, error, onRetry, icon, live = false, onOpen }) {
  const s = tileState({ value, previous, loaded, error });
  const Tag = onOpen ? "button" : "div";
  return (
    <Tag type={onOpen ? "button" : undefined} className={`zb-tile zb-tile--${s.kind}${live ? " zb-live" : ""}`} onClick={onOpen}>
      <span className="zb-tile-label">{icon && <Icon name={icon} />}{label}</span>
      {s.kind === "loading" && <span className="zb-tile-skeleton" aria-label="Loading…" />}
      {(s.kind === "value" || s.kind === "zero") && <span className="zb-tile-value">{s.text}</span>}
      {s.kind === "missing" && (
        <span className="zb-tile-missing">
          {s.text}
          {onRetry && <button type="button" className="ba-btn sm" onClick={(e) => { e.stopPropagation(); onRetry(); }}>Try again</button>}
        </span>
      )}
      {s.trend && <span className={`zb-tile-trend zb-${s.trend}`}><Icon name={TREND_ICON[s.trend]} />{TREND_WORD[s.trend]}</span>}
    </Tag>
  );
}
