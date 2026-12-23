// Overview: the platform numbers (owner, 20 Dec 2026: they moved here from Settings): six months of new businesses,
// new subscriptions and AI answered calls, and the data quality counts. Read only, with analytics.view (checked again
// by the server, owner-provision-business analytics_overview and data_quality). Counted from real records.
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { useAsync } from "../../settings/SettingsKit";
import { Loaded } from "../../settings/kit/SettingsParts.jsx";
import { monthLabel, qualityRows } from "./platformNumbers.js";

export default function PlatformNumbers() {
  const state = useAsync(() => Promise.all([callOwnerFunction("analytics_overview"), callOwnerFunction("data_quality")]), []);
  return (
    <div className="zv tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
      <Loaded state={state} rows={4}>{([a, q]) => (
        <>
          <Card>
            <CardHeader><CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Platform numbers</h2></CardTitle>
              <CardDescription>The last six months, counted from when each record was made. {a.businesses.total.toLocaleString("en-US")} businesses in all, {a.businesses.cancelled.toLocaleString("en-US")} canceled.</CardDescription></CardHeader>
            <CardContent>
              <Table>
                <TableHeader><TableRow><TableHead>Month</TableHead><TableHead className="tw:text-right">New businesses</TableHead><TableHead className="tw:text-right">New subscriptions</TableHead><TableHead className="tw:text-right">AI answered calls</TableHead></TableRow></TableHeader>
                <TableBody>{a.months.map((m) => (
                  <TableRow key={m.month}><TableCell>{monthLabel(m.month)}</TableCell><TableCell className="tw:text-right">{m.businesses.toLocaleString("en-US")}</TableCell>
                    <TableCell className="tw:text-right">{m.subscriptions.toLocaleString("en-US")}</TableCell><TableCell className="tw:text-right">{m.aiCalls.toLocaleString("en-US")}</TableCell></TableRow>
                ))}</TableBody>
              </Table>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Data quality</h2></CardTitle>
              <CardDescription>Each is a count of real records that need a look.</CardDescription></CardHeader>
            <CardContent className="tw:divide-y tw:divide-border">
              {qualityRows(q, a).map(([label, value]) => (
                <div key={label} className="tw:flex tw:items-center tw:justify-between tw:gap-4 tw:py-3 tw:text-sm"><span>{label}</span><span className="tw:font-medium">{value}</span></div>
              ))}
            </CardContent>
          </Card>
        </>
      )}</Loaded>
    </div>
  );
}
