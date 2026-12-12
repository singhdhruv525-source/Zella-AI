// A number card in the approved CRM look (Today's number card, BusinessToday.jsx; docs/DESIGN_SYSTEM.md "CRM polish"):
// a small faint icon, the label, the figure and its change. A figure that didn't load is the small "Didn't load" note
// with Try again, never 0 and never a big "Not available".
import { Icon } from "../Icon";
import { CountUp } from "../CrmMotion";
import { tileState } from "./blocksLogic";


// state: tileState's answer, as the plan's contract gives it (CodeAnt on #747); or the raw figure props, worked out here
export function SummaryTile({ label, state, value, previous, loaded, error, onRetry, icon, upIsGood = true }) {
  const s = state ?? tileState({ value, previous, loaded, error, upIsGood });
  return (
    <div className="ba-kpi td-kpi">
      {icon && <span className="td-kpi-icon"><Icon name={icon} /></span>}
      <div className="td-kpi-body">
        <span className="td-kpi-label">{label}</span>
        <div className="td-kpi-row">
          {s.kind === "loading" && <span className="ba-kpi-value">…</span>}
          {(s.kind === "value" || s.kind === "zero") && <span className="ba-kpi-value"><CountUp value={Number(s.value)} /></span>}
          {s.kind === "missing" && (
            <span className="ba-kpi-missing">{s.text}{onRetry && <>{" "}<button type="button" className="ba-link" onClick={onRetry}>Try again</button></>}</span>
          )}
          {s.trend && (
            <span className={`td-trend ${s.tone}`} aria-label={s.change}>
              {s.trend !== "flat" && <Icon name={s.trend === "up" ? "arrow_upward" : "arrow_downward"} size="sm" />}{s.change}
            </span>
          )}
        </div>
      </div>
    </div>
  );
}
