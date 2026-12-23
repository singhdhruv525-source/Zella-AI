// The Providers page's budget and cost history cards (owner, 16 Dec 2026: "add everything"). Money is for the two
// Zella Voice owners only: the server refuses everyone else and these cards then don't show. Budgets warn at 80% and
// 100% through Zella Voice's alerts (zella_provider_budget_check, sql/zella_provider_budgets.sql).
import { useState } from "react";
import { Bar, BarChart, CartesianGrid, XAxis, YAxis } from "recharts";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { ChartContainer, ChartTooltip, ChartTooltipContent } from "@/components/ui/chart";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { callOwnerFunction } from "../wizard/api";
import { budgetWords, costSeries } from "./providers.js";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
// one series: the brand's primary (midnight), as the overview's calls chart
const CONFIG = { dollars: { label: "Cost", color: "var(--primary)" } };
const usd = (v) => new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" }).format(v);

export function BudgetCard({ p, budgets, onSaved }) {
  const b = budgetWords(p.key, budgets);
  const [amount, setAmount] = useState(b ? (b.monthlyCents / 100).toFixed(2) : "");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState("");
  const save = async (remove = false) => {
    const dollars = amount.trim().replace(/[$,]/g, "");
    if (!remove && !/^\d+(\.\d{1,2})?$/.test(dollars)) { setMsg("Enter the budget in dollars, like 300 or 300.50. Nothing was saved."); return; }
    setBusy(true); setMsg("");
    try {
      await callOwnerFunction("provider_budget_set", { provider: p.key, monthlyCents: remove ? null : Math.round(Number(dollars) * 100) });
      setMsg(remove ? "Budget removed. Recorded in Audit logs." : "Saved. You'll get an alert at 80% and 100%. Recorded in Audit logs.");
      if (remove) setAmount("");
      onSaved?.();
    } catch (e) { setMsg(e?.message || "Not saved. Try again."); }
    finally { setBusy(false); }
  };
  return (
    <Card>
      <CardHeader><H2>Monthly budget</H2><CardDescription>Owners only. An alert comes at 80% and at 100% of it.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {b ? <div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-sm"><span>{b.text}</span><StatusBadge tone={b.tone}>{b.tone === "danger" ? "Over" : b.tone === "warning" ? "Near" : "Within"}</StatusBadge></div>
          : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No budget set.</p>}
        <fieldset disabled={busy} className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:border-0 tw:p-0">
          <Label htmlFor={`budget-${p.key}`}>Budget a month, in dollars</Label>
          <Input id={`budget-${p.key}`} inputMode="decimal" placeholder="$0.00" value={amount} onChange={(e) => setAmount(e.target.value)} className="tw:min-h-[var(--zella-tap-min)]" />
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => save(false)}>{busy ? "Saving" : b ? "Update budget" : "Set budget"}</Button>
            {b && <Button variant="ghost" className="tw:min-h-[var(--zella-tap-min)]" onClick={() => save(true)}>Remove</Button>}
          </div>
        </fieldset>
        {msg && <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{msg}</p>}
      </CardContent>
    </Card>
  );
}

export function CostHistoryCard({ p, history }) {
  const series = costSeries(p.key, history);
  const any = series.some((s) => s.dollars > 0);
  return (
    <Card>
      <CardHeader>
        <H2>Cost, last 6 months</H2>
        <CardDescription>Owners only. From the voice estimates and the bills typed in{p.key === "stripe" ? "; Stripe's fees are read for this month only" : ""}.</CardDescription>
      </CardHeader>
      <CardContent>
        {!any ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No cost recorded for {p.name} in the last 6 months.</p> : (
          <>
            <ChartContainer config={CONFIG} className="tw:aspect-auto tw:h-44 tw:w-full" aria-hidden="true">
              <BarChart data={series} margin={{ left: 0, right: 0, top: 4 }}>
                <CartesianGrid vertical={false} strokeDasharray="3 3" />
                <XAxis dataKey="month" tickLine={false} axisLine={false} tickMargin={10} />
                <YAxis tickLine={false} axisLine={false} width={56} tickFormatter={(v) => usd(v).replace(/\.00$/, "")} />
                <ChartTooltip cursor={false} content={<ChartTooltipContent formatter={(v) => usd(Number(v))} />} />
                <Bar dataKey="dollars" fill="var(--color-dollars)" radius={[4, 4, 0, 0]} maxBarSize={36} isAnimationActive={false} />
              </BarChart>
            </ChartContainer>
            <ul aria-label={`${p.name} cost by month`} className="tw:m-0 tw:mt-3 tw:grid tw:list-none tw:grid-cols-3 tw:gap-x-4 tw:gap-y-1 tw:p-0 tw:text-sm tw:sm:grid-cols-6">
              {series.map((s) => <li key={s.month} className="tw:flex tw:flex-col"><span className="tw:text-muted-foreground">{s.month}</span><span className="tw:tabular-nums">{usd(s.dollars)}</span></li>)}
            </ul>
          </>
        )}
      </CardContent>
    </Card>
  );
}
