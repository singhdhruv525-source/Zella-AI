// A number card in the approved CRM look (Today's number card, BusinessToday.jsx; docs/DESIGN_SYSTEM.md "CRM polish"):
// a small faint icon, the label, the figure and its change. A figure that didn't load is the small "Didn't load" note
// with Try again, never 0 and never a big "Not available".
import { Icon } from "../Icon";
import { tileState } from "./blocksLogic";

const TREND = { up: ["arrow_upward", "Up from last period"], down: ["arrow_downward", "Down from last period"], flat: [null, "Same as last period"] };

export function SummaryTile({ label, value, previous, loaded, error, onRetry, icon }) {
  const s = tileState({ value, previous, loaded, error });
  return (
    <div className="ba-kpi td-kpi">
      {icon && <span className="td-kpi-icon"><Icon name={icon} /></span>}
      <div className="td-kpi-body">
        <span className="td-kpi-label">{label}</span>
        <div className="td-kpi-row">
          {s.kind === "loading" && <span className="ba-kpi-value">…</span>}
          {(s.kind === "value" || s.kind === "zero") && <span className="ba-kpi-value">{s.text}</span>}
          {s.kind === "missing" && (
            <span className="ba-kpi-missing">{s.text}{onRetry && <>{" "}<button type="button" className="ba-link" onClick={onRetry}>Try again</button></>}</span>
          )}
          {s.trend && (
            <span className={`td-trend ${s.trend === "flat" ? "" : s.trend}`} aria-label={TREND[s.trend][1]}>
              {TREND[s.trend][0] && <Icon name={TREND[s.trend][0]} size="sm" />}{TREND[s.trend][1]}
            </span>
          )}
        </div>
      </div>
    </div>
  );
}
