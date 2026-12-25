// Settings, Integrations (D-387; the owner approved the drawing web/src/dev/KitIntegrationsPage.jsx on 25 Dec 2026): the toolbar, what needs attention, four figures, one small card
// for each service with its own logo, recent activity and "Using another CRM?". A card opens its connection in a side panel on this page (IntegrationPanels.jsx); the rules are in
// integrationsModel.js. Each status is read on its own: one that failed is said, never shown as "not connected" (UX-1). For owners and admins; the database decides again (NN-6).
import { useMemo, useState } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { useLoad } from "../../BusinessShared";
import { makeTerm } from "../../businessWorkspace";
import { receptionistName } from "../../receptionistName";
import { supabase } from "../../supabase";
import { TINT } from "../../tasks/taskLook";
import { BrandLogo } from "./BrandLogo";
import { ActivityBox, AddDialog, Line, OtherCrmBox, Pill, RequestDialog, ServicePanel, Spot } from "./IntegrationPanels";
import { integrationsApi } from "./integrationsApi";
import { KINDS, cardsFor, figures, lastSyncFigure, leadsFigure, needAttention, servicesFor, shown } from "./integrationsModel";
import { Dot, H, MUTED, NOTE } from "./parts";
import { ask, read } from "./settingsApi";

const api = integrationsApi({ ask, read, db: supabase });
// one choice in the kind filter, as drawn (36px in a 44px track); the part that takes the tap is the whole height of the track, 44px
const SEG = "tw:relative tw:h-9 tw:flex-none tw:px-3 tw:font-normal tw:after:absolute tw:after:inset-x-0 tw:after:-inset-y-1 tw:after:content-['']";
const BIG = "tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight tw:tabular-nums";
// a figure card: value is the number; said is a sentence in its place ("Not available" when it couldn't be read, "No sync yet" when there is nothing)
const Tile = ({ icon, tint, label, value, unit, said, note, children }) => <Card className="tw:gap-3 tw:py-4"><CardContent className="tw:flex tw:h-full tw:flex-col tw:gap-2 tw:px-4"><span className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon={icon} tint={tint} /><span className="tw:flex-1">{label}</span></span>
  {said ? <p className={cn("tw:m-0 tw:py-1 tw:text-sm", MUTED)}>{said}</p> : <p className={BIG}>{value}{unit && <span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>{unit}</span>}</p>}{children}<p className={cn(NOTE, "tw:mt-auto")}>{note}</p></CardContent></Card>;

// one short row in a card (owner, 25 Dec 2026: "make smaller cards"): the logo carries the status as a dot (green connected, amber action required), then the name with one line, then its one button
const App = ({ c, onPress }) => <Card className={cn("tw:min-w-0 tw:gap-0 tw:py-3.5", c.state === "soon" && "tw:bg-[var(--zella-alt)]")}><CardContent className="tw:flex tw:items-center tw:gap-3 tw:px-3.5">
  <span className="tw:relative tw:shrink-0"><BrandLogo service={c} />{c.lit && <Spot t={c.t} className="tw:absolute tw:-end-1 tw:-bottom-1 tw:size-3.5 tw:rounded-full tw:border-2 tw:border-card" />}</span>
  <div className="tw:min-w-0 tw:flex-1"><h2 className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">{c.name}<span className="tw:sr-only">, {c.said}</span></h2><p className={cn("tw:m-0 tw:truncate tw:text-xs", c.state === "bad" ? "tw:text-[var(--zella-warning)]" : MUTED)}>{c.note ?? c.what}</p></div>
  {c.verb ? <Button type="button" variant={c.quiet ? "ghost" : c.state === "bad" ? "default" : "outline"} className={cn(H, "tw:px-3", c.quiet && "tw:-me-2")} aria-label={`${c.verb} ${c.name}`} onClick={() => onPress(c)}>{c.verb}</Button> : <Pill>Not available yet</Pill>}
</CardContent></Card>;

export function IntegrationsTab({ ctx }) {
  const { w } = ctx, id = w.id, [kind, setKind] = useState("All"), [query, setQuery] = useState(""), [open, setOpen] = useState(null), [dialog, setDialog] = useState(null);
  // the business's own words for its customers and appointments, and its own name for its receptionist
  const words = useMemo(() => { const term = makeTerm(w); return { name: receptionistName(w), customer: term("customer"), customers: term("customers"), appointment: term("appointment"), appointments: term("appointments") }; }, [w]);
  const status = useLoad(() => api.statuses(id), [id]), over = useLoad(() => api.overview(id), [id]);
  if (!status.data) return status.error ? <StateView state="error" title="Integrations didn't load" detail={status.error} onRetry={status.reload} retrying={status.loading} /> : <StateView state="loading" rows={5} />;
  const { src, failed, error } = status.data;
  if (!Object.keys(src).length) return <StateView state="error" title="Integrations didn't load" detail={error} onRetry={status.reload} retrying={status.loading} />;
  const now = ctx.now.getTime(), leads = over.data?.leads?.byService, orders = Boolean(src.caps?.orders && src.caps.orders.state !== "unsupported");
  const cards = cardsFor(servicesFor({ orders, words }), { ...src, leads }, { now, leads, words }), f = figures(cards), list = shown(cards, kind, query), card = open ? cards.find((c) => c.key === open) : null;
  const wait = !over.data && !over.error, lead = leadsFigure(over.data?.leads), sync = lastSyncFigure(over.data?.lastSync, now);
  // a status that didn't load is read again; every other card opens its connection in the side panel
  const press = (c) => (c.state === "unknown" ? status.reload() : setOpen(c.key));
  return <>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
      <div role="group" aria-label="Kind" className="tw:flex tw:max-w-full tw:gap-1 tw:overflow-x-auto tw:rounded-xl tw:border tw:border-border tw:bg-card tw:p-1">{KINDS.map((k) => <Button key={k} type="button" variant="ghost" aria-pressed={kind === k} className={cn(SEG, kind === k ? "tw:bg-[var(--zella-primary-soft)] tw:font-semibold" : MUTED)} onClick={() => setKind(k)}>{k}</Button>)}</div>
      <InputGroup className="tw:h-11 tw:w-full tw:flex-1 tw:bg-card tw:sm:max-w-64"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search integrations" placeholder="Search integrations" value={query} onChange={(e) => setQuery(e.target.value)} /></InputGroup>
      <Button type="button" className={cn(H, "tw:ms-auto tw:max-sm:w-full")} onClick={() => setDialog("add")}><Icon name="add" size="sm" />Add integration</Button>
    </div>
    {failed.length > 0 && <Notice tone="warning" icon="history" role="alert" title="Some connections didn't load" action={<Button type="button" variant="outline" className={H} disabled={status.loading} onClick={status.reload}>Try again</Button>}>{error}</Notice>}
    {needAttention(cards).map((c) => <div key={c.key} role="alert" className={cn("tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-xl tw:p-4 tw:text-sm", TINT.warning, "tw:text-foreground")}><Icon name="sync_problem" /><p className="tw:m-0 tw:min-w-0 tw:flex-1"><strong className="tw:font-semibold">{c.name} needs attention.</strong> {c.problem}</p><Button type="button" className={H} aria-label={`${c.verb} ${c.name}`} onClick={() => setOpen(c.key)}>{c.verb}</Button></div>)}
    <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
      <Tile icon="link" tint="success" label="Connected" value={f.connected} unit={`of ${f.of}`} said={f.known ? null : "Not available"} note={f.known ? f.connectedNote : "Some statuses didn't load"}>{f.known && <Line v={f.percent} t="success" />}</Tile>
      <Tile icon="sync_problem" tint="warning" label="Needs attention" value={f.attention} said={f.known ? null : "Not available"} note={f.known ? f.attentionNote : "Some statuses didn't load"} />
      <Tile icon="person_add" tint="info" label="Leads received" value={wait ? "…" : lead?.value} unit={lead ? "in 30 days" : null} said={wait || lead ? null : "Not available"} note={lead ? lead.note : "In the last 30 days"} />
      <Tile icon="schedule" tint="brand" label="Last sync" value={wait ? "…" : sync?.value} unit={sync?.unit} said={wait || sync ? null : over.data ? "No sync yet" : "Not available"} note={sync?.note} />
    </div>
    <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2 tw:xl:grid-cols-3">
      {list.map((c) => <App key={c.key} c={c} onPress={press} />)}
      {!list.length && <p className={cn("tw:m-0 tw:text-sm tw:sm:col-span-2 tw:xl:col-span-3", MUTED)}>No integrations match</p>}
      {/* the request box takes what is left of the last row, so the grid never ends on a hole */}
      <div className={cn("tw:flex tw:min-w-0 tw:items-center tw:gap-3 tw:rounded-xl tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-3.5", list.length % 2 === 0 && "tw:sm:col-span-2", list.length % 3 === 0 ? "tw:xl:col-span-3" : list.length % 3 === 1 ? "tw:xl:col-span-2" : "tw:xl:col-span-1")}><Dot icon="add_link" tint="brand" /><div className="tw:min-w-0 tw:flex-1"><p className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">Don&apos;t see yours?</p><p className={cn("tw:m-0 tw:truncate tw:text-xs", MUTED)}>Tell us which service you need. The Zella Voice team reads every request.</p></div><Button type="button" variant="outline" className={cn(H, "tw:px-3")} aria-label="Request an integration" onClick={() => setDialog("ask")}>Request</Button></div>
    </div>
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><ActivityBox load={over} zone={w.timezone} now={now} words={words} /><OtherCrmBox load={over} api={api} ctx={ctx} words={words} /></div>
    {card && <ServicePanel key={card.key} card={card} cards={cards} api={api} ctx={ctx} over={over} words={words} onClose={() => setOpen(null)} onReload={() => { status.reload(); over.reload(); }} />}
    {dialog === "add" && <AddDialog cards={cards} api={api} ctx={ctx} onClose={() => setDialog(null)} onPick={(c) => { setDialog(null); press(c); }} />}
    {dialog === "ask" && <RequestDialog api={api} ctx={ctx} onClose={() => setDialog(null)} />}
  </>;
}
