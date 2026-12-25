// The share of calls the AI receptionists handled in the last 30 days, laid out like the shadcn UI Kit's Tickets card
// (a ring and three rows, D-283). calls and aiCalls come from overview_data; when either is unknown the ring says so
// in words, never 0% (UX-1). answering: receptionists that answered a call in 7 days, or null. loading: the first
// read hasn't answered yet, so the unknown values show "…" and not "Not available".
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Icon } from "@/Icon";
import { aiSharePct } from "./aiShare.js";

export default function AiShareCard({ calls, aiCalls, answering, show, loading = false }) {
  const known = typeof calls === "number" && typeof aiCalls === "number";
  const pct = aiSharePct(calls, aiCalls);
  const r = 46, c = 2 * Math.PI * r;
  return (
    <Card className="zv tw:h-full tw:shadow-[var(--zella-shadow-md)]">
      <CardHeader>
        <CardTitle className="tw:text-base"><h2 className="tw:text-base tw:font-semibold">AI receptionists</h2></CardTitle>
        <CardDescription>Calls they handled, last 30 days</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-4">
        <div className="tw:grid tw:place-items-center">
          <svg width="150" height="150" viewBox="0 0 120 120" role="img" aria-label={pct === null ? (known ? "No calls yet, so no share handled by AI receptionists" : loading ? "Loading the share handled by AI receptionists" : "Share handled by AI receptionists not available") : `${pct}% of calls handled by AI receptionists`}>
            <circle cx="60" cy="60" r={r} fill="none" stroke="var(--zella-subtle)" strokeWidth="12" />
            {pct !== null ? <circle cx="60" cy="60" r={r} fill="none" stroke="var(--zella-primary)" strokeWidth="12" strokeLinecap="round" strokeDasharray={`${(c * pct) / 100} ${c}`} transform="rotate(-90 60 60)" /> : null}
            <text x="60" y="55" textAnchor="middle" fontSize="10" fill="var(--zella-text-secondary)">Handled by AI</text>
            <text x="60" y="72" textAnchor="middle" fontSize={pct === null ? 11 : 18} fontWeight="600" fill="var(--zella-text)">{pct === null ? (known ? "No calls yet" : loading ? "…" : "Not available") : `${pct}%`}</text>
          </svg>
        </div>
        <dl className="tw:m-0">
          {[["call", "Calls, last 30 days", show(calls)], ["smart_toy", "Handled by AI", show(aiCalls)], ["record_voice_over", "Answered a call in 7 days", typeof answering === "number" ? answering.toLocaleString() : loading ? "…" : "Not available"]].map(([icon, label, value]) => (
            <div key={label} className="tw:flex tw:items-center tw:gap-3 tw:border-t tw:border-border tw:py-3">
              <span aria-hidden="true" className="tw:grid tw:size-8 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span>
              <dt className="tw:flex-1 tw:text-sm tw:text-muted-foreground">{label}</dt>
              <dd className="tw:m-0 tw:font-semibold tw:tabular-nums">{value}</dd>
            </div>
          ))}
        </dl>
      </CardContent>
    </Card>
  );
}
