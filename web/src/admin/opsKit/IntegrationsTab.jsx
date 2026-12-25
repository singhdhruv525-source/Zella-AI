// Operations, Integrations (owner, 20 Dec 2026; was the Integrations page, same read): what each business asked for
// during setup and which services are actually connected, and the integration records. Read only: this tab never
// starts a provider sign in or connection. Vendors are named with their role; a provider's own error text is kept
// inside a folded "For the engineer" detail.
import { Button } from "@/components/ui/button";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { NOT_TRACKED } from "../../connectionState.js";
import { humanize } from "../../copy/labels";
import { formatDateTime } from "../../ownerFormat";
import { formatInstant, viewerZone } from "../../lib/time";
import { useRefreshable } from "../loadState";
import { countOf, emptyText, metric } from "../loadStatus";
import { DataTable, ErrorNote, Metric, Muted, Panel, Pill } from "./kit.jsx";
import { TAP, crmRows, requestRows, requestsHidden, vendorWords } from "./opsWords.js";
import { EmptyValue, ago, rpc, useLoad } from "../adminOps";
import { countWord } from "../../lib/format.js";
import { STATUSES, STATUS_TONE, label } from "../../supportLabels";

const PHONE_LABELS = { new_number: "New number", forward: "Forwarding", call_forwarding: "Forwarding", existing_number: "Forwarding" };
const LEAD_LABELS = { meta: "Meta, for Facebook and Instagram leads", website: "Website", google: "Google" };
const clock = (d) => (d ? formatInstant(d, viewerZone(), { style: "time", label: true }) : "");

// Plain text with a small dot (owner approved 25 Nov 2026): green when connected, grey when not yet. The words say it.
function Need({ wanted, connected, label, available = true }) {
  if (!wanted) return <EmptyValue label="None" />;
  const dot = <span aria-hidden="true" className={`tw:inline-block tw:size-2 tw:shrink-0 tw:rounded-full ${available && connected ? "tw:bg-[var(--zella-success)]" : "tw:bg-muted-foreground"}`} />;
  return (
    <span className="tw:flex tw:items-center tw:gap-1.5" data-need={!available ? "not_available" : connected ? "connected" : "not_connected"}>
      {dot}<span>{label}{!available ? <span className="tw:text-muted-foreground">, not available</span> : !connected && <span className="tw:text-muted-foreground">, not connected</span>}</span>
    </span>
  );
}

// a phone setup choice in words; an unknown one reads in words too, never as its stored key
const phoneLabel = (v) => PHONE_LABELS[v] ?? humanize(v);

// Read only: this tab only reads what the server reports.
const loadIntegrations = () => callOwnerFunction("integrations_overview");

// What businesses told the Zella Voice team on their own Integrations page (D-387; zella_admin_integration_asks, sql/zella_integrations_page.sql): the CRM each one uses today,
// most named first, and the notes they sent, each a ticket in Support. Its own read: when it fails these two cards say so with Try again and the rest of the tab stays.
const Unread = ({ load, children }) => (load.error ? <ErrorNote error={`Could not load this: ${load.error}`} onRetry={load.reload} /> : load.loading || !load.data ? <Muted role="status">Loading</Muted> : children);

function Asks({ business, onOpenTicket }) {
  const load = useLoad(() => rpc("zella_admin_integration_asks"), []);
  const crms = crmRows(load.data), requests = requestRows(load.data), most = Math.max(1, ...crms.map((c) => c.businesses));
  return (
    <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-2" data-integration-asks>
      <Panel title="Other CRMs businesses use" description="What businesses told us on their Integrations page. Build the ones asked for most.">
        <Unread load={load}>
          {crms.length ? (
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:p-0 tw:text-sm">
              {crms.map((c) => (
                <li key={c.name} className="tw:flex tw:flex-col tw:gap-2">
                  <span className="tw:flex tw:justify-between tw:gap-3"><span className="tw:min-w-0 tw:font-medium tw:[overflow-wrap:anywhere]">{c.name}</span><span className="tw:whitespace-nowrap tw:text-muted-foreground">{countWord(c.businesses, "business", "businesses")}</span></span>
                  <span aria-hidden="true" className="tw:block tw:h-2 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-border)]"><span className="tw:block tw:h-full tw:rounded-full tw:bg-[var(--zella-info)]" style={{ width: `${(c.businesses / most) * 100}%` }} /></span>
                </li>
              ))}
            </ul>
          ) : <Muted>No business has named another CRM yet.</Muted>}
        </Unread>
      </Panel>
      <Panel title="Integration requests" description="Notes businesses sent. Each one is a ticket in Support.">
        <Unread load={load}>
          {requestsHidden(load.data) ? <Muted>You need Support access to see integration requests.</Muted> : requests.length ? (
            <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:text-sm">
              {requests.map((r) => (
                <li key={r.ticket_id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3 tw:first:pt-0 tw:last:pb-0">
                  <span aria-hidden="true" className="tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:bg-[var(--zella-primary-soft)] tw:text-foreground"><Icon name="add_link" size="sm" /></span>
                  <span className="tw:min-w-0 tw:flex-1 tw:basis-40">
                    <span className="tw:block tw:font-medium">{r.business_id && r.business_name ? business(r.business_id, r.business_name) : r.business_name || "A business"}</span>
                    <span className="tw:block tw:text-muted-foreground tw:[overflow-wrap:anywhere]">{r.text || "No note"}</span>
                  </span>
                  <span className="tw:flex tw:flex-col tw:items-end tw:gap-1 tw:text-xs tw:text-muted-foreground tw:whitespace-nowrap tw:max-sm:hidden">{ago(r.created_at)}{r.status && <Pill tone={STATUS_TONE[r.status] ?? "neutral"}>{label(STATUSES, r.status)}</Pill>}</span>
                  {onOpenTicket && <Button type="button" variant="outline" className={TAP} aria-label={`Open the request from ${r.business_name || "this business"} in Support`} onClick={() => onOpenTicket(r.ticket_id)}>Open</Button>}
                </li>
              ))}
            </ul>
          ) : <Muted>No integration requests yet.</Muted>}
        </Unread>
      </Panel>
    </div>
  );
}

// onOpenTicket(ticketId): opens that ticket in Support; not given to an admin who can't open Support, and then no Open button is drawn
export default function IntegrationsTab({ onOpenBusiness, onOpenTicket }) {
  const state = useRefreshable(loadIntegrations);
  const { data } = state;
  const connections = Array.isArray(data?.connections) ? data.connections : null;
  const requests = Array.isArray(data?.requests) ? data.requests.filter((r) => r.setupDone) : null;
  // Connected comes from the server's one definition (docs/PRODUCT.md §9.1). Email isn't tracked, so it never counts.
  const available = data?.connectionsAvailable !== false;
  const counts = data?.counts ?? null;
  const waiting = available ? countOf(requests,
    (r) => !r.phone.connected || !r.voice.connected || (r.calendar.wanted && !r.calendar.connected) ||
      r.leads.wanted.some((l) => !r.leads.connected.includes(l))
  ) : null;
  const business = (id, name) => <Button type="button" variant="link" className={`${TAP} tw:h-auto tw:p-0 tw:text-left tw:whitespace-normal`} onClick={() => onOpenBusiness(id)}>{name}</Button>;

  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {state.status === "failed" && <div data-load="failed"><ErrorNote error={`Could not load integrations: ${state.error}`} onRetry={state.reload} /></div>}
      {state.status === "stale" && (
        <Alert role="status" data-load="stale"><Icon name="history" size="sm" /><AlertTitle>Showing integrations from {clock(state.lastOk)}</AlertTitle>
          <AlertDescription className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">The latest refresh failed ({state.error}); it may be out of date.
            <Button type="button" variant="outline" size="sm" className={TAP} onClick={state.reload} disabled={state.loading}>{state.loading ? "Trying again" : "Try again"}</Button></AlertDescription></Alert>
      )}
      {state.lastOk && <Muted data-load-updated>{state.status === "stale" ? "Last updated" : "Updated"} {clock(state.lastOk)}</Muted>}

      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Metric label="Numbers linked" value={String(metric(counts?.vapi_linked, state))} note={typeof counts?.phone === "number" ? `${counts.phone} with an active number` : state.status === "loading" ? "…" : "Not available"} />
        <Metric label="Live" value={String(metric(counts?.live, state))} note={typeof counts?.answering === "number" ? `${counts.answering} answered a call in 7 days` : state.status === "loading" ? "…" : "Answering not available"} />
        <Metric label="Needs attention" value={String(metric(counts?.problems, state))} note="Connections in error or disconnected" tone={counts?.problems ? "danger" : null} />
        <Metric label="Waiting to connect" value={String(metric(waiting, state))} note="Businesses with requests pending" />
      </div>

      <Asks business={business} onOpenTicket={onOpenTicket} />

      <Panel title="Asked for and connected" description="From each business's Phone and integrations setup step. The voice column is Vapi, the voice provider.">
        <DataTable rows={requests} rowKey={(r) => r.businessId}
          empty={emptyText(state, requests ? "No business has completed the Phone and integrations step yet." : "Not reported.", "integrations")}
          columns={[
            ["Business", (r) => business(r.businessId, r.businessName)],
            ["Phone number", (r) => <Need available={available} wanted={r.phone.wanted} connected={r.phone.connected} label={phoneLabel(r.phone.wanted)} />],
            ["Voice", (r) => <><Need available={available} wanted={r.voice.wanted} connected={r.voice.connected} label="Linked to the voice provider" />
              {available && r.voice.connected && <div className="tw:text-xs tw:text-muted-foreground">{r.voice.answering ? "Answering" : "No call answered in 7 days"}</div>}</>],
            ["Calendar", (r) => <Need available={available} wanted={r.calendar.wanted} connected={r.calendar.connected} label={r.calendar.wanted === "google" ? "Google Calendar" : "Outlook or Microsoft Calendar"} />],
            ["Email", (r) => (r.email?.wanted ? <span>{r.email.wanted === "gmail" ? "Gmail" : "Outlook email"}<span className="tw:text-muted-foreground">, {NOT_TRACKED.toLowerCase()}</span></span> : <EmptyValue label="None" />)],
            ["Lead sources", (r) => (r.leads.wanted.length ? <div className="tw:flex tw:flex-col tw:gap-1">{r.leads.wanted.map((l) => <Need key={l} available={available} wanted connected={r.leads.connected.includes(l)} label={LEAD_LABELS[l] ?? humanize(l)} />)}</div> : <EmptyValue label="None" />)],
          ]} />
      </Panel>

      <Panel title="Integration records" description="Store and other provider connections. Numbers, calendars and lead sources are counted above.">
        <DataTable rows={connections}
          empty={emptyText(state, connections ? "Nothing connected yet. Connections are made when a business goes live." : "Not reported.", "integrations")}
          columns={[
            ["Business", (c) => business(c.business_id, c.business_name)],
            ["Provider", (c) => vendorWords(c.provider)],
            ["Kind", (c) => humanize(c.integration_type)],
            ["Status", (c) => <Pill tone={c.status === "active" ? "success" : c.status === "error" ? "danger" : "neutral"}>{humanize(c.status)}</Pill>],
            ["Last sync", (c) => (c.last_synced_at ? formatDateTime(c.last_synced_at) : <span className="tw:text-muted-foreground">Never</span>)],
            ["Problem", (c) => (c.error_message
              ? <details data-engineer><summary className={`${TAP} tw:flex tw:cursor-pointer tw:items-center`}>A problem was reported</summary><p className="tw:m-0 tw:text-xs tw:text-muted-foreground">For the engineer: {c.error_message}</p></details>
              : <EmptyValue label="None" />)],
          ]} />
      </Panel>
    </div>
  );
}
