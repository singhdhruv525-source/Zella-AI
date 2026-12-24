// Mock-up only (24 Dec 2026): the Siva page's other three tabs, in the approved look of KitSivaPage.jsx (D-380).
// /dev/mockups/siva-page-rules, -knowledge, -versions. Made-up data only; nothing reads or writes the server.
import { cn } from "@/lib/utils";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Icon } from "@/Icon";
import { Act, Dot, Frame, H, MUTED, TINT, Title } from "./KitSivaPage.jsx";

const NOTE = cn("tw:m-0 tw:text-xs", MUTED);
const Columns = ({ left, right }) => <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">{left}</div><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">{right}</div></div>;
const Tag = ({ tint, children }) => <Badge className={cn("tw:border-0", TINT[tint])}>{children}</Badge>;

// ---------- Call rules ----------
const REASONS = [["Caller asks for a person", 1], ["Upset caller", 1], ["Complaint or refund", 1], ["Question Siva can't answer", 0], ["Large or group booking", 0], ["Price for a custom service", 0]];
const AFTER = [["m", "Take a message", "Books appointments and schedules a callback"], ["b", "Book only", "Books appointments, takes no messages"], ["i", "Answer questions only", "Takes no bookings or messages"]];
const NEVER = ["Quote a price for color correction without a consultation", "Give advice about allergic reactions", "Share a stylist's personal phone number"];
const Rules = () => (
  <Frame tab="Call rules"><Columns left={<>
    <Card><CardHeader><Title><Label htmlFor="cr-on" className="tw:text-base tw:font-semibold">Transfers</Label></Title><CardDescription>During opening hours, Siva transfers a call for these reasons</CardDescription><div className="tw:col-start-2 tw:row-span-2 tw:row-start-1 tw:self-start tw:justify-self-end"><Switch id="cr-on" defaultChecked /></div></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-6">
        <div className="tw:grid tw:gap-x-6 tw:sm:grid-cols-2">{REASONS.map(([r, on]) => <Label key={r} className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><Checkbox defaultChecked={Boolean(on)} />{r}</Label>)}</div>
        <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="cr-to">Transfer to</Label><Input id="cr-to" type="tel" defaultValue="(555) 555-0119" className={H} /></div><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="cr-no">If nobody answers</Label><NativeSelect id="cr-no" className="tw:h-11 tw:w-full"><NativeSelectOption>Take a message</NativeSelectOption></NativeSelect></div></div>
      </CardContent></Card>
    <Card><CardHeader><Title><span id="cr-after">After hours</span></Title><CardDescription>What Siva does when you are closed</CardDescription></CardHeader><CardContent><RadioGroup defaultValue="m" aria-labelledby="cr-after" className="tw:grid tw:gap-3 tw:md:grid-cols-3">{AFTER.map(([v, l, s]) => <Label key={v} className="tw:flex tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-xl tw:border tw:border-[var(--zella-border-strong)] tw:p-4 tw:font-normal tw:has-data-[state=checked]:border-[var(--zella-live)] tw:has-data-[state=checked]:bg-[var(--zella-primary-soft)]"><RadioGroupItem value={v} /><span><b className="tw:block tw:font-semibold">{l}</b><span className={cn("tw:block tw:pt-1.5 tw:text-xs tw:leading-relaxed", MUTED)}>{s}</span></span></Label>)}</RadioGroup></CardContent></Card>
    <Card className="tw:gap-3"><CardHeader><Title>Never say or do</Title><Act label="Add a rule"><Icon name="add" size="sm" />Add rule</Act></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{NEVER.map((t) => <li key={t} className="tw:flex tw:min-h-14 tw:items-center tw:gap-3 tw:text-sm"><Icon name="block" size="sm" className={MUTED} /><span className="tw:flex-1">{t}</span><Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Remove: ${t}`}><Icon name="close" size="sm" /></Button></li>)}</ul></CardContent></Card>
  </>} right={<>
    <Card className="tw:gap-4"><CardHeader><Title>Emergencies</Title><div className="tw:col-start-2 tw:row-start-1 tw:justify-self-end"><Tag tint="success">Always on</Tag></div></CardHeader><CardContent><ol className="tw:m-0 tw:list-none tw:p-0">{[["call", "coral", "Tells the caller to call 911"], ["notifications", "warning", "Alerts your team"], ["phone_forwarded", "info", "Transfers the call when transfers are on"]].map(([i, t, l]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={i} tint={t} />{l}</li>)}</ol><p className="tw:m-0 tw:mt-4 tw:border-t tw:border-border tw:pt-4 tw:text-xs tw:text-muted-foreground">Alerts go to</p><div className="tw:flex tw:items-center tw:justify-between tw:text-sm"><span>Maya and Theo</span><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label="Change who gets emergency alerts">Change</Button></div></CardContent></Card>
    <Card className="tw:gap-3"><CardHeader><Title>In Settings</Title></CardHeader><CardContent><ul className="tw:m-0 tw:-mx-3 tw:list-none tw:p-0">{["Opening hours", "Services and prices", "Booking rules"].map((l) => <li key={l}><Button variant="ghost" className="tw:h-11 tw:w-full tw:justify-between tw:px-3 tw:font-normal">{l}<Icon name="chevron_right" size="sm" /></Button></li>)}</ul></CardContent></Card>
  </>} /></Frame>
);

// ---------- Knowledge base ----------
const ASKED = [["Do you do bridal hair at the venue?", "Asked 4 times"], ["Is there parking behind the salon?", "Asked 2 times"], ["Do you sell gift cards online?", "Asked once"]];
const ANSWERS = [["What is your cancellation policy?", "Cancel or move your appointment at least 24 hours before.", "Policies"], ["Do you take walk ins?", "Yes, when a stylist is free. Booking ahead is best on Saturdays.", "Booking"], ["Is your hair color ammonia free?", "Yes, for all services. A patch test is needed 48 hours before.", "Services"], ["Where can I park?", "Street parking on Example Street, free after 6 PM.", "Location", 1], ["How do I prepare for a color appointment?", "Come with dry hair, washed the day before.", "Services"]];
const Knowledge = () => (
  <Frame tab="Knowledge base"><Columns left={<>
    <Card className="tw:gap-3"><CardHeader><Title>Unanswered questions</Title><CardDescription>Callers asked these and Siva had no approved answer</CardDescription></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{ASKED.map(([q, n]) => <li key={q} className="tw:flex tw:min-h-16 tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon="help" tint="warning" /><span className="tw:flex-1">{q}<span className={cn("tw:block tw:pt-0.5", NOTE)}>{n}</span></span><Button variant="ghost" className={cn(H, "tw:max-sm:hidden")} aria-label={`Dismiss: ${q}`}>Dismiss</Button><Button variant="outline" className={H} aria-label={`Answer: ${q}`}>Answer</Button></li>)}</ul></CardContent></Card>
    <Card className="tw:gap-4"><CardHeader><Title>Answers</Title><CardDescription>27 answers</CardDescription><Act><Icon name="add" size="sm" />Add answer</Act></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-2">
      <div className="tw:flex tw:flex-wrap tw:gap-3"><InputGroup className="tw:h-11 tw:min-w-0 tw:flex-1 tw:basis-52"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search answers" placeholder="Search answers" /></InputGroup><NativeSelect aria-label="Category" className={H}><NativeSelectOption>All categories</NativeSelectOption></NativeSelect></div>
      <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{ANSWERS.map(([q, a, c, review]) => <li key={q} className="tw:flex tw:items-center tw:gap-4 tw:py-4 tw:text-sm"><div className="tw:min-w-0 tw:flex-1"><p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">{q}{review && <Tag tint="warning">Needs approval</Tag>}</p><p className={cn("tw:m-0 tw:pt-1", MUTED)}>{a}</p></div><Badge variant="outline" className="tw:max-sm:hidden">{c}</Badge><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label={`${review ? "Review" : "Edit"}: ${q}`}>{review ? "Review" : "Edit"}</Button></li>)}</ul>
      <Button variant="outline" className={cn(H, "tw:w-full")}>Load more</Button></CardContent></Card>
  </>} right={<>
    <Card className="tw:gap-4"><CardHeader><Title>Words used</Title></CardHeader><CardContent><p className="tw:m-0 tw:flex tw:items-baseline tw:justify-between"><b className="tw:text-2xl tw:font-semibold tw:tabular-nums">3,120</b><span className={NOTE}>of 5,000 in your plan</span></p><Progress value={62} aria-label="3,120 of 5,000 words used" className="tw:mt-3 tw:h-2 tw:[&>*]:bg-[var(--zella-live)]" /></CardContent></Card>
    <Card className="tw:gap-3"><CardHeader><Title>Website</Title><Act label="Add a website"><Icon name="add" size="sm" />Add</Act></CardHeader><CardContent className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="language" tint="info" /><span className="tw:min-w-0">examplesalon.test<span className={cn("tw:block tw:pt-0.5", NOTE)}>12 pages, checked December 21</span></span></CardContent></Card>
    <Card className="tw:gap-3"><CardHeader><Title>In Settings</Title><CardDescription>Siva also uses these</CardDescription></CardHeader><CardContent><ul className="tw:m-0 tw:-mx-3 tw:list-none tw:p-0">{["Opening hours", "Services and prices", "Booking rules"].map((l) => <li key={l}><Button variant="ghost" className="tw:h-11 tw:w-full tw:justify-between tw:px-3 tw:font-normal">{l}<Icon name="chevron_right" size="sm" /></Button></li>)}</ul></CardContent></Card>
  </>} /></Frame>
);

// ---------- Versions ----------
const VERSIONS = [["4", "December 18 at 4:15 PM", "Maya Example", "Voice changed to Katie. After hours: take a message.", 1], ["3", "December 9 at 9:30 AM", "Zella Voice", "2 rules added to Never say or do."], ["2", "December 2 at 2:05 PM", "Maya Example", "Name changed to Siva."], ["1", "November 24 at 11:20 AM", "Maya Example", "First version published."]];
const DRAFT = [["Greeting", "Hello, Example Salon. How can I help?", "Thank you for calling Example Salon. This is Siva, an AI receptionist. How can I help you today?"], ["Transfer to", "(555) 555-0107", "(555) 555-0119"]];
const Versions = () => (
  <Frame tab="Versions"><Columns left={
    <Card><CardHeader><Title>Published versions</Title></CardHeader><CardContent><ol className="tw:m-0 tw:list-none tw:p-0">{VERSIONS.map(([n, at, by, what, live], i) => <li key={n} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><Avatar className="tw:size-11"><AvatarFallback className={TINT[by === "Zella Voice" ? "coral" : "info"]}>{by.split(" ").map((w) => w[0]).join("")}</AvatarFallback></Avatar>{i < VERSIONS.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div>
      <div className={cn("tw:flex tw:flex-wrap tw:items-center tw:gap-3", i < VERSIONS.length - 1 && "tw:pb-7")}><div className="tw:min-w-0 tw:flex-1 tw:basis-52 tw:text-sm"><p className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:font-semibold">Version {n}{live && <Tag tint="success">Live</Tag>}</p><p className="tw:m-0 tw:pt-1">{what}</p><p className={cn("tw:pt-1", NOTE)}>{by}, {at}</p></div><div className="tw:flex tw:gap-2"><Button variant="ghost" className={H} aria-label={`View version ${n}`}>View</Button>{!live && <Button variant="outline" className={H} aria-label={`Restore version ${n}`}>Restore</Button>}</div></div></li>)}</ol></CardContent></Card>
  } right={
    <Card><CardHeader><Title>Draft</Title><CardDescription>2 changes, not published</CardDescription></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-5">{DRAFT.map(([l, was, now]) => <div key={l} className="tw:flex tw:flex-col tw:gap-2 tw:text-sm"><b className="tw:font-semibold">{l}</b><p className="tw:m-0 tw:rounded-lg tw:bg-muted tw:px-3 tw:py-2 tw:text-muted-foreground"><span className="tw:block tw:pb-0.5 tw:text-xs">Now</span>{was}</p><p className="tw:m-0 tw:rounded-lg tw:bg-[var(--zella-success-bg)] tw:px-3 tw:py-2"><span className="tw:block tw:pb-0.5 tw:text-xs">New</span>{now}</p></div>)}<Button variant="outline" className={H}>Discard draft</Button></CardContent></Card>
  } /></Frame>
);
export const SIVA_TABS = { "siva-page-rules": Rules, "siva-page-knowledge": Knowledge, "siva-page-versions": Versions };
