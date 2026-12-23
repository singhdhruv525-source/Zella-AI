// Development only: the admin Overview mock-up built from the owner's shadcn UI Kit CRM dashboard (shadcnuikit.com,
// "CRM Dashboard": Performance overview, Tasks, Sales pipeline, Leads by source, Leads table), with Zella Voice
// content and tokens. All figures and names are examples. Rendered at /dev/mockups/overview-kit.
import { useMemo, useState } from "react";
import { Label, Pie, PieChart } from "recharts";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { ChartContainer, ChartTooltip, ChartTooltipContent } from "@/components/ui/chart";
import { Progress } from "@/components/ui/progress";
import { DataTable } from "@/components/zv/DataTable.jsx";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";

const CARD = "zv tw:rounded-[var(--zella-radius-lg)] tw:shadow-[var(--zella-shadow-md)]";

const METRICS = [
  { label: "Live businesses", value: "53", change: "+2 this week", up: true },
  { label: "Calls, last 30 days", value: "8,412", change: "+6.1%", up: true },
  { label: "Answered by the AI receptionist", value: "96%", change: "-0.4%", up: false },
];

function Change({ change, up }) {
  return (
    <span className={cn(
      "tw:inline-flex tw:items-center tw:gap-1 tw:rounded-full tw:border tw:px-2 tw:py-0.5 tw:text-xs tw:font-medium tw:tabular-nums",
      up ? "tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"
        : "tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]",
    )}>
      <Icon name={up ? "arrow_upward" : "arrow_downward"} className="tw:text-[12px]" />
      {change}
    </span>
  );
}

function Performance() {
  const goLive = 68;
  return (
    <Card className={CARD}>
      <CardHeader>
        <CardTitle className="tw:text-lg">Platform at a glance</CardTitle>
        <CardDescription>Nov 14 to Dec 13, 2026</CardDescription>
        <CardAction><Button variant="ghost" size="icon" aria-label="More about these figures"><Icon name="more_vert" size="sm" /></Button></CardAction>
      </CardHeader>
      <CardContent className="tw:px-6">
        <div className="tw:grid tw:border-t tw:border-border tw:sm:grid-cols-2 tw:xl:grid-cols-4">
          <div className="tw:flex tw:flex-col tw:gap-2 tw:border-b tw:border-border tw:py-4 tw:sm:border-e tw:sm:pe-6 tw:xl:border-b-0">
            <p className="tw:text-sm tw:text-muted-foreground">Setups going live this month</p>
            <div className="tw:flex tw:items-center tw:gap-3">
              <span className="tw:font-[family-name:var(--zella-display,var(--zella-font))] tw:text-2xl tw:font-bold tw:tabular-nums">{goLive}%</span>
              <span className="tw:text-xs tw:text-muted-foreground">17 of 25 planned</span>
            </div>
            <Progress value={goLive} aria-label="Setups going live this month" className="tw:h-1.5 tw:bg-muted" />
          </div>
          {METRICS.map((m, i) => (
            <div key={m.label} className={cn("tw:flex tw:flex-col tw:gap-2 tw:py-4 tw:sm:ps-6", i < 2 && "tw:border-b tw:border-border tw:xl:border-b-0", i !== 2 && "tw:sm:border-e")}>
              <p className="tw:text-sm tw:text-muted-foreground">{m.label}</p>
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
                <span className="tw:font-[family-name:var(--zella-display,var(--zella-font))] tw:text-2xl tw:font-bold tw:tabular-nums">{m.value}</span>
                <Change change={m.change} up={m.up} />
              </div>
            </div>
          ))}
        </div>
      </CardContent>
    </Card>
  );
}

const CALLS = [
  { key: "dental", label: "Dental", calls: 2140 },
  { key: "plumbing", label: "Plumbing", calls: 1810 },
  { key: "salon", label: "Beauty & Salon", calls: 1630 },
  { key: "other", label: "Other industries", calls: 2832 },
];
const CHART = {
  dental: { label: "Dental", color: "var(--primary)" },
  plumbing: { label: "Plumbing", color: "color-mix(in oklab, var(--primary) 65%, transparent)" },
  salon: { label: "Beauty & Salon", color: "color-mix(in oklab, var(--primary) 40%, transparent)" },
  other: { label: "Other industries", color: "color-mix(in oklab, var(--primary) 18%, transparent)" },
};

function CallsByIndustry() {
  const total = useMemo(() => CALLS.reduce((a, c) => a + c.calls, 0), []);
  const data = CALLS.map((c) => ({ ...c, fill: `var(--color-${c.key})` }));
  return (
    <Card className={cn(CARD, "tw:flex tw:flex-col")}>
      <CardHeader>
        <CardTitle className="tw:text-lg">Calls by industry</CardTitle>
        <CardDescription>Last 30 days</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-4">
        <ChartContainer config={CHART} className="tw:mx-auto tw:aspect-square tw:max-h-[220px] tw:w-full">
          <PieChart>
            <ChartTooltip cursor={false} content={<ChartTooltipContent hideLabel />} />
            <Pie data={data} dataKey="calls" nameKey="key" innerRadius={62} strokeWidth={4} isAnimationActive={false}>
              <Label content={({ viewBox }) => viewBox && "cx" in viewBox ? (
                <text x={viewBox.cx} y={viewBox.cy} textAnchor="middle" dominantBaseline="middle">
                  <tspan x={viewBox.cx} y={(viewBox.cy || 0) - 10} className="tw:fill-muted-foreground tw:text-sm">Calls</tspan>
                  <tspan x={viewBox.cx} y={(viewBox.cy || 0) + 14} className="tw:fill-foreground tw:text-2xl tw:font-bold">{total.toLocaleString("en-US")}</tspan>
                </text>
              ) : null} />
            </Pie>
          </PieChart>
        </ChartContainer>
        <ul className="tw:flex tw:flex-col tw:gap-2">
          {CALLS.map((c) => (
            <li key={c.key} className="tw:flex tw:items-center tw:gap-2 tw:text-sm">
              <span aria-hidden="true" className="tw:size-2.5 tw:rounded-full" style={{ background: CHART[c.key].color }} />
              <span className="tw:flex-1">{c.label}</span>
              <span className="tw:tabular-nums tw:font-semibold">{c.calls.toLocaleString("en-US")}</span>
              <span className="tw:w-10 tw:text-right tw:tabular-nums tw:text-muted-foreground">{Math.round((c.calls / total) * 100)}%</span>
            </li>
          ))}
        </ul>
      </CardContent>
    </Card>
  );
}

const NEEDS = [
  { id: 1, name: "Example Dental Studio", why: "Blocked from going live: no transfer number", tone: "danger", level: "Urgent", due: "Today", action: "Finish setup" },
  { id: 2, name: "Example Plumbing Co", why: "Forwarded number not verified by a test call", tone: "warning", level: "High", due: "Today", action: "Verify number" },
  { id: 3, name: "Example Bistro", why: "Payment overdue 9 days", tone: "warning", level: "High", due: "Tomorrow", action: "Open billing" },
  { id: 4, name: "Example Salon", why: "Owner is canceling on Jan 31", tone: "info", level: "Normal", due: "Dec 20", action: "See details" },
];

function NeedsYou() {
  return (
    <Card className={CARD}>
      <CardHeader>
        <CardTitle className="tw:text-lg">Needs you</CardTitle>
        <CardDescription>Fix these first. Each opens the business on the right step.</CardDescription>
        <CardAction><StatusBadge tone="danger">{NEEDS.length} open</StatusBadge></CardAction>
      </CardHeader>
      <CardContent>
        <ul className="tw:flex tw:flex-col">
          {NEEDS.map((n) => (
            <li key={n.id} className="tw:flex tw:items-start tw:gap-3 tw:border-t tw:border-border tw:py-3 tw:first:border-t-0">
              <span aria-hidden="true" className={cn("tw:mt-2 tw:size-2 tw:shrink-0 tw:rounded-full",
                n.tone === "danger" ? "tw:bg-[var(--zella-danger)]" : n.tone === "warning" ? "tw:bg-[var(--zella-warning)]" : "tw:bg-[var(--zella-info)]")} />
              <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-0.5">
                <span className="tw:font-semibold">{n.name}</span>
                <span className="tw:text-sm tw:text-muted-foreground">{n.why}</span>
                <span className="tw:text-xs tw:text-muted-foreground">{n.level}, due {n.due}</span>
              </span>
              <Button variant="outline" size="sm" className="tw:min-h-[var(--zella-tap-min)] tw:shrink-0">{n.action}</Button>
            </li>
          ))}
        </ul>
      </CardContent>
    </Card>
  );
}

const STAGES = [
  { label: "Created", count: 9, note: "Owner invited" },
  { label: "Number ready", count: 7, note: "New number or forwarding verified" },
  { label: "Receptionist set up", count: 6, note: "Hours, services and knowledge in" },
  { label: "Test call passed", count: 3, note: "Waiting for owner sign off" },
  { label: "Live", count: 53, note: "Answering calls" },
];

function SetupPipeline() {
  const max = Math.max(...STAGES.map((s) => s.count));
  return (
    <Card className={CARD}>
      <CardHeader>
        <CardTitle className="tw:text-lg">Setup pipeline</CardTitle>
        <CardDescription>Where every business is on its way to going live</CardDescription>
      </CardHeader>
      <CardContent>
        <ul className="tw:flex tw:flex-col tw:gap-4">
          {STAGES.map((s, i) => (
            <li key={s.label} className="tw:flex tw:items-center tw:gap-3">
              <span aria-hidden="true" className="tw:size-2.5 tw:shrink-0 tw:rounded-full" style={{ background: `color-mix(in oklab, var(--primary) ${25 + i * 18}%, transparent)` }} />
              <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col">
                <span className="tw:font-semibold">{s.label}</span>
                <span className="tw:text-sm tw:text-muted-foreground">{s.note}</span>
              </span>
              <span className="tw:hidden tw:h-1.5 tw:w-24 tw:overflow-hidden tw:rounded-full tw:bg-muted tw:sm:block" aria-hidden="true">
                <span className="tw:block tw:h-full tw:rounded-full tw:bg-primary" style={{ width: `${(s.count / max) * 100}%` }} />
              </span>
              <span className="tw:w-8 tw:text-right tw:font-semibold tw:tabular-nums">{s.count}</span>
            </li>
          ))}
        </ul>
      </CardContent>
    </Card>
  );
}

const NEWEST = [
  { id: 1, name: "Example Pet Clinic", owner: "Dana Ortiz", industry: "Pet Care & Veterinary", stage: "Number ready", tone: "info", added: "Dec 13" },
  { id: 2, name: "Example Law Office", owner: "Chris Wong", industry: "Legal", stage: "Waiting for legal review", tone: "warning", added: "Dec 12" },
  { id: 3, name: "Example Spa", owner: "Taylor Reed", industry: "Spa & Wellness", stage: "Live", tone: "success", added: "Dec 11" },
  { id: 4, name: "Example Electric", owner: "Jamie Fox", industry: "Electrical", stage: "Created", tone: "neutral", added: "Dec 11" },
];

function Newest() {
  const [sort, setSort] = useState({ column: "added", dir: "desc" });
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-3">
      <div className="tw:flex tw:items-center tw:justify-between tw:gap-3">
        <h2 className="tw:text-lg tw:font-semibold">Newest businesses</h2>
        <Button variant="outline" size="sm" className="tw:min-h-[var(--zella-tap-min)]">See all businesses</Button>
      </div>
      <DataTable
        label="Newest businesses"
        columns={[
          { key: "name", label: "Business", sortable: true, render: (r) => <span className="tw:flex tw:flex-col"><span className="tw:font-semibold">{r.name}</span><span className="tw:text-sm tw:text-muted-foreground">{r.owner}</span></span> },
          { key: "industry", label: "Industry" },
          { key: "stage", label: "Setup", render: (r) => <StatusBadge tone={r.tone}>{r.stage}</StatusBadge> },
          { key: "added", label: "Added", sortable: true },
        ]}
        rows={NEWEST}
        total={NEWEST.length}
        page={1}
        pageSize={25}
        sort={sort}
        onSort={setSort}
        rowActions={() => <Button variant="ghost" size="icon" aria-label="Open business"><Icon name="chevron_right" size="sm" /></Button>}
      />
    </div>
  );
}

export function KitOverview({ Spaces }) {
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-6">
      <PageHeader title="Overview" summary="What needs you right now across every business on Zella Voice. Figures are examples." action={{ label: "Add a business", icon: "add" }} />
      <Performance />
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-2 tw:xl:grid-cols-3">
        <NeedsYou />
        <SetupPipeline />
        <CallsByIndustry />
      </div>
      <Newest />
      {Spaces ? <Spaces /> : null}
    </div>
  );
}
