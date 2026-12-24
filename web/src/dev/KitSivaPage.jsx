// Mock-up only (24 Dec 2026): the receptionist's page built like the approved CRM pages (owner: "too much simple build it like other pages").
// From the Clients page: the summary card, the wide and narrow columns, tinted activity icons, switches in a side card. From Calendar: the tinted notice buttons.
// Approved 24 Dec 2026 ("approve", D-380). /dev/mockups/siva-page; the other tabs are KitSivaTabs.jsx. Made-up data only; nothing reads or writes the server.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
export const H = "tw:h-11", MUTED = "tw:text-muted-foreground";
export const TINT = { info: "tw:bg-[var(--zella-info-bg)] tw:text-[var(--zella-info)]", success: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]", warning: "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]", coral: "tw:bg-[var(--zella-primary-soft)] tw:text-foreground" };
export const Dot = ({ icon, tint }) => <span aria-hidden="true" className={cn("tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full", TINT[tint])}><Icon name={icon} size="sm" /></span>;
export const Act = ({ children, label }) => <CardAction className="tw:-mt-2.5 tw:-me-3"><Button variant="ghost" aria-label={label} className={cn(H, "tw:px-3")}>{children}</Button></CardAction>;
export const Title = ({ children }) => <CardTitle className="tw:text-base">{children}</CardTitle>;

const STATS = [["Calls answered", "72", "of 79 in 7 days"], ["Texts answered", "41", "8 more than last week"], ["Booked", "18", "3 more than last week"], ["Transferred", "6", "All to Maya"], ["Average call", "2 min", "Per answered call"]];
const VOICES = [["Katie", "Female", "coral"], ["Burt", "Male", "info"], ["Andrea", "Female", "success"], ["Steve", "Male", "warning"]];
const DID = [["event_available", "success", "Booked a haircut", "Leo Example, Friday at 10:30 AM", "2:06 PM"], ["phone_forwarded", "info", "Transferred to Maya", "Priya Example, color correction", "1:47 PM"], ["mail", "warning", "Took a message", "Mia Example, bridal hair at the venue", "1:20 PM"], ["event_repeat", "coral", "Rescheduled", "Dan Example, Tuesday at 5 PM", "12:58 PM"]];
const RULES = [["phone_forwarded", "info", "Transfers", "Maya, during opening hours"], ["bedtime", "coral", "After hours", "Takes a message"], ["emergency", "warning", "Emergencies", "Always on"], ["block", "coral", "Never say or do", "3 rules"]];
const ASKED = [["Do you do bridal hair at the venue?", "4 times"], ["Is there parking behind the salon?", "2 times"], ["Do you sell gift cards online?", "Once"]];

export const Frame = ({ tab, children }) => (
  <Shell current="ava" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4">
      <div><div className="tw:flex tw:items-center tw:gap-3"><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><Badge variant="outline" className="tw:gap-2 tw:bg-card"><span aria-hidden="true" className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-success)]" />Answering</Badge></div><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>AI receptionist on (555) 555-0142</p></div>
      <div className="tw:flex tw:gap-2"><Button variant="outline" className={H}><Icon name="call" size="sm" />Test call</Button><Button className={H}>Publish 2 changes</Button></div>
    </div>
    <Tabs value={tab} className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Overview", "Call rules", "Knowledge base", "Versions"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}{t === "Knowledge base" && <Badge variant="secondary" aria-label="3 unanswered questions">3</Badge>}</TabsTrigger>)}</TabsList></Tabs>
    {children}
  </Shell>
);
const Page = () => (
  <Frame tab="Overview">
    <Card className="tw:p-0"><dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:gap-y-1 tw:px-2 tw:py-4 tw:md:grid-cols-5">{STATS.map(([l, v, n]) => <div key={l} className="tw:px-4 tw:py-2"><dt className={cn("tw:text-xs", MUTED)}>{l}</dt><dd className="tw:m-0 tw:pt-1 tw:text-xl tw:font-semibold tw:tabular-nums">{v}<span className={cn("tw:block tw:pt-0.5 tw:text-xs tw:font-normal", MUTED)}>{n}</span></dd></div>)}</dl></Card>
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card><CardHeader><Title><span id="sp-voice">Voice</span></Title></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-6">
          <RadioGroup defaultValue="Katie" aria-labelledby="sp-voice" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">{VOICES.map(([v, kind, tint]) => (
            <div key={v} className="tw:flex tw:items-center tw:gap-2 tw:rounded-xl tw:border tw:border-[var(--zella-border-strong)] tw:py-2 tw:ps-4 tw:pe-2 tw:has-data-[state=checked]:border-[var(--zella-live)] tw:has-data-[state=checked]:bg-[var(--zella-primary-soft)]">
              <Label className="tw:flex tw:min-h-12 tw:flex-1 tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><RadioGroupItem value={v} /><span className={cn("tw:flex tw:size-9 tw:items-center tw:justify-center tw:rounded-full tw:text-sm tw:font-semibold", TINT[tint], tint === "coral" && "tw:bg-card")} aria-hidden="true">{v[0]}</span><span><b className="tw:block tw:font-semibold">{v}</b><span className={cn("tw:block tw:pt-1 tw:text-xs", MUTED)}>{kind}</span></span></Label>
              <Button variant="ghost" size="icon" className="tw:size-11" aria-label={`Play ${v}`}><Icon name="play_arrow" /></Button>
            </div>))}</RadioGroup>
          <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="sp-greet">Greeting</Label><Textarea id="sp-greet" rows={2} defaultValue="Thank you for calling Example Salon. This is Siva, an AI receptionist. How can I help you today?" className="tw:min-h-20" /></div>
          <div className="tw:flex tw:flex-col tw:gap-2"><span id="sp-tone" className="tw:text-sm tw:font-medium">Tone</span><Tabs defaultValue="Warm"><TabsList aria-labelledby="sp-tone" className="tw:h-auto! tw:w-full tw:max-sm:grid tw:max-sm:grid-cols-2">{["Warm", "Professional", "Upbeat", "Calm"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-10 tw:flex-1">{t}</TabsTrigger>)}</TabsList></Tabs></div>
        </CardContent></Card>
        <Card><CardHeader><Title>Activity</Title><Act>View calls</Act></CardHeader><CardContent><p className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">Today</p><ol className="tw:m-0 tw:list-none tw:p-0">{DID.map(([icon, tint, what, who, at], i) => (
          <li key={at} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)_auto] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><Dot icon={icon} tint={tint} />{i < DID.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div><p className={cn("tw:m-0 tw:text-sm", i < DID.length - 1 && "tw:pb-5")}><b className="tw:font-semibold">{what}</b><span className={cn("tw:block tw:pt-0.5", MUTED)}>{who}</span></p><span className={cn("tw:text-xs tw:leading-5 tw:tabular-nums", MUTED)}>{at}</span></li>))}</ol></CardContent></Card>
      </div>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card className="tw:gap-3"><CardHeader><Title>Answering</Title></CardHeader><CardContent>{[["Calls", 1], ["Texts", 1], ["Website chat", 0]].map(([l, on]) => <Label key={l} className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:justify-between tw:font-normal">{l}<Switch defaultChecked={Boolean(on)} /></Label>)}</CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><Title>Unanswered questions</Title><Act>View all</Act></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{ASKED.map(([q, n]) => <li key={q} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:text-sm"><span>{q}<span className={cn("tw:block tw:pt-0.5 tw:text-xs", MUTED)}>Asked {n.toLowerCase()}</span></span><Button variant="outline" className={H} aria-label={`Answer: ${q}`}>Answer</Button></li>)}</ul></CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><Title>Call rules</Title><Act label="Edit call rules">Edit</Act></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:p-0">{RULES.map(([icon, tint, l, v]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={icon} tint={tint} /><span><b className="tw:font-medium">{l}</b><span className={cn("tw:block tw:text-xs tw:pt-0.5", MUTED)}>{v}</span></span></li>)}</ul></CardContent></Card>
      </div>
    </div>
  </Frame>
);
export const SIVA_PAGE = { "siva-page": Page };
