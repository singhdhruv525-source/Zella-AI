// "Calls today by industry", laid out like the shadcn UI Kit CRM dashboard's "Leads by source" card (D-281).
// data: callsByIndustry() or null when the industry read isn't current; status: the section's words while it loads
// or after a failed read (OwnerOverview readState). A failed read never shows as "no calls" (UX-1).
import { Label, Pie, PieChart } from "recharts";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { ChartContainer, ChartTooltip, ChartTooltipContent } from "@/components/ui/chart";

const SHADES = [100, 70, 48, 30, 16];
const shade = (i) => (i === 0 ? "var(--primary)" : `color-mix(in oklab, var(--primary) ${SHADES[i] ?? 12}%, transparent)`);

export default function CallsByIndustry({ data, status }) {
  const config = Object.fromEntries((data?.slices ?? []).map((s, i) => [s.key, { label: s.label, color: shade(i) }]));
  return (
    <Card className="zv tw:flex tw:flex-col tw:rounded-[var(--zella-radius-lg)] tw:shadow-[var(--zella-shadow-md)]">
      <CardHeader>
        <CardTitle className="tw:text-lg">Calls today by industry</CardTitle>
        <CardDescription>Answered calls, each business on its own day</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-4">
        {status ? <p className="tw:text-sm tw:text-muted-foreground" role="status">{status}</p>
          : !data ? <p className="tw:text-sm tw:text-muted-foreground" role="status">Not available: the latest refresh failed.</p>
          : data.total === 0 ? <p className="tw:text-sm tw:text-muted-foreground">No calls answered yet today.</p>
          : (
            <>
              <ChartContainer config={config} className="tw:mx-auto tw:aspect-square tw:max-h-[200px] tw:w-full" aria-hidden="true">
                <PieChart>
                  <ChartTooltip cursor={false} content={<ChartTooltipContent hideLabel />} />
                  <Pie data={data.slices.map((s) => ({ ...s, fill: `var(--color-${s.key})` }))} dataKey="calls" nameKey="key" innerRadius={58} strokeWidth={4} isAnimationActive={false}>
                    <Label content={({ viewBox }) => (viewBox && "cx" in viewBox ? (
                      <text x={viewBox.cx} y={viewBox.cy} textAnchor="middle" dominantBaseline="middle">
                        <tspan x={viewBox.cx} y={(viewBox.cy || 0) - 10} className="tw:fill-muted-foreground tw:text-sm">Calls</tspan>
                        <tspan x={viewBox.cx} y={(viewBox.cy || 0) + 14} className="tw:fill-foreground tw:text-2xl tw:font-bold">{data.total.toLocaleString()}</tspan>
                      </text>
                    ) : null)} />
                  </Pie>
                </PieChart>
              </ChartContainer>
              <ul className="tw:flex tw:flex-col tw:gap-2" aria-label="Calls today by industry">
                {data.slices.map((s, i) => (
                  <li key={s.key} className="tw:flex tw:items-center tw:gap-2 tw:text-sm">
                    <span aria-hidden="true" className="tw:size-2.5 tw:shrink-0 tw:rounded-full" style={{ background: shade(i) }} />
                    <span className="tw:min-w-0 tw:flex-1 tw:truncate">{s.label}</span>
                    <span className="tw:font-semibold tw:tabular-nums">{s.calls.toLocaleString()}</span>
                    <span className="tw:w-10 tw:text-right tw:tabular-nums tw:text-muted-foreground">{s.share}%</span>
                  </li>
                ))}
              </ul>
            </>
          )}
      </CardContent>
    </Card>
  );
}
