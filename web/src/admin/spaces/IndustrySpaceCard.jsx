// One industry's space: its picture and name in its own colours, three numbers, and its businesses with live lights.
import "./spaces.css";
import IndustryArt from "./IndustryArt.jsx";
import IndustryBadge from "./IndustryBadge.jsx";
import LiveLight from "./LiveLight.jsx";
import { displayIdentity } from "./identity.js";

export default function IndustrySpaceCard({ industry, onOpenIndustry, onOpenBusiness }) {
  const id = displayIdentity(industry);
  const n = (v) => (Number.isInteger(v) ? v.toLocaleString() : "Not available");
  return (
    <article className="sp-card" style={{ "--ind-tint": id.tint, "--ind-deep": id.deep, "--ind-ink": id.ink }}>
      <button type="button" className="sp-card-head" onClick={() => onOpenIndustry?.(industry.industry_id)} aria-label={`Open ${industry.name} businesses`}>
        <IndustryArt identity={id} className="sp-card-art" />
        <span className="sp-card-name">{industry.name}</span>
      </button>
      <dl className="sp-card-nums">
        <div><dt>Live</dt><dd>{n(industry.live)}</dd></div>
        <div className={industry.needs_you > 0 ? "is-warn" : undefined}><dt>Need you</dt><dd>{n(industry.needs_you)}</dd></div>
        <div><dt>Answered today</dt><dd>{n(industry.calls_today)}</dd></div>
      </dl>
      <ul className="sp-card-biz">
        {(industry.business_list ?? []).map((b) => (
          <li key={b.id}>
            <button type="button" className="sp-biz" onClick={() => onOpenBusiness?.(b.id)}>
              <IndustryBadge identity={id} name={b.name} />
              <span className="sp-biz-name">{b.name}</span>
              <LiveLight live={b.live} label={b.live ? "Live" : "Not live"} />
            </button>
          </li>
        ))}
        {industry.businesses > (industry.business_list ?? []).length && (
          <li className="sp-biz-more">and {(industry.businesses - industry.business_list.length).toLocaleString()} more</li>
        )}
      </ul>
    </article>
  );
}
