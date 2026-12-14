// Mock-up only: Providers, its own sidebar item (owner, 14 Dec 2026: "make a providers tab in side bar not in settings"; owner, 14 Dec 2026, D-293: "everything for what we are using external software we
// should be able to control from our dashboard"). Example data only; no key is ever shown, only Connected or Not connected.
//   /dev/mockups/providers        every outside service on one page: what it does for Zella Voice, health, this month's
//                                 cost, what needs the owner
//   /dev/mockups/provider-telnyx  one service: status, what the dashboard controls, spend, keys (as Connected), history
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { Facts, H2 } from "./KitBusinessTabs2.jsx";

const PROVIDERS = [
  ["call", "Telnyx", "Phone numbers and texts", "Connected", "success", "$4.00", "Texting registration: 1 waiting"],
  ["support_agent", "Vapi", "The AI receptionist on every call", "Connected", "success", "$212.40", ""],
  ["record_voice_over", "Cartesia", "Voices (6 offered)", "Connected", "success", "$18.20", ""],
  ["graphic_eq", "ElevenLabs", "Voices", "Not connected", "neutral", "None", "Key not added"],
  ["payments", "Stripe", "Plans, payments and refunds", "Connected", "success", "Fees $96.30", ""],
  ["mail", "Resend", "Emails from Zella Voice and each business", "Needs attention", "warning", "$20.00", "1 domain not verified"],
  ["account_tree", "n8n", "Background work: texts, calls back, reminders", "Connected", "success", "$50.00", ""],
  ["calendar_month", "Google Calendar", "Businesses' calendars", "Connected", "success", "None", ""],
  ["calendar_month", "Microsoft Outlook", "Businesses' calendars", "Not connected", "neutral", "None", "App not registered"],
  ["campaign", "Meta", "Lead forms and WhatsApp", "Not connected", "neutral", "None", "App review not done"],
];

export function KitProviders() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div><h1 className="tw:m-0 tw:text-xl tw:font-semibold">Providers</h1>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Every outside service Zella Voice uses, run from here. Keys stay in Supabase and only show as Connected.</p></div>
        <Button variant="outline"><Icon name="refresh" size="sm" /> Check all now</Button>
      </div>
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-3">
        {[["Connected", "7 of 10"], ["Needs you", "3"], ["This month so far", "$400.90"]].map(([k, v]) => (
          <Card key={k} className="tw:gap-1 tw:px-6"><div className="tw:text-sm tw:text-muted-foreground">{k}</div><div className="tw:text-2xl tw:font-semibold">{v}</div></Card>
        ))}
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:p-0">
          {PROVIDERS.map(([icon, name, what, status, tone, cost, needs]) => (
            <li key={name} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-4">
              <span className="tw:flex tw:size-10 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
              <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{what}</div></div>
              <div className="tw:w-36 tw:text-sm"><div className="tw:text-muted-foreground">This month</div><div className="tw:tabular-nums">{cost}</div></div>
              <div className="tw:flex tw:w-56 tw:flex-col tw:items-start tw:gap-1">
                <StatusBadge tone={tone}>{status}</StatusBadge>
                {needs && <span className="tw:text-sm tw:text-muted-foreground">{needs}</span>}
              </div>
              <Button variant="outline" size="sm">Open</Button>
            </li>
          ))}
        </ul>
      </Card>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Costs are read from each service where it reports them; otherwise from Zella Voice's own records. Each business's share is on its Billing tab.</p>
    </div>
  );
}

const CONTROLS = [
  ["Phone numbers", "Search, ask to buy, approve, release. 12 numbers, 1 order waiting", "Open Numbers"],
  ["Messaging profiles", "One per business: US only, STOP and START replies with the business's name. 9 ready, 1 not made", "Open list"],
  ["Daily spend cap", "$6.00 a day, set from the plans (approved by you on 14 Dec 2026)", "Change"],
  ["Texting registration (10DLC)", "Brands and campaigns per business. 7 approved, 1 waiting, 2 not sent", "Open list"],
  ["Setup test calls", "From Zella Voice's test line, +1 (315) 916 1886", "Open"],
];

export function KitProviderTelnyx() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:flex tw:items-center tw:gap-3">
          <span className="tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name="call" /></span>
          <div><h1 className="tw:m-0 tw:text-xl tw:font-semibold">Telnyx</h1><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Phone numbers and texts for every business</p></div>
        </div>
        <div className="tw:flex tw:gap-2"><StatusBadge tone="success">Connected</StatusBadge><Button variant="outline" size="sm"><Icon name="refresh" size="sm" /> Check now</Button></div>
      </div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
        <Card>
          <CardHeader><H2>What the dashboard controls</H2><CardDescription>Every change is recorded; spending changes and switches need the other owner.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:divide-y">
            {CONTROLS.map(([t, d, a]) => (
              <div key={t} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3 tw:first:pt-0">
                <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{t}</div><div className="tw:text-sm tw:text-muted-foreground">{d}</div></div>
                <Button variant="outline" size="sm">{a}</Button>
              </div>
            ))}
          </CardContent>
        </Card>
        <div className="tw:flex tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><H2>Connection</H2><CardDescription>Checked by asking Telnyx; the key is never shown.</CardDescription></CardHeader>
            <CardContent><Facts rows={[["Telnyx key", "Connected"], ["Account", "Level 2 verified"], ["Last check", "2 minutes ago, answered in 180 ms"], ["Number ordering", "On"]]} /></CardContent>
          </Card>
          <Card>
            <CardHeader><H2>This month</H2><CardAction><Button variant="ghost" size="sm">By business</Button></CardAction></CardHeader>
            <CardContent><Facts rows={[["Numbers", "$12.00"], ["Texts", "$3.10"], ["Registration fees", "Shown by Telnyx"]]} /></CardContent>
          </Card>
        </div>
      </div>
      <Card>
        <CardHeader><H2>History</H2><CardDescription>What changed at Telnyx from the dashboard, and who did it.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
          {[["Today 10:42 AM", "Sam Lee asked to buy (415) 555 0142 for Example Rivera Plumbing"], ["Today 10:51 AM", "You approved it; bought and assigned"],
            ["Today 10:52 AM", "Messaging profile made for Example Rivera Plumbing; its number put on it"], ["Yesterday", "Daily spend cap raised to $6.00 (you approved)"]].map(([at, what]) => (
            <div key={at + what} className="tw:flex tw:gap-4 tw:py-2 tw:first:pt-0"><span className="tw:w-32 tw:shrink-0 tw:text-muted-foreground">{at}</span><span>{what}</span></div>
          ))}
        </CardContent>
      </Card>
    </div>
  );
}
