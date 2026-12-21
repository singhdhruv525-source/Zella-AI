// Providers: every outside service Zella Voice uses, on one page, and one page per service (owner, 14 Dec 2026, its own
// sidebar item; owner approved mock-ups /dev/mockups/providers and /dev/mockups/provider-telnyx). Read only: keys show
// only as Added or Not added (the values stay in Supabase), switches and numbers change on the pages each service's
// "What the dashboard controls" links to. Words and rules: admin/providers.js.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Empty, EmptyDescription, EmptyHeader, EmptyTitle } from "@/components/ui/empty";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Skeleton } from "@/components/ui/skeleton";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../wizard/api";
import { rpc } from "./adminOps.jsx";
import { useRead } from "./aiphone/useRead";
import { navigate } from "../router";
import { formatDateTime } from "../ownerFormat.js";
import { viewerZone, zoneDay, zoneMidnight } from "../lib/time.js";
import { ErrorLog, VoicePrices, VoiceUse } from "./ProvidersVoice.jsx";
import { BudgetCard, CostHistoryCard } from "./ProvidersMoney.jsx";
import { SenderCard } from "./ProvidersSender.jsx";
import { SENDER_FOR } from "./messaging/messagingKit.js";
import { balanceFacts, budgetWords, lastSeenFact, statusPageFor, costWords, historyWords, providerAlerts, providerFromPath, providerPath, providerRow, providerRows, providerSummary, usageFacts, workflowRows } from "./providers.js";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
// the month is the viewer's own (their zone, AA23), never the device clock's
const thisMonth = () => zoneDay(new Date(), viewerZone()).slice(0, 7);
const monthStart = () => zoneMidnight(`${thisMonth()}-01`, viewerZone()).toISOString();

function CheckNote({ text }) {
  return text ? <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{text}</p> : null;
}

function useProviderReads() {
  const checklist = useRead(() => callOwnerFunction("go_live_checklist"), []);
  const health = useRead(() => rpc("zella_platform_health_summary"), []);
  const usage = useRead(() => callOwnerFunction("usage_summary", { from: monthStart() }), []);
  const settings = useRead(() => callOwnerFunction("platform_settings_list"), []);
  // Zella Voice's own counts for each service (provider_usage) and n8n's view of its workflows (n8n_status)
  const usageCounts = useRead(() => callOwnerFunction("provider_usage"), []);
  // money: Stripe's fees and the bills the two owners type in (both refused for anyone else)
  const costs = useRead(() => callOwnerFunction("provider_costs"), []);
  const bills = useRead(() => callOwnerFunction("provider_bills", { month: thisMonth() }), []);
  // Check again: the server checks Stripe, Cartesia and ElevenLabs itself (provider_check), then everything is read again
  const [checking, setChecking] = useState(false);
  const [checkNote, setCheckNote] = useState("");
  const n8n = useRead(() => callOwnerFunction("n8n_status"), []);
  // open alerts (the database raises one when a service fails twice in a row)
  const alerts = useRead(() => callOwnerFunction("alerts_list", { status: "open" }), []);
  // balances and allowances, the last update each service sent, its own status page, budgets and 6 months of costs
  const balances = useRead(() => callOwnerFunction("provider_balances"), []);
  const lastSeen = useRead(() => callOwnerFunction("provider_last_seen"), []);
  const statusPages = useRead(() => callOwnerFunction("provider_status_pages"), []);
  const budgets = useRead(() => callOwnerFunction("provider_budgets"), []);
  const costHistory = useRead(() => callOwnerFunction("provider_cost_history", { months: 6 }), []);
  const reads = { checklist: checklist.data, health: health.data, healthFailed: !health.data && !health.loading, settings: settings.data, alerts: alerts.data };
  const loading = checklist.loading && !checklist.data;
  const readAll = () => { checklist.reload(); health.reload(); usage.reload(); settings.reload(); usageCounts.reload(); n8n.reload(); costs.reload(); bills.reload(); alerts.reload(); balances.reload(); lastSeen.reload(); statusPages.reload(); budgets.reload(); costHistory.reload(); };
  const reload = async () => {
    setChecking(true); setCheckNote("");
    try {
      const out = await callOwnerFunction("provider_check");
      const n = Array.isArray(out?.results) ? out.results.length : 0;
      setCheckNote(n ? "Stripe, Cartesia and ElevenLabs were checked just now. The others are checked by n8n every 3 hours." : "");
    } catch (e) {
      setCheckNote(e?.message || "The services couldn't be checked just now. Nothing was changed.");
    } finally { setChecking(false); readAll(); }
  };
  const money = { costs: costs.data, costsRefused: costs.status === "refused", bills: bills.data };
  return { checklist, usage, usageCounts, n8n, alerts, balances, lastSeen, statusPages, budgets, costHistory, reads, loading, reload, checking, checkNote, money, bills, readAll };
}

function Tile({ label, value, loading }) {
  return (
    <Card className="tw:gap-1 tw:px-4 tw:py-4 tw:sm:px-6 tw:sm:py-5">
      <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
      {loading ? <Skeleton className="tw:h-8 tw:w-20" /> : <div className="tw:text-2xl tw:font-semibold tw:tabular-nums">{value}</div>}
    </Card>
  );
}

function ReadFailed({ onRetry }) {
  return (
    <Alert variant="destructive">
      <Icon name="error" size="sm" />
      <AlertTitle>The providers couldn't be read</AlertTitle>
      <AlertDescription>
        <p className="tw:m-0">Nothing was changed. Each service shows as Not known until the read works.</p>
        <Button variant="outline" size="sm" className="tw:mt-2" onClick={onRetry}>Try again</Button>
      </AlertDescription>
    </Alert>
  );
}

function ProviderList() {
  const { checklist, usage, usageCounts, alerts, balances, statusPages, budgets, reads, loading, reload, checking, checkNote, money } = useProviderReads();
  const alertCount = (key) => providerAlerts(key, alerts.data).rows.length;
  const rows = providerRows(reads);
  // a service each business connects shows how many have, from Zella Voice's own records
  const countLine = (r) => (r.kind === "business" || r.key === "google" || r.key === "microsoft" || r.key === "meta")
    ? usageFacts(r.key, usageCounts.status === "loading" ? null : usageCounts.data).map(([k, v]) => `${k}: ${v}`)[0] ?? "" : "";
  const sum = providerSummary(rows);
  const failed = checklist.status === "failed" || checklist.status === "refused" || checklist.status === "not_installed";
  // the UI Kit's integrations list (List 8): a search over the names and what each does, and an empty state
  const [query, setQuery] = useState("");
  const q = query.trim().toLowerCase();
  const shown = q ? rows.filter((r) => `${r.name} ${r.what}`.toLowerCase().includes(q)) : rows;
  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <header className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-4">
        <PageHeader title="Providers" summary="Every outside service Zella Voice uses. Keys stay in Supabase and only show as Added or Not added." />
        <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={checking} onClick={reload}><Icon name="refresh" size="sm" /> {checking ? "Checking" : "Check again"}</Button>
      </header>
      <CheckNote text={checkNote} />
      {failed && <ReadFailed onRetry={reload} />}
      <div className="tw:grid tw:grid-cols-3 tw:gap-2 tw:sm:gap-4">
        <Tile label="Connected" loading={loading} value={sum.connected === null ? "Not known" : `${sum.connected} of ${sum.total}`} />
        <Tile label="Needs you" loading={loading} value={sum.needsYou === null ? "Not known" : String(sum.needsYou)} />
        <Tile label="Not known" loading={loading} value={String(sum.unknown)} />
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:gap-3 tw:border-b tw:px-6 tw:py-4">
          <div className="tw:flex tw:flex-col tw:gap-1">
            <H2>Services</H2>
            <CardDescription>{rows.length} outside services. {sum.elsewhere} of them are set up in n8n, in Vapi or by each business, or not in use yet, so they aren't counted above.</CardDescription>
          </div>
          <InputGroup className="tw:max-w-sm">
            <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
            <InputGroupInput aria-label="Search services" placeholder="Search services" value={query} onChange={(e) => setQuery(e.target.value)} />
          </InputGroup>
        </CardHeader>
        {shown.length === 0 && (
          <Empty className="tw:py-8">
            <EmptyHeader><EmptyTitle>No service matches "{query.trim()}"</EmptyTitle><EmptyDescription>Try another name, like Telnyx or Stripe.</EmptyDescription></EmptyHeader>
          </Empty>
        )}
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:p-0">
          {shown.map((r) => (
            <li key={r.key} data-provider={r.key} className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-4 tw:gap-y-2 tw:px-6 tw:py-4">
              <span className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={r.icon} /></span>
              <div className="tw:min-w-0 tw:flex-1 tw:basis-48">
                <div className="tw:font-medium">{r.name}</div>
                <div className="tw:text-sm tw:text-muted-foreground">{r.what}</div>
              </div>
              <div className="tw:w-32 tw:text-sm">
                <div className="tw:text-muted-foreground">This month</div>
                <div className="tw:tabular-nums">{loading ? "Loading" : costWords(r.key, usage.data, { refused: usage.status === "refused", ...money })}</div>
              </div>
              <div className="tw:flex tw:w-56 tw:flex-col tw:items-start tw:gap-1">
                {loading ? <Skeleton className="tw:h-5 tw:w-24" /> : <StatusBadge tone={r.tone}>{r.status}</StatusBadge>}
                {!loading && r.needs && <span className="tw:text-sm tw:text-muted-foreground">{r.needs}</span>}
                {!loading && statusPageFor(r.key, statusPages.data)?.problem && (
                  <>
                    <StatusBadge tone={statusPageFor(r.key, statusPages.data).tone}>Outage reported</StatusBadge>
                    <span className="tw:text-sm tw:text-muted-foreground">{`${r.name} reports: ${statusPageFor(r.key, statusPages.data).description}`}</span>
                  </>
                )}
                {!loading && balanceFacts(r.key, balances.data).some(([, , low]) => low) && <StatusBadge tone="warning">{r.key === "telnyx" ? "Balance low" : "Allowance nearly used"}</StatusBadge>}
                {!loading && ["warning", "danger"].includes(budgetWords(r.key, budgets.data)?.tone) && <StatusBadge tone={budgetWords(r.key, budgets.data).tone}>{`Budget: ${budgetWords(r.key, budgets.data).text}`}</StatusBadge>}
                {!loading && alertCount(r.key) > 0 && <StatusBadge tone="danger">{alertCount(r.key) === 1 ? "1 open alert" : `${alertCount(r.key)} open alerts`}</StatusBadge>}
                {!loading && countLine(r) && <span className="tw:text-sm tw:text-muted-foreground">{countLine(r)}</span>}
              </div>
              <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" aria-label={`Open ${r.name}`} onClick={() => navigate(providerPath(r.key))}>Open</Button>
            </li>
          ))}
        </ul>
      </Card>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">
        This month shows the voice cost estimate for Vapi and Telnyx, Stripe's fees, and any bill an owner typed in on a service's page. Costs are shown to the two Zella Voice owners only.
      </p>
    </section>
  );
}

function Facts({ rows }) {
  return (
    <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
      {rows.map(([k, v]) => (
        <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0 tw:min-w-0 tw:text-right tw:[overflow-wrap:anywhere]">{v}</dd></div>
      ))}
    </dl>
  );
}

function History({ p }) {
  const h = useRead(() => callOwnerFunction("provider_history", { provider: p.key }), [p.key]);
  return (
    <Card>
      <CardHeader><H2>History</H2><CardDescription>What changed for {p.name} in Zella Voice, and who did it. Everything is in Audit logs.</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
        {h.status === "loading" ? <Skeleton className="tw:h-10 tw:w-full" />
          : h.status === "refused" ? <p className="tw:m-0 tw:text-muted-foreground">History needs the Audit logs permission.</p>
          : !h.data || (h.data.tracked !== false && !Array.isArray(h.data.rows)) ? <p className="tw:m-0 tw:text-muted-foreground">History couldn't be read just now. Nothing was changed.</p>
          : h.data.tracked === false ? <p className="tw:m-0 tw:text-muted-foreground">Zella Voice doesn't keep a change history for {p.name} yet.</p>
          : h.data.rows.length === 0 ? <p className="tw:m-0 tw:text-muted-foreground">Nothing has changed yet.</p>
          : h.data.rows.map((r) => (
            <div key={r.id} className="tw:flex tw:flex-col tw:gap-x-4 tw:gap-y-0.5 tw:py-2 tw:first:pt-0 tw:sm:flex-row tw:sm:items-baseline">
              <span className="tw:text-muted-foreground tw:sm:w-44 tw:sm:shrink-0">{formatDateTime(r.created_at)}</span>
              <span className="tw:min-w-0 tw:sm:flex-1">{historyWords(r.action)}</span>
              <span className="tw:min-w-0 tw:text-muted-foreground tw:[overflow-wrap:anywhere]">{r.actor ?? (r.system ? "Zella Voice" : "An admin no longer listed")}</span>
            </div>
          ))}
      </CardContent>
    </Card>
  );
}

// The two owners type in this month's bill for a service whose cost Zella Voice doesn't track (provider_bill_set;
// the database checks who and records it in Audit logs).
function BillForm({ p, bills, onSaved }) {
  const saved = (Array.isArray(bills.rows) ? bills.rows : []).find((b) => b.provider === p.key);
  const [amount, setAmount] = useState(saved ? (Number(saved.amount_cents) / 100).toFixed(2) : "");
  const [note, setNote] = useState(saved?.note ?? "");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState("");
  const save = async () => {
    const dollars = amount.trim().replace(/[$,]/g, "");
    if (!/^\d+(\.\d{1,2})?$/.test(dollars)) { setMsg("Enter the bill in dollars, like 20 or 20.50. Nothing was saved."); return; }
    setBusy(true); setMsg("");
    try {
      await callOwnerFunction("provider_bill_set", { provider: p.key, month: thisMonth(), amountCents: Math.round(Number(dollars) * 100), note: note.trim() || undefined });
      setMsg("Saved. Recorded in Audit logs."); onSaved?.();
    } catch (e) { setMsg(e?.message || "Not saved. Try again."); }
    finally { setBusy(false); }
  };
  return (
    <fieldset disabled={busy} className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:border-0 tw:border-t tw:p-0 tw:pt-3">
      <Label htmlFor={`bill-${p.key}`}>This month's bill from {p.name}</Label>
      <Input id={`bill-${p.key}`} inputMode="decimal" placeholder="$0.00" value={amount} onChange={(e) => setAmount(e.target.value)} className="tw:min-h-[var(--zella-tap-min)]" />
      <Label htmlFor={`bill-note-${p.key}`}>Note (optional)</Label>
      <Input id={`bill-note-${p.key}`} maxLength={200} value={note} onChange={(e) => setNote(e.target.value)} className="tw:min-h-[var(--zella-tap-min)]" />
      <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" onClick={save}>{busy ? "Saving" : saved ? "Update bill" : "Save bill"}</Button>
      {msg && <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">{msg}</p>}
    </fieldset>
  );
}

function n8nSummary(n8n) {
  if (!n8n) return "Not available";
  if (n8n.configured === false) return "n8n's key isn't added, so Zella Voice can't read its workflows";
  if (n8n.ok !== true) return "n8n couldn't be read just now";
  const w = Array.isArray(n8n.workflows) ? n8n.workflows : [];
  const on = w.filter((x) => x.active).length, failed = w.filter((x) => x.active && ["error", "crashed"].includes(x.lastExecution?.status)).length;
  return `${w.length} workflows: ${on} on, ${w.length - on} off${failed ? `, ${failed} whose last run failed` : ""}`;
}

function OpenAlerts({ p, alerts }) {
  const a = providerAlerts(p.key, alerts.data);
  if (alerts.status === "loading" || (a.state === "ok" && !a.rows.length && !a.partial)) return null;
  return (
    <Alert variant={a.rows.length ? "destructive" : "default"}>
      <Icon name={a.rows.length ? "error" : "info"} size="sm" />
      <AlertTitle>{a.state !== "ok" ? "Open alerts couldn't be read" : a.rows.length ? `${a.rows.length === 1 ? "1 open alert" : `${a.rows.length} open alerts`} for ${p.name}` : "Some alerts weren't read"}</AlertTitle>
      <AlertDescription>
        {a.rows.map((x) => <p key={x.id} className="tw:m-0">{x.title}{x.detail ? `: ${x.detail}` : ""}{x.last_seen_at ? `. Last seen ${formatDateTime(x.last_seen_at)}.` : "."}</p>)}
        {a.partial && <p className="tw:m-0">There are more open alerts than this page reads; see them all in Operations.</p>}
        <Button variant="outline" size="sm" className="tw:mt-2" onClick={() => navigate("/operations")}>Open in Operations</Button>
      </AlertDescription>
    </Alert>
  );
}

function ProviderDetail({ p, me }) {
  const { checklist, usage, usageCounts, n8n, alerts, balances, lastSeen, statusPages, budgets, costHistory, reads, loading, reload, checking, checkNote, money, bills, readAll } = useProviderReads();
  const seen = lastSeenFact(p.key, lastSeen.status === "loading" ? null : lastSeen.data);
  const page = statusPageFor(p.key, statusPages.data);
  const balance = balanceFacts(p.key, balances.status === "loading" ? null : balances.data);
  const [said, setSaid] = useState("");
  const facts = usageFacts(p.key, usageCounts.status === "loading" ? null : usageCounts.data);
  const flows = workflowRows(p.key, n8n.status === "loading" ? null : n8n.data);
  const r = providerRow(p, reads);
  const failed = checklist.status === "failed" || checklist.status === "refused" || checklist.status === "not_installed";
  const keyTone = { Added: "success", "Not added": "neutral", "Not known": "neutral" };
  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
      <div>
        <Button variant="ghost" size="sm" className="tw:-ms-3 tw:min-h-[var(--zella-tap-min)]" onClick={() => navigate(providerPath(null))}>
          <Icon name="arrow_back" size="sm" /> Providers
        </Button>
      </div>
      <header className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:flex tw:items-center tw:gap-3">
          <span className="tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={p.icon} /></span>
          <div>
            <h1 className="tw:m-0 tw:text-[length:var(--zella-text-page)] tw:font-bold">{p.name}</h1>
            <p className="tw:m-0 tw:text-muted-foreground">{p.what}</p>
          </div>
        </div>
        <div className="tw:flex tw:items-center tw:gap-2">
          {loading ? <Skeleton className="tw:h-5 tw:w-24" /> : <StatusBadge tone={r.tone}>{r.status}</StatusBadge>}
          <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" disabled={checking} onClick={reload}><Icon name="refresh" size="sm" /> {checking ? "Checking" : "Check again"}</Button>
        </div>
      </header>
      <CheckNote text={checkNote} />
      <CheckNote text={said} />
      {failed && <ReadFailed onRetry={reload} />}
      <OpenAlerts p={p} alerts={alerts} />
      {page?.problem && (
        <Alert><Icon name="campaign" size="sm" /><AlertTitle>{p.name} reports a problem on its own status page</AlertTitle>
          <AlertDescription><p className="tw:m-0">{page.description}. This is {p.name}'s report, not something in Zella Voice's setup.</p>
            <a href={page.url} target="_blank" rel="noreferrer" className="tw:underline">Open {p.name}'s status page</a></AlertDescription></Alert>
      )}
      {!loading && r.needs && r.needsYou && !providerAlerts(p.key, alerts.data).rows.length && (
        <Alert><Icon name="warning" size="sm" /><AlertTitle>Needs you</AlertTitle><AlertDescription>{r.needs}.</AlertDescription></Alert>
      )}
      <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        <Card>
          <CardHeader><H2>What the dashboard controls</H2><CardDescription>Each opens the page where it's changed. Every change there is recorded in Audit logs.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:divide-y">
            {p.controls.map((c) => (
              <div key={c.title} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3 tw:first:pt-0 tw:last:pb-0">
                <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{c.title}</div><div className="tw:text-sm tw:text-muted-foreground">{c.detail}</div></div>
                <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]" aria-label={`Open ${c.title}`} onClick={() => navigate(c.path)}>Open</Button>
              </div>
            ))}
          </CardContent>
        </Card>
        {(flows.length > 0 || p.key === "n8n") && (
          <Card>
            <CardHeader><H2>n8n workflows</H2><CardDescription>{p.key === "n8n" ? "Read from n8n itself." : `The background workflows that use ${p.name}, as n8n reports them.`}</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
              {p.key === "n8n" ? <p className="tw:m-0">{n8n.status === "loading" ? "Loading" : n8nSummary(n8n.data)}</p>
                : flows.map((f) => (
                  <div key={f.name} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:py-2 tw:first:pt-0">
                    <span>{f.name}</span>
                    <span className="tw:flex tw:items-center tw:gap-2">
                      {f.at && <span className="tw:text-muted-foreground">{formatDateTime(f.at)}</span>}
                      <StatusBadge tone={f.tone}>{n8n.status === "loading" ? "Loading" : f.state}</StatusBadge>
                    </span>
                  </div>
                ))}
            </CardContent>
          </Card>
        )}
        {(p.key === "vapi" || p.key === "telnyx") && <VoiceUse provider={p.key} />}
        {p.key === "vapi" && <VoicePrices onSaid={setSaid} />}
        {(p.key === "vapi" || p.key === "telnyx") && <ErrorLog provider={p.key} me={me} />}
        {costHistory.data && p.kind !== "unused" && <CostHistoryCard p={p} history={costHistory.data} />}
        <History p={p} />
        </div>
        <div className="tw:flex tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><H2>Connection</H2><CardDescription>Keys are never shown, only whether they're added.</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3">
              {r.keys.length === 0 && <p className="tw:m-0 tw:text-sm">{r.kind === "host" ? "Zella Voice runs on Supabase: this page loaded from it." : `${r.needs}.`}</p>}
              {r.keys.map((k) => (
                <div key={k.key} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-sm">
                  <span>{k.label}</span>{loading ? <Skeleton className="tw:h-5 tw:w-16" /> : <StatusBadge tone={keyTone[k.state]}>{k.state}</StatusBadge>}
                </div>
              ))}
              <Facts rows={[["Health", loading ? "Loading" : r.health], ...(r.checkedAt ? [["Last check", formatDateTime(r.checkedAt)]] : []),
                ...(seen ? [["Last update received", lastSeen.status === "loading" ? "Loading" : seen.word ?? formatDateTime(seen.at)]] : []),
                ...balance.map(([k, v, low]) => [k, low ? <span key={k} className="tw:font-medium tw:text-[var(--zella-warning)]">{v}, low</span> : v]),
                ...(page ? [[`${p.name}'s status page`, <a key="sp" href={page.url} target="_blank" rel="noreferrer" className="tw:underline">{page.description}</a>]] : [])]} />
            </CardContent>
          </Card>
          {/* the sender number and address, moved here from Messaging (owner, 20 Dec 2026): an owner changes them with a reason */}
          {SENDER_FOR[p.key] && <SenderCard settingKey={SENDER_FOR[p.key]} settings={reads.settings} onSaved={readAll} />}
          {r.switches.length > 0 && (
            <Card>
              <CardHeader><H2>Switches</H2><CardDescription>Turned on and off in AI and phone, Switches.</CardDescription></CardHeader>
              <CardContent>
                <Facts rows={r.switches.map((s) => [s.label, loading ? "Loading" : s.on === null ? "Not known" : s.on ? "On" : "Off"])} />
              </CardContent>
            </Card>
          )}
          {facts.length > 0 && (
            <Card>
              <CardHeader><H2>In Zella Voice</H2><CardDescription>Counted from Zella Voice's own records.</CardDescription></CardHeader>
              <CardContent><Facts rows={facts.map(([k, v]) => [k, usageCounts.status === "loading" ? "Loading" : v])} /></CardContent>
            </Card>
          )}
          {budgets.data && p.kind !== "unused" && <BudgetCard p={p} budgets={budgets.data} onSaved={readAll} />}
          <Card>
            <CardHeader><H2>This month</H2></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3">
              <Facts rows={[["Cost", loading ? "Loading" : costWords(p.key, usage.data, { refused: usage.status === "refused", ...money })]]} />
              {bills.data && !["vapi", "telnyx"].includes(p.key) && p.kind !== "unused" && <BillForm p={p} bills={bills.data} onSaved={readAll} />}
            </CardContent>
          </Card>
        </div>
      </div>
    </section>
  );
}

// /providers and /providers/<key>; an unknown key reads as not found.
export default function ProvidersPage({ sub, me }) {
  if (!sub) return <ProviderList />;
  const p = providerFromPath(sub);
  if (!p) {
    return (
      <section className="owner-page zv tw:flex tw:flex-col tw:gap-4">
        <PageHeader title="Provider not found" summary="There's no outside service with that address." />
        <div><Button variant="outline" onClick={() => navigate(providerPath(null))}>Back to Providers</Button></div>
      </section>
    );
  }
  // keyed by the service, so its forms (budget, bill, note) start fresh on every service (CodeAnt on #862)
  return <ProviderDetail key={p.key} p={p} me={me} />;
}
