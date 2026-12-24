// The CRM tab of an industry's page (owner approved mock-up of 23 Dec 2026, D-366): which UI Kit dashboard the
// industry's CRM uses (D-354), which parts it has, and what a business of it sees. The database decides who changes them
// (platform.configure), checks what the page showed and how many businesses lose something, and keeps the reason in
// Audit logs (sql/zella_industry_crm_dashboard.sql). No family's own pages are built yet, and the page says so.
import { useCallback, useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../wizard/api";
import { navigate } from "../../router";
import { businessWord } from "../../industryModules";
import { CRM_DASHBOARDS, dashboardOf } from "../../navigation/dashboards.js";
import { friendlyError } from "../adminOps.jsx";
import { REASON_MAX, industryPath, reasonProblem } from "./industries.js";
import { aName, changeLines, partRows, previewHome, previewMenu, readCrmAnswer, wordLine } from "./crmTab.js";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const TAP = "tw:min-h-[var(--zella-tap-min)]";

// a dashboard's shape, not a screenshot: the name is always written beside it
function Thumb({ rows }) {
  return (
    <span aria-hidden="true" className="tw:flex tw:h-20 tw:w-full tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-subtle)] tw:p-2">
      {rows.map((r, i) => {
        const cells = r.length === 1 && r[0] > 3 ? Array(r[0]).fill(1) : r;
        return <span key={i} className={`tw:flex tw:gap-1 ${cells.length > 3 ? "tw:h-3 tw:shrink-0" : "tw:min-h-0 tw:flex-1"}`}>{cells.map((w, j) => <span key={j} style={{ flex: w }} className="tw:rounded-sm tw:border tw:bg-card" />)}</span>;
      })}
    </span>
  );
}

function Preview({ industry, crm, records, dashboard }) {
  const groups = previewMenu(industry, crm, records), home = previewHome(industry, crm);
  return (
    <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
      <CardHeader className="tw:border-b tw:py-4"><H2>What {aName(industry.name)} business sees</H2>
        <CardDescription>Its menu and Home, with these settings and every module on. An example, not a real business.</CardDescription></CardHeader>
      <div className="tw:grid tw:md:grid-cols-[190px_minmax(0,1fr)]">
        <div role="group" aria-label={`${industry.name} menu`} className="tw:border-b tw:p-3 tw:text-sm tw:md:border-r tw:md:border-b-0">
          {groups.map((g) => (
            <div key={g.id} className="tw:mb-2">
              {g.label && <div className={`tw:px-2 tw:py-1 tw:text-xs ${g.id === "operations" ? "tw:font-medium" : "tw:text-muted-foreground"}`}>{g.label}</div>}
              {g.items.map((i) => (
                <div key={i.id} className={`tw:flex tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:px-2 tw:py-1.5 ${i.id === "home" ? "tw:bg-[var(--zella-primary-soft)] tw:font-medium" : g.id === "operations" ? "tw:bg-[var(--zella-subtle)]" : ""}`}>
                  <Icon name={i.icon} size="xs" /> <span className="tw:min-w-0 tw:truncate">{i.label}</span>
                </div>
              ))}
            </div>
          ))}
        </div>
        <div role="group" aria-label="Home in outline" className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3 tw:bg-[var(--zella-subtle)] tw:p-4">
          <div className="tw:font-semibold">Home</div>
          <div className="tw:grid tw:grid-cols-2 tw:gap-2 tw:xl:grid-cols-5">
            {home.figures.map((f) => <div key={f} className="tw:flex tw:flex-col tw:justify-between tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-card tw:p-3 tw:text-xs"><span className="tw:text-muted-foreground">{f}</span><span aria-hidden="true" className="tw:mt-2 tw:block tw:h-3 tw:w-8 tw:rounded-sm tw:bg-muted" /></div>)}
          </div>
          <div className="tw:grid tw:gap-2 tw:sm:grid-cols-3">
            {home.blocks.map(([t, d, w]) => (
              <div key={t} className={`tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-card tw:p-3 tw:text-sm ${w === 3 ? "tw:sm:col-span-3" : w === 2 ? "tw:sm:col-span-2" : ""}`}>
                <span className="tw:block tw:font-medium">{t}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{d}</span>
                <span aria-hidden="true" className="tw:mt-3 tw:flex tw:flex-col tw:gap-2">{[92, 78, 64].map((n) => <span key={n} className="tw:h-2 tw:rounded-sm tw:bg-muted" style={{ width: `${n}%` }} />)}</span>
              </div>
            ))}
          </div>
          <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">
            {dashboard?.built ? "" : `This is today's Home, the same for every industry. ${dashboard ? `The ${dashboard.name} layout isn't built yet.` : "Its own layout isn't built yet."}`}</p>
        </div>
      </div>
    </Card>
  );
}

// The dialogs' shared end: a reason, the server's refusal in words, Cancel and the action. A refusal because something
// changed meanwhile (409) reads the settings again, so the next try is on what is there now.
function ReasonDialog({ title, description, children, action, danger, disabled, wide, onRun, onClose, onStale }) {
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const submit = async () => {
    const r = reasonProblem(reason);
    if (r) return setError(r);
    setBusy(true); setError("");
    try { await onRun(reason.trim()); }
    catch (e) { setError(friendlyError(e)); if (e?.status === 409) onStale(); setBusy(false); }
  };
  return (
    <Dialog open onOpenChange={(o) => { if (!o && !busy) onClose(); }}>
      <DialogContent className={`zv tw:max-h-[calc(100dvh-32px)] tw:overflow-y-auto ${wide ? "tw:sm:max-w-3xl" : "tw:sm:max-w-lg"}`}>
        <DialogHeader><DialogTitle>{title}</DialogTitle><DialogDescription>{description}</DialogDescription></DialogHeader>
        <fieldset disabled={busy} className="tw:m-0 tw:flex tw:min-w-0 tw:flex-col tw:gap-4 tw:border-0 tw:p-0">
          {children}
          <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="crm-why">Reason</Label>
            <Textarea id="crm-why" rows={2} maxLength={REASON_MAX} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Why it changes. Kept in Audit logs." /></div>
        </fieldset>
        {error && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{error}</p>}
        <DialogFooter>
          <Button variant="outline" className={TAP} disabled={busy} onClick={onClose}>Cancel</Button>
          <Button variant={danger ? "destructive" : "default"} className={TAP} disabled={busy || disabled} onClick={submit}>{busy ? "Changing" : action}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

function DashboardDialog({ industry, crm, onDone, ...rest }) {
  const now = dashboardOf(crm.dashboard);
  const [to, setTo] = useState(crm.dashboard);
  const next = dashboardOf(to);
  const n = crm.businesses;
  return (
    <ReasonDialog wide {...rest} title={`Change ${industry.name}'s dashboard`} action={to === crm.dashboard ? "Change" : `Change to ${next.name}`} disabled={to === crm.dashboard}
      description={`Now: ${now?.name ?? "not known"}. ${n === 0 ? `No business uses ${industry.name} yet.` : `It reaches ${businessWord(n)}.`} ${next?.built === false ? `The ${next.name} layout isn't built yet: until it is, they keep today's Home.` : "They get the new layout the next time they open their CRM."} No customer, job or setting is changed.`}
      onRun={async (reason) => {
        const d = await callOwnerFunction("industry_dashboard_set", { industryId: industry.id, dashboard: to, expectedDashboard: crm.dashboard, reason });
        await onDone(`${industry.name} now uses the ${dashboardOf(d?.dashboard ?? to)?.name} dashboard.`, true);
      }}>
      <RadioGroup value={to} onValueChange={setTo} aria-label="Dashboard" className="tw:grid tw:grid-cols-1 tw:gap-3 tw:sm:grid-cols-3">
        {CRM_DASHBOARDS.map((d) => (
          <label key={d.key} htmlFor={`db-${d.key}`} className={`tw:flex tw:cursor-pointer tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-card)] tw:border tw:p-3 ${to === d.key ? "tw:border-primary tw:ring-1 tw:ring-primary" : ""}`}>
            <Thumb rows={d.rows} />
            <span className="tw:flex tw:items-start tw:gap-2"><RadioGroupItem id={`db-${d.key}`} value={d.key} className="tw:mt-0.5" />
              <span className="tw:text-sm"><span className="tw:block tw:font-medium">{d.name}{d.key === crm.dashboard ? " (now)" : ""}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{d.words}</span></span></span>
          </label>
        ))}
      </RadioGroup>
    </ReasonDialog>
  );
}

function PartDialog({ industry, crm, partKey, turnOn, onDone, ...rest }) {
  const part = crm.parts.find((p) => p.key === partKey);
  const row = partRows(crm.parts).find((p) => p.key === partKey);
  const lines = changeLines(part);
  // someone else already made the change while this was open
  const done = part.on === turnOn;
  return (
    <ReasonDialog {...rest} danger={!turnOn} disabled={done} title={`Turn ${row.name} ${turnOn ? "on" : "off"} for ${industry.name}?`} action={`Turn ${row.name} ${turnOn ? "on" : "off"}`}
      description={done ? `${row.name} is already ${turnOn ? "on" : "off"}.` : turnOn ? "New businesses start with it, and so do the ones that haven't chosen for themselves." : "New businesses start without it, and it goes at once from the ones that haven't chosen for themselves."}
      onRun={async (reason) => {
        await callOwnerFunction("industry_part_set", { industryId: industry.id, part: partKey, enabled: turnOn, expectedVersion: crm.version, losing: turnOn ? {} : part.change, reason });
        await onDone(`${row.name} is ${turnOn ? "on" : "off"} for ${industry.name}.`, false);
      }}>
      {!done && <div className="tw:text-sm">
        {lines.length ? <ul className="tw:m-0 tw:list-none tw:p-0">{lines.map((l) => <li key={l.key}><strong>{l.count}</strong> {l.verb} {l.name}</li>)}</ul>
          : <p className="tw:m-0">No business {turnOn ? "gets" : "loses"} anything today.</p>}
        <p className="tw:m-0 tw:mt-2 tw:text-muted-foreground">A business that chose it for itself keeps its choice, and each can change it in its own Settings. Nothing already recorded is deleted.</p>
      </div>}
    </ReasonDialog>
  );
}

export function IndustryCrm({ industry, canConfigure, onReload, onNotice }) {
  const [read, setRead] = useState({ loading: true });
  const [recs, setRecs] = useState({ loading: true });
  const [tick, setTick] = useState(0);
  const [dialog, setDialog] = useState(null);
  const reload = useCallback(() => setTick((t) => t + 1), []);
  useEffect(() => {
    let live = true;
    callOwnerFunction("industry_crm_get", { industryId: industry.id })
      .then((d) => { const crm = readCrmAnswer(d); if (!crm) throw new Error("unreadable"); if (live) setRead({ crm }); })
      .catch((e) => live && setRead({ error: e?.status === 403 ? "The CRM settings aren't readable with your role." : e?.status === 503 ? "The CRM settings aren't installed on the server yet." : "The CRM settings couldn't be read just now. Nothing was changed." }));
    callOwnerFunction("industry_records_get", { industryId: industry.id })
      .then((d) => { if (!Array.isArray(d?.types)) throw new Error("unreadable"); if (live) setRecs({ types: d.types }); })
      .catch(() => live && setRecs({ error: true }));
    return () => { live = false; };
  }, [industry.id, tick]);

  if (read.loading) return <div role="status" className="tw:grid tw:gap-4 tw:xl:grid-cols-[360px_minmax(0,1fr)]"><span className="tw:sr-only">Loading</span><Skeleton className="tw:h-96 tw:w-full" /><Skeleton className="tw:h-96 tw:w-full" /></div>;
  if (read.error) return (
    <Card><CardContent className="tw:flex tw:flex-col tw:items-start tw:gap-3 tw:text-sm"><p role="alert" className="tw:m-0">{read.error}</p>
      <Button variant="outline" className={TAP} onClick={() => { setRead({ loading: true }); reload(); }}>Try again</Button></CardContent></Card>
  );
  const { crm } = read, d = dashboardOf(crm.dashboard), canEdit = canConfigure && crm.can_edit === true;
  const done = async (words, listToo) => { setDialog(null); onNotice(words); reload(); if (listToo) await onReload(); };
  const shared = { industry, crm, onDone: done, onStale: reload, onClose: () => setDialog(null) };
  const recordLine = recs.loading ? "Loading" : recs.error ? "Couldn't be read just now." : recs.types.map((t) => t.plural).join(", ") || "None yet";
  return (
    <div className="tw:grid tw:items-start tw:gap-4 tw:xl:grid-cols-[360px_minmax(0,1fr)]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        <Card>
          <CardHeader><H2>CRM dashboard</H2><CardDescription>How Home and the {industry.name} pages are laid out.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            {d && <Thumb rows={d.rows} />}
            <div className="tw:flex tw:items-center tw:justify-between tw:gap-3">
              <span><span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-medium">{d?.name ?? "Not known"}{d && !d.built && <StatusBadge tone="warning">Not built yet</StatusBadge>}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{d?.words ?? "Reload the page to see it."}</span></span>
              {canEdit && <Button variant="outline" className={TAP} aria-label={`Change ${industry.name}'s dashboard`} onClick={() => { onNotice(""); setDialog({ kind: "dashboard" }); }}>Change</Button>}
            </div>
            {d && !d.built && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Until it's built, {industry.name} businesses keep today's Home.</p>}
          </CardContent>
        </Card>
        <Card className="tw:gap-0 tw:pb-0">
          <CardHeader className="tw:pb-4"><H2>Parts of the CRM</H2><CardDescription>What {industry.name} businesses start with. A business keeps anything it changed itself.</CardDescription></CardHeader>
          <ul className="tw:m-0 tw:list-none tw:divide-y tw:border-t tw:p-0">
            {partRows(crm.parts).map((p) => (
              <li key={p.key}><label className={`tw:flex tw:min-h-14 tw:items-center tw:justify-between tw:gap-3 tw:px-6 tw:py-2 ${canEdit && !p.waits ? "tw:cursor-pointer" : ""}`}>
                <span><span className="tw:block tw:text-sm tw:font-medium">{p.name}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{p.words}</span></span>
                <Switch aria-label={p.name} checked={p.on} disabled={!canEdit || Boolean(p.waits)} onCheckedChange={(v) => { onNotice(""); setDialog({ kind: "part", key: p.key, turnOn: v }); }} />
              </label></li>
            ))}
          </ul>
          {!canEdit && <p className="tw:m-0 tw:border-t tw:px-6 tw:py-3 tw:text-sm tw:text-muted-foreground">Changing these needs the configuration permission.</p>}
        </Card>
        <Card>
          <CardHeader><H2>Also shown in the CRM</H2></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-1 tw:text-sm">
            {[["Words", "words", wordLine(industry) || "The standard words"], ["Records", "records", recordLine]].map(([t, tab, v]) => (
              <div key={t} className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span className="tw:min-w-0"><span className="tw:block tw:font-medium">{t}</span><span className="tw:block tw:text-muted-foreground">{v}</span></span>
                <Button variant="ghost" className={TAP} aria-label={`${canConfigure ? "Edit" : "See"} ${t.toLowerCase()}`} onClick={() => navigate(industryPath(industry.slug, tab))}>{canConfigure ? "Edit" : "See"}</Button></div>
            ))}
            {recs.error && <div><Button variant="outline" className={TAP} onClick={reload}>Try again</Button></div>}
          </CardContent>
        </Card>
      </div>
      <Preview industry={industry} crm={crm} records={recs.types} dashboard={d} />
      {dialog?.kind === "dashboard" && <DashboardDialog key="dashboard" {...shared} />}
      {dialog?.kind === "part" && <PartDialog key={dialog.key} partKey={dialog.key} turnOn={dialog.turnOn} {...shared} />}
    </div>
  );
}
