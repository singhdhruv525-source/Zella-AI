// One industry's space as a shadcn UI Kit card (D-283): the industry's icon on a mist square and its name, three
// numbers, and its businesses with live lights. Every industry shares the Zella Voice palette; coral only marks live.
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { Icon } from "@/Icon";
import LiveLight from "./LiveLight.jsx";
import { displayIdentity, industryIcon } from "./identity.js";

const initials = (name) => name.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();

export default function IndustrySpaceCard({ industry, onOpenIndustry, onOpenBusiness }) {
  const id = displayIdentity(industry);
  const n = (v) => (Number.isInteger(v) ? v.toLocaleString() : "Not available");
  const list = industry.business_list ?? [];
  return (
    <Card className="zv tw:gap-4 tw:py-5 tw:shadow-[var(--zella-shadow-md)]">
      <CardHeader className="tw:px-5">
        <button
          type="button"
          onClick={() => onOpenIndustry?.(industry.industry_id)}
          aria-label={`Open ${industry.name} businesses`}
          disabled={!onOpenIndustry}
          className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:text-left tw:outline-none tw:enabled:hover:text-[var(--zella-text-2)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-[var(--ring)]"
        >
          <span aria-hidden="true" className="tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)] tw:text-foreground">
            <Icon name={industryIcon(id.art)} />
          </span>
          <span className="tw:min-w-0 tw:flex-1 tw:truncate tw:text-base tw:font-semibold">{industry.name}</span>
          {onOpenIndustry ? <Icon name="chevron_right" size="sm" className="tw:text-muted-foreground" /> : null}
        </button>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4 tw:px-5">
        <dl className="tw:m-0 tw:grid tw:grid-cols-3 tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-alt)] tw:p-3">
          <div><dt className="tw:text-xs tw:text-muted-foreground">Live</dt><dd className="tw:m-0 tw:text-lg tw:font-semibold tw:tabular-nums">{n(industry.live)}</dd></div>
          <div><dt className="tw:text-xs tw:text-muted-foreground">Need you</dt><dd className={`tw:m-0 tw:text-lg tw:font-semibold tw:tabular-nums ${industry.needs_you > 0 ? "tw:text-[var(--zella-warning)]" : ""}`}>{n(industry.needs_you)}</dd></div>
          <div><dt className="tw:text-xs tw:text-muted-foreground">Answered today</dt><dd className="tw:m-0 tw:text-lg tw:font-semibold tw:tabular-nums">{n(industry.calls_today)}</dd></div>
        </dl>
        {list.length ? (
          <ul className="tw:m-0 tw:flex tw:flex-col tw:gap-1">
            {list.map((b) => (
              <li key={b.id}>
                <button type="button" onClick={() => onOpenBusiness?.(b.id)} disabled={!onOpenBusiness} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:w-full tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:px-2 tw:text-left tw:text-sm tw:outline-none tw:enabled:hover:bg-[var(--zella-nav-hover)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-[var(--ring)]">
                  <span aria-hidden="true" className="tw:grid tw:size-7 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-xs tw:font-semibold">{initials(b.name)}</span>
                  <span className="tw:min-w-0 tw:flex-1 tw:truncate">{b.name}</span>
                  <LiveLight live={b.live} label={b.live ? "Live" : "Not live"} />
                </button>
              </li>
            ))}
            {industry.businesses > list.length && (
              <li className="tw:px-2 tw:text-sm tw:text-muted-foreground">and {(industry.businesses - list.length).toLocaleString()} more</li>
            )}
          </ul>
        ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No businesses yet.</p>}
      </CardContent>
    </Card>
  );
}
