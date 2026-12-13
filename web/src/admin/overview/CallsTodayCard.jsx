// "Calls today by industry", laid out like the shadcn UI Kit's Earning Reports card (D-283): the busiest industry in
// midnight, the others in medium grey, and a strip of four figures under the chart. data: callsByIndustry() or null when the
// industry read isn't current; status: the section's words while it loads or after a failed read. A failed read never
// shows as "no calls" (UX-1). strip: [{ label, value, note }] with values already in words when unknown.
import { Bar, BarChart, CartesianGrid, Cell, XAxis } from "recharts";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { ChartContainer, ChartTooltip, ChartTooltipContent } from "@/components/ui/chart";

const CONFIG = { calls: { label: "Calls", color: "var(--primary)" } };
// the other industries: a medium grey of at least 3:1 on the card (WCAG 1.4.11; owner, 13 Dec 2026)
const QUIET = "var(--zella-border-strong)";

export default function CallsTodayCard({ data, status, strip = [] }) {
  const busiest = data?.slices?.[0] ?? null;
  return (
    <Card className="zv tw:h-full tw:gap-4 tw:shadow-[var(--zella-shadow-md)]">
      <CardHeader>
        <CardTitle className="tw:text-base"><h2 className="tw:text-base tw:font-semibold">Calls today by industry</h2></CardTitle>
        <CardDescription>Answered calls, each business on its own day</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-4">
        {status ? <p className="tw:text-sm tw:text-muted-foreground" role="status">{status}</p>
          : !data ? <p className="tw:text-sm tw:text-muted-foreground" role="status">Not available: the latest refresh failed.</p>
          : (
            <>
              <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
                <div>
                  <span className="tw:font-[family-name:var(--zella-display,var(--zella-font))] tw:text-[28px] tw:font-semibold tw:tabular-nums">{data.total.toLocaleString()}</span>
                  <p className="tw:text-sm tw:text-muted-foreground">calls answered today</p>
                </div>
                {busiest ? (
                  <div className="tw:text-right">
                    <p className="tw:text-sm tw:text-muted-foreground">Busiest: {busiest.label}</p>
                    <p className="tw:font-semibold tw:tabular-nums">{busiest.calls.toLocaleString()} calls</p>
                  </div>
                ) : null}
              </div>
              {data.total === 0 ? <p className="tw:text-sm tw:text-muted-foreground">No calls answered yet today.</p> : (
                <>
                  <ChartContainer config={CONFIG} className="tw:aspect-auto tw:min-h-44 tw:w-full" aria-hidden="true">
                    <BarChart data={data.slices} margin={{ left: 0, right: 0, top: 4 }}>
                      <CartesianGrid vertical={false} strokeDasharray="3 3" />
                      <XAxis dataKey="label" tickLine={false} axisLine={false} tickMargin={10} interval="preserveStartEnd" minTickGap={8} tickFormatter={(v) => (v.length > 10 ? `${v.slice(0, 9)}…` : v)} />
                      <ChartTooltip cursor={false} content={<ChartTooltipContent hideLabel />} />
                      <Bar dataKey="calls" radius={6} maxBarSize={44} isAnimationActive={false}>
                        {data.slices.map((s, i) => <Cell key={s.key} fill={i === 0 ? "var(--primary)" : QUIET} />)}
                      </Bar>
                    </BarChart>
                  </ChartContainer>
                  <ul className="tw:sr-only" aria-label="Calls today by industry">
                    {data.slices.map((s) => <li key={s.key}>{s.label}: {s.calls} calls, {s.share}%</li>)}
                  </ul>
                </>
              )}
            </>
          )}
      </CardContent>
      {strip.length ? (
        <dl className="tw:-mb-6 tw:grid tw:grid-cols-2 tw:border-t tw:border-border tw:xl:grid-cols-4">
          {strip.map((s, i) => (
            <div key={s.label} className={`tw:flex tw:flex-col tw:gap-1 tw:px-6 tw:py-4 ${i % 2 === 0 ? "tw:border-e tw:border-border" : ""} ${i < 2 ? "tw:border-b tw:border-border tw:xl:border-b-0" : ""} ${i === 1 ? "tw:xl:border-e" : ""}`}>
              <dt className="tw:text-sm tw:text-muted-foreground">{s.label}</dt>
              <dd className="tw:m-0 tw:text-lg tw:font-semibold tw:tabular-nums">{s.value}</dd>
              {s.note ? <dd className="tw:m-0 tw:text-xs tw:text-muted-foreground">{s.note}</dd> : null}
            </div>
          ))}
        </dl>
      ) : null}
    </Card>
  );
}
