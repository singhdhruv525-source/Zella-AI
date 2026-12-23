// The welcome before step 1 (D-324): a look at what Zella Voice does, with made up customers only (BIZ-9: no demo data
// is ever loaded into production; this page reads nothing and saves nothing). From the approved mock-up (D-333).
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { TopBar, TAP } from "./SignupFrame";
import { RECEPTIONIST } from "../receptionistName";

const ROWS = [["Jamie Example", "Water heater, leaking", "Booked Tue 9:00 AM", "success", "Booked"],
  ["Taylor Example", "Quote for a bathroom", "Call back today", "warning", "Call back"],
  ["Morgan Example", "Clogged kitchen drain", "Urgent, sent to on call", "danger", "Urgent"]];
const NUMBERS = [["Calls answered today", "14"], [`Booked by ${RECEPTIONIST}`, "6"], ["Waiting for a call back", "2"]];

export function SignupWelcome({ go }) {
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <TopBar step="welcome" />
      <main className="zv-step-in tw:mx-auto tw:max-w-[1152px] tw:px-4 tw:pb-12 tw:pt-8 tw:lg:px-6 tw:lg:pt-10">
        <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
          <div>
            <StatusBadge tone="info">Sample data</StatusBadge>
            <h1 className="tw:mt-2 tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">Meet {RECEPTIONIST}, your AI receptionist</h1>
            <p className="tw:mt-1 tw:text-muted-foreground">This is what your day looks like with Zella Voice. The customers here are made up.</p>
          </div>
          <div className="tw:flex tw:gap-2">
            <Button variant="outline" className={TAP} asChild><a href="/app">Sign in</a></Button>
            <Button className={TAP} onClick={() => go("account")}>Get started<Icon name="arrow_forward" size="sm" /></Button>
          </div>
        </div>
        <div className="tw:grid tw:gap-4">
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-3">
            {NUMBERS.map(([l, v]) => (
              <Card key={l} className="tw:gap-1 tw:py-4 tw:shadow-none"><CardContent><div className="tw:text-sm tw:text-muted-foreground">{l}</div><div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v}</div></CardContent></Card>
            ))}
          </div>
          <Card className="tw:shadow-none">
            <CardHeader><CardTitle>Today's calls</CardTitle><CardDescription>Every call {RECEPTIONIST} answered, and what happened.</CardDescription></CardHeader>
            <CardContent className="tw:divide-y tw:divide-border">
              {ROWS.map(([who, what, did, tone, word]) => (
                <div key={who} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-3">
                  <div><div className="tw:font-medium">{who}</div><div className="tw:text-sm tw:text-muted-foreground">{what}</div></div>
                  <div className="tw:flex tw:items-center tw:gap-2"><span className="tw:text-sm">{did}</span><StatusBadge tone={tone}>{word}</StatusBadge></div>
                </div>
              ))}
            </CardContent>
          </Card>
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-3">
            {[["support_agent", "Every call answered", "Day and night, in English or Spanish."], ["event_available", "Bookings straight in", `${RECEPTIONIST} books into your calendar while the caller is on the line.`],
              ["verified", "Live after a quick review", "Zella Voice checks every new business. It usually takes about 10 minutes."]].map(([icon, t, d]) => (
              <div key={t} className="tw:flex tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4">
                <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} size="sm" /></span>
                <span><span className="tw:block tw:font-semibold">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
              </div>
            ))}
          </div>
        </div>
      </main>
    </div>
  );
}
