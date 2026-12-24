// Mock-up only (24 Dec 2026): the receptionist's Overview built from the UI Kit's own pieces, after the plain looks were turned down.
// Animated Beam (ui/animated-beam), KPI card 8 (the bars), chart 65 (busiest hours), timeline block 1 (latest activity), Item rows.
// /dev/mockups/siva-flow. Made-up data only; nothing reads or writes the server.
import { Fragment, useRef } from "react";
import { cn } from "@/lib/utils";
import { AnimatedBeam } from "@/components/ui/animated-beam";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Icon } from "@/Icon";
import { useIsMobile } from "@/hooks/use-mobile";
import { Shell } from "./KitCrmCommonBase.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const H = "tw:h-11", MUTED = "tw:text-muted-foreground";

const CSS = `
.sv-stage{background:radial-gradient(circle at 50% 46%, color-mix(in srgb, var(--zella-bar-2) 34%, transparent) 0, transparent 46%), radial-gradient(color-mix(in srgb, var(--zella-border-strong) 34%, transparent) 1px, transparent 1.4px) 11px 11px/22px 22px, var(--zella-card)}
.sv-orb{background:radial-gradient(circle at 32% 24%, var(--zella-primary-soft) 0, var(--zella-bar-2) 34%, var(--zella-bar-1) 82%);box-shadow:0 18px 40px -12px color-mix(in srgb, var(--zella-bar-1) 55%, transparent), inset 0 -10px 24px color-mix(in srgb, var(--zella-bar-1) 60%, transparent)}
.sv-ring{border:1px solid color-mix(in srgb, var(--zella-bar-1) 45%, transparent);opacity:.5}
.sv-ring + .sv-ring{inset:-44px;opacity:.25}
@media (prefers-reduced-motion:no-preference){
.sv-bar{animation:sv-talk 1.1s ease-in-out infinite alternate}
.sv-ring{animation:sv-ring 3.2s ease-out infinite}.sv-ring + .sv-ring{animation-delay:1.6s}
@keyframes sv-talk{from{transform:scaleY(.45)}to{transform:scaleY(1)}}
@keyframes sv-ring{from{transform:scale(.8);opacity:.7}to{transform:scale(1.18);opacity:0}}}
`;

// ---------- the stage: what comes in, Siva, what comes out ----------
const IN = [["call", "Calls", "72"], ["sms", "Texts", "41"], ["language", "Website", "16"]];
const OUT = [["event_available", "Booked", "18"], ["mail", "Messages", "9"], ["phone_forwarded", "Transferred", "6"], ["task_alt", "Tasks", "11"]];
const Node = ({ ref, icon, label, n }) => (
  <div ref={ref} className="tw:relative tw:z-10 tw:flex tw:h-14 tw:items-center tw:gap-3 tw:rounded-full tw:border tw:border-border tw:bg-card tw:px-4 tw:shadow-sm tw:lg:w-48 tw:max-lg:h-20 tw:max-lg:flex-col tw:max-lg:justify-center tw:max-lg:gap-0 tw:max-lg:rounded-2xl tw:max-lg:px-1">
    <Icon name={icon} size="sm" className={MUTED} /><span className="tw:text-sm tw:max-lg:text-xs">{label}</span><b className="tw:text-lg tw:font-semibold tw:tabular-nums tw:lg:ms-auto tw:max-lg:text-base tw:max-lg:leading-5">{n}</b>
  </div>
);
const TALK = [14, 26, 40, 54, 34, 46, 22];
function Stage() {
  const phone = useIsMobile(), box = useRef(null), orb = useRef(null);
  const a = useRef(null), b = useRef(null), c = useRef(null), d = useRef(null), e = useRef(null), f = useRef(null), g = useRef(null);
  const ins = [a, b, c], outs = [d, e, f, g];
  const bend = phone ? [0, 0, 0] : [44, 0, -44], bendOut = phone ? [0, 0, 0, 0] : [52, 18, -18, -52];
  return (
    <Card className="sv-stage tw:gap-0 tw:overflow-hidden tw:p-0">
      <style>{CSS}</style>
      <div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:px-6 tw:pt-5"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Last 7 days</h2><Badge variant="outline" className="tw:gap-2 tw:bg-card"><span aria-hidden="true" className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-success)]" />Answering</Badge></div>
      <div ref={box} className="tw:relative tw:flex tw:items-center tw:justify-between tw:px-6 tw:pt-4 tw:pb-8 tw:lg:px-14 tw:max-lg:flex-col tw:max-lg:gap-16 tw:max-lg:px-4 tw:max-lg:pt-6">
        <div className="tw:flex tw:flex-col tw:gap-7 tw:max-lg:grid tw:max-lg:w-full tw:max-lg:grid-cols-3 tw:max-lg:gap-2">{IN.map(([i, l, n], k) => <Node key={l} ref={ins[k]} icon={i} label={l} n={n} />)}</div>
        <div className="tw:relative tw:z-10 tw:flex tw:flex-col tw:items-center">
          <div ref={orb} className="tw:relative tw:size-36 tw:max-lg:size-28"><span aria-hidden="true" className="sv-ring tw:absolute tw:-inset-5 tw:rounded-full" /><span aria-hidden="true" className="sv-ring tw:absolute tw:rounded-full" />
            <div className="sv-orb tw:relative tw:flex tw:size-full tw:items-center tw:justify-center tw:gap-1.5 tw:rounded-full" aria-hidden="true">{TALK.map((h, i) => <span key={i} className="sv-bar tw:w-1.5 tw:rounded-full tw:bg-white" style={{ height: phone ? h * 0.8 : h, animationDelay: `${-i * 0.23}s` }} />)}</div></div>
        </div>
        <div className="tw:flex tw:flex-col tw:gap-3 tw:max-lg:grid tw:max-lg:w-full tw:max-lg:grid-cols-4 tw:max-lg:gap-2">{OUT.map(([i, l, n], k) => <Node key={l} ref={outs[k]} icon={i} label={l} n={n} />)}</div>
        {ins.map((r, i) => <AnimatedBeam key={`i${i}`} containerRef={box} fromRef={r} toRef={orb} curvature={bend[i]} duration={3} delay={i * 0.7} beamLength={28} pathColor="var(--zella-border-strong)" pathOpacity={0.35} />)}
        {outs.map((r, i) => <AnimatedBeam key={`o${i}`} containerRef={box} fromRef={orb} toRef={r} curvature={bendOut[i]} duration={3} delay={1.4 + i * 0.5} beamLength={28} pathColor="var(--zella-border-strong)" pathOpacity={0.35} gradientStartColor="var(--zella-bar-1)" gradientStopColor="var(--zella-bar-2)" />)}
      </div>
    </Card>
  );
}

// ---------- the voice: play the greeting ----------
const WAVE = Array.from({ length: 56 }, (_, i) => 18 + Math.round(82 * Math.abs(Math.sin(i * 0.55) * Math.cos(i * 0.21 + 0.6))));
const RULES = [["Transfers", "Maya, during opening hours"], ["After hours", "Takes a message"], ["Emergencies", "Always on"]];
const Voice = () => (
  <Card className="tw:lg:col-span-5">
    <CardHeader><CardTitle className="tw:text-base">How Siva answers</CardTitle><CardDescription>Katie, warm</CardDescription><CardAction className="tw:-mt-2.5 tw:-me-3"><Button variant="ghost" className={cn(H, "tw:px-3")}>Edit</Button></CardAction></CardHeader>
    <CardContent className="tw:flex tw:flex-1 tw:flex-col tw:justify-between tw:gap-6">
      <p className="tw:m-0 tw:text-xl tw:leading-snug tw:font-medium tw:tracking-tight">Thank you for calling Example Salon. This is Siva, <span className={MUTED}>an AI receptionist. How can I help you today?</span></p>
      <div className="tw:flex tw:items-center tw:gap-4"><Button size="icon" className="tw:size-12 tw:rounded-full" aria-label="Pause the greeting"><Icon name="pause" /></Button><div aria-hidden="true" className="tw:flex tw:h-12 tw:min-w-0 tw:flex-1 tw:items-center tw:gap-[3px]">{WAVE.map((h, i) => <span key={i} className={cn(i % 2 && "tw:max-sm:hidden", "tw:min-w-0 tw:flex-1 tw:rounded-full", i < 27 ? "tw:bg-[var(--zella-live)]" : "tw:bg-[var(--zella-border)]")} style={{ height: `${h}%` }} />)}</div><span className={cn("tw:text-xs tw:tabular-nums", MUTED)}>0:04 / 0:08</span></div>
      <dl className="tw:m-0 tw:divide-y tw:divide-border tw:border-t tw:border-border">{RULES.map(([l, v]) => <div key={l} className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-4 tw:text-sm tw:last:-mb-3"><dt className={MUTED}>{l}</dt><dd className="tw:m-0 tw:text-right">{v}</dd></div>)}</dl>
    </CardContent>
  </Card>
);

// ---------- chart 65: the busiest hours ----------
const DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], SLOTS = ["8 AM", "10 AM", "12 PM", "2 PM", "4 PM", "6 PM"];
const GRID = [[1, 2, 1, 1, 2, 0], [2, 4, 2, 1, 3, 1], [1, 3, 2, 2, 2, 0], [2, 3, 1, 2, 4, 1], [3, 5, 4, 3, 5, 2], [2, 4, 3, 1, 0, 0], [0, 0, 1, 0, 0, 0]];
const LEVEL = [0, 20, 40, 60, 80, 100].map((p) => p ? `color-mix(in srgb, var(--zella-bar-1) ${p}%, var(--zella-primary-soft))` : "var(--zella-subtle)");
const Busy = () => (
  <Card className="tw:lg:col-span-7">
    <CardHeader><CardTitle className="tw:text-base">Busiest hours</CardTitle><CardDescription>Friday, 10 AM to 12 PM</CardDescription>
      <CardAction><span className={cn("tw:flex tw:h-5 tw:items-center tw:gap-1.5 tw:text-xs", MUTED)}>Fewer{LEVEL.map((l) => <span key={l} aria-hidden="true" className="tw:size-3 tw:rounded-sm" style={{ background: l }} />)}More</span></CardAction></CardHeader>
    <CardContent><div role="img" aria-label="Calls by day and hour. Busiest on Friday from 10 AM to 12 PM and from 4 to 6 PM; quiet on Sunday." className="tw:grid tw:grid-cols-[2.5rem_repeat(6,minmax(0,1fr))] tw:gap-1.5">
      {DAYS.map((d, i) => <Fragment key={d}><span className={cn("tw:flex tw:items-center tw:text-xs", MUTED)}>{d}</span>{GRID[i].map((v, s) => <span key={s} className="tw:h-7 tw:rounded-md" style={{ background: LEVEL[v] }} />)}</Fragment>)}
      <span />{SLOTS.map((s) => <span key={s} className={cn("tw:pt-1 tw:text-center tw:text-xs", MUTED)}>{s}</span>)}
    </div></CardContent>
  </Card>
);

// ---------- timeline block 1: the latest activity ----------
const DID = [["event_available", "Leo Example", "booked a haircut", "for Friday at 10:30 AM.", "2:06 PM"], ["phone_forwarded", "Priya Example", "was transferred", "to Maya.", "1:47 PM"], ["mail", "Mia Example", "left a message.", "", "1:20 PM", "Asked about bridal hair at the venue in June."], ["event_repeat", "Dan Example", "rescheduled", "to Tuesday at 5 PM.", "12:58 PM"]];
const Latest = () => (
  <Card className="tw:lg:col-span-5">
    <CardHeader><CardTitle className="tw:text-base">Latest activity</CardTitle><CardAction className="tw:-mt-2.5 tw:-me-3"><Button variant="ghost" className={cn(H, "tw:px-3")}>View calls</Button></CardAction></CardHeader>
    <CardContent><ol className="tw:m-0 tw:list-none tw:p-0">{DID.map(([icon, who, verb, rest, at, note], i) => (
      <li key={at} className="tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-3"><div className="tw:flex tw:flex-col tw:items-center"><span className={cn("tw:flex tw:size-8 tw:items-center tw:justify-center tw:rounded-full tw:border tw:border-border tw:bg-card", MUTED)}><Icon name={icon} size="sm" /></span>{i < DID.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div>
        <div className="tw:pt-1.5 tw:pb-5"><p className="tw:m-0 tw:flex tw:justify-between tw:gap-3 tw:text-sm"><span>{who} <b className="tw:font-semibold">{verb}</b> {rest}</span><span className={cn("tw:shrink-0 tw:text-xs tw:leading-5 tw:tabular-nums", MUTED)}>{at}</span></p>{note && <p className="tw:m-0 tw:mt-2 tw:rounded-lg tw:bg-muted tw:px-3 tw:py-2 tw:text-sm">{note}</p>}</div></li>))}</ol></CardContent>
  </Card>
);

// ---------- Item rows: the questions waiting for an answer ----------
const ASKED = [["Do you do bridal hair at the venue?", 4], ["Is there parking behind the salon?", 2], ["Do you sell gift cards online?", 1]];
const Asked = () => (
  <Card className="tw:lg:col-span-7">
    <CardHeader><CardTitle className="tw:text-base">Unanswered questions</CardTitle><CardDescription>Siva uses each answer after you publish it.</CardDescription><CardAction className="tw:-mt-2.5 tw:-me-3"><Button variant="ghost" className={cn(H, "tw:px-3")}>Knowledge base</Button></CardAction></CardHeader>
    <CardContent><ItemGroup className="tw:gap-3">{ASKED.map(([q, n]) => (
      <Item key={q} variant="muted" size="sm" className="tw:min-h-18 tw:rounded-xl"><ItemContent><ItemTitle>{q}</ItemTitle><ItemDescription>Asked {n === 1 ? "once" : `${n} times`}</ItemDescription></ItemContent><ItemActions><Button variant="outline" className={H}>Add answer</Button></ItemActions></Item>))}</ItemGroup></CardContent>
  </Card>
);

const Page = () => (
  <Shell current="ava" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>AI receptionist on (555) 555-0142</p></div><Button className={H}><Icon name="call" size="sm" />Test call</Button></div>
    <Tabs defaultValue="Overview" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Overview", "Voice", "Call rules", "Knowledge base", "Versions"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}</TabsTrigger>)}</TabsList></Tabs>
    <Stage />
    <div className="tw:grid tw:gap-6 tw:lg:grid-cols-12"><Voice /><Busy /><Asked /><Latest /></div>
  </Shell>
);
export const SIVA_FLOW = { "siva-flow": Page };
