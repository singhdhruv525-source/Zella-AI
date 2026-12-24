// The AI receptionist's page (D-380, owner approved 24 Dec 2026; ARCHITECTURE 18.4d): Overview, Call rules, Knowledge base and Versions, one draft over all of
// them. The knowledge base is at /app/knowledge, open to the whole team; the rest is for owners, admins and managers, and owners and admins change it.
import { useCallback, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { useLoad } from "../BusinessShared";
import { receptionistState } from "../businessWorkspace";
import { formatPhoneUs } from "../lib/format";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { editorProblem } from "../receptionistProblem.js";
import { receptionistName } from "../receptionistName.js";
import { navigate, usePlace } from "../router";
import { CallRules } from "./CallRules";
import { AnswerPanel, Knowledge, useGaps } from "./Knowledge";
import { Overview } from "./Overview";
import { Versions } from "./Versions";
import { H } from "./parts";
import { TABS, changeWords, tabHref, tabIn } from "./sivaModel";
import { call, useDraft } from "./useDraft";

const LEAD = ["owner", "admin", "manager"];

function Head({ name, sub, state, tab, onTab, tabs, waiting, children }) {
  return (<>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div className="tw:min-w-0"><div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3"><h1 className="tw:m-0 tw:text-2xl tw:font-bold tw:break-words">{name}</h1>{state && <StatusBadge tone={state.tone || "neutral"}>{state.label}</StatusBadge>}</div><p className="tw:m-0 tw:pt-1 tw:text-sm tw:text-muted-foreground">{sub}</p></div>{children}</div>
    {tabs.length > 1 && <Tabs value={tab} onValueChange={onTab} className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" aria-label={name} className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{tabs.map(([k, l]) => <TabsTrigger key={k} value={k} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{l}{k === "knowledge" && waiting > 0 && <Badge variant="secondary"><span aria-hidden="true">{waiting}</span><span className="tw:sr-only">{waiting} unanswered</span></Badge>}</TabsTrigger>)}</TabsList></Tabs>}
  </>);
}

function Loaded({ page, onPage, tab, stopped, state, shared, workspace, onReload, onNotice, phone, onTest, refreshKey, canCalls, knowledge }) {
  const draft = useDraft({ businessId: workspace.id, page, onPage }), [busy, setBusy] = useState(false);
  const seen = { ...page, can_change: page.can_change && !stopped }, name = page.agent.name, words = changeWords(draft.changes), n = words.length;
  async function publish() {
    setBusy(true); const next = await draft.run("zella_siva_publish"); setBusy(false);
    if (next && !next.draft) { onNotice("Published. It is used from the next call."); if (next.agent.name !== name) onReload?.(); }
  }
  // whether calls can use it: the last deliveries decide, and the versions only when those didn't load (D-107: never the technical reason)
  const delivery = useLoad(() => call("zella_assistant_delivery_status", { p_business_id: workspace.id }), [workspace.id, refreshKey]);
  const trouble = editorProblem({ status: delivery.data, statusFailed: Boolean(delivery.error), versions: page.versions.map((v) => ({ status: v.live ? "published" : "superseded", sync_status: v.sync })) });
  const answering = !state.live ? state : page.answering.calls ? { label: "Answering", tone: "success" } : { label: "Calls off", tone: "warning" };
  return (<>
    <Head {...shared} name={name} tab={tab} state={answering} sub={phone ? `AI receptionist on ${formatPhoneUs(phone)}` : "AI receptionist"}>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span role="status" className="tw:px-1 tw:text-xs tw:text-muted-foreground tw:empty:hidden">{!seen.can_change || !n ? "" : draft.status === "saved" ? "Draft saved" : draft.status === "failed" ? "Not saved" : "Saving…"}</span>
        {onTest && !stopped && <Button type="button" variant="outline" className={H} onClick={onTest}><Icon name="call" size="sm" />Test call</Button>}
        {seen.can_change && n > 0 && <Button type="button" className={H} disabled={busy || draft.conflict} onClick={publish}>{busy ? "Publishing…" : `Publish ${n} change${n === 1 ? "" : "s"}`}</Button>}</div>
    </Head>
    {stopped && <Notice icon="lock">{PAYMENT_STOP_READ_ONLY}</Notice>}
    {trouble && <Notice tone="warning" icon="error" action={delivery.error ? <Button type="button" variant="outline" className={H} onClick={delivery.reload}>Try again</Button> : null}>{trouble}</Notice>}
    {draft.conflict && <Notice tone="warning" icon="history" role="alert" title="Someone else changed these settings" action={<Button type="button" variant="outline" className={H} onClick={async () => { try { draft.show(await call("zella_siva_page", { p_business_id: workspace.id })); } catch { onNotice("That didn't load. Try again."); } }}>Load their changes</Button>}>Your last change wasn't saved, so theirs isn't replaced.</Notice>}
    {draft.problem && <Notice tone="warning" icon="error" role="alert" title="Not saved" action={<Button type="button" variant="outline" className={H} onClick={draft.flush}>Try again</Button>}>{draft.problem}</Notice>}
    {n > 0 && draft.errors.length > 0 && <Notice tone="warning" icon="error" title="Fix this before you publish">{draft.errors.join(" ")}</Notice>}
    {tab === "knowledge" ? knowledge : tab === "rules" ? <CallRules key={draft.shown} page={seen} draft={draft} base={shared.base} onGo={shared.onGo} />
      : tab === "versions" ? <Versions workspace={workspace} page={seen} draft={draft} name={name} onNotice={onNotice} />
      : <Overview workspace={workspace} base={shared.base} page={seen} draft={draft} onPage={draft.took} name={name} gaps={shared.gaps} onTab={shared.onTab} onAnswer={shared.onAnswer} refreshKey={refreshKey} onNotice={onNotice} onReload={onReload} canCalls={canCalls} />}
  </>);
}

export function SivaSection({ page: at, workspace, base, can, paymentStop, phone, refreshKey, onNotice, onReload, onGo, onTest }) {
  const place = usePlace(), stopped = useStopped(), lead = LEAD.includes(workspace.role) && can("receptionist"), tab = lead ? tabIn(at, place.search) : "knowledge", known = receptionistName(workspace);
  const [bump, setBump] = useState(0), key = `${refreshKey}:${bump}`, again = useCallback(() => setBump((n) => n + 1), []);
  const gaps = useGaps(workspace.id, key), [answering, setAnswering] = useState(null);
  const { data, error, reload } = useLoad(() => (lead ? call("zella_siva_page", { p_business_id: workspace.id }) : null), [workspace.id, lead]);
  const [page, setPage] = useState(null), now = page?.of === data ? page.now : data, took = useCallback((next) => setPage({ of: data, now: next }), [data]);
  const tabs = TABS.filter(([k]) => k === "knowledge" || lead), onTab = (k) => navigate(tabHref(base, k));
  const name = now?.agent?.name ?? known, shared = { base, onGo, gaps, tabs, onTab, waiting: gaps.data?.length ?? 0, onAnswer: (gap) => setAnswering({ gap }) };
  // the draft's own part stays mounted on every tab, the knowledge base too, so moving between tabs never drops what was just typed
  const knowledge = <Knowledge workspace={workspace} base={base} name={name} gaps={gaps} refreshKey={key} onAnswer={shared.onAnswer} onEdit={(item) => setAnswering({ item })} onGo={onGo} onNotice={onNotice} onChanged={again} />, kb = tab === "knowledge";
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-6">
      {!now?.agent ? <Head {...shared} name={lead ? name : "Knowledge base"} tab={tab} sub={lead ? "AI receptionist" : `What ${name} may answer`} /> : null}
      {now?.agent ? <Loaded key={workspace.id} page={now} onPage={took} tab={tab} stopped={stopped} state={receptionistState(workspace, paymentStop)} shared={shared} workspace={workspace} onReload={onReload} onNotice={onNotice} phone={phone} onTest={onTest} refreshKey={key} canCalls={can("calls")} knowledge={knowledge} />
        : kb ? knowledge : error ? <StateView state="error" title="Your AI receptionist didn't load" onRetry={reload} /> : !now ? <StateView state="loading" rows={6} />
        : <StateView state="empty" title="Not set up yet" detail="Zella Voice creates your AI receptionist during setup." />}
      {answering && <AnswerPanel workspace={workspace} {...answering} onClose={() => setAnswering(null)} onSaved={(said) => { setAnswering(null); onNotice(said); again(); }} />}
    </div>
  );
}
