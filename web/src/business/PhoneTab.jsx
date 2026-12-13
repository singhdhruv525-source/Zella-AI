// One business's page, Phone & integrations tab, in the kit's layout (owner-approved mock-ups KitBusinessTabs2.jsx and
// KitBusinessSetupTabs.jsx): each connection as a card with its state in a word, then what the business asked for in
// setup, its phone numbers and any other provider records. Before live a strip says what the server's go live checks
// still want here; after live, connections the server counts as needing attention lead the tab. The page shell passes
// what it worked out from business_detail.
import { formatDateTime } from "../ownerFormat";
import { humanize } from "../copy/labels";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { NumbersCard } from "./OverviewCards";
import { label } from "./shared";
import { Facts, Notice, Section, ToDo } from "./kit";
import { connectionCards, connectionProblems, sectionTodo, wentLive } from "./sectionKit.js";

// The one definition of connected, answering and live (sql/zella_connection_state.sql, docs/PRODUCT.md §9.1), the same
// the Overview, AI receptionists and Integrations pages read: business_detail's `connections`, as one card each
// (sectionKit.js connectionCards). edit(step, text, kit): the page's Edit button for the Phone & integrations step.
export function ConnectionsCard({ connections, edit = () => null }) {
  if (!connections || !connections.available || !connections.state) {
    return (
      <Section title="Connections">
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Connection checks aren't switched on yet. Ask the Zella Voice team.</p>
      </Section>
    );
  }
  const c = connections.state;
  const cards = connectionCards(connections);
  return (
    <section aria-labelledby="bd-conn-title" className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3">
      <div>
        <h2 id="bd-conn-title" className="tw:m-0 tw:text-base tw:font-semibold">Connections</h2>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">{c.live ? "Live: the AI receptionist answers this business's calls." : "Not live yet. Each card says what is missing."}</p>
      </div>
      <ul className="tw:m-0 tw:grid tw:list-none tw:gap-4 tw:p-0 tw:md:grid-cols-2 tw:xl:grid-cols-3">
        {cards.map((c) => {
          // the setup step changes the number, the calendar and the lead sources; the rest follow from them
          const action = ["phone", "calendar", "leads"].includes(c.key) ? edit("integrations", c.ok ? "Manage" : c.key === "phone" ? "Set up" : "Connect", true) : null;
          return (
            <li key={c.key} className="tw:min-w-0">
              <Card className="tw:h-full tw:gap-3 tw:px-6">
                <div className="tw:flex tw:items-start tw:justify-between tw:gap-2">
                  <span className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]" aria-hidden="true"><Icon name={c.icon} /></span>
                  <StatusBadge tone={c.tone}>{c.word}</StatusBadge>
                </div>
                <div className="tw:min-w-0">
                  <h3 className="tw:m-0 tw:text-sm tw:font-medium tw:text-foreground">{c.name}</h3>
                  <p className="tw:m-0 tw:text-sm tw:break-words tw:text-muted-foreground">{c.text}</p>
                </div>
                {action && <div className="tw:mt-auto">{action}</div>}
              </Card>
            </li>
          );
        })}
      </ul>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Email isn't tracked: there is no mailbox connection to check.</p>
    </section>
  );
}

export default function PhoneTab({ data, b, setupData, phone, esc, can, businessId, checks, canManage, isCancelled, setupDone, onOpenSetup, edit = () => null }) {
  const connections = data.connections;
  const problems = connectionProblems(connections) ?? 0;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {!wentLive(b) && (
        <ToDo todo={sectionTodo(checks, "phone")}
          action={canManage && !isCancelled && !setupDone && <Button type="button" variant="outline" size="sm" onClick={() => onOpenSetup(b.id)}>Continue setup</Button>} />
      )}
      {wentLive(b) && problems > 0 && (
        <Notice tone="warning" icon="error" title={`${problems} ${problems === 1 ? "connection needs" : "connections need"} attention.`}>
          Disconnected or in error. The business can reconnect them in Settings, Integrations.
        </Notice>
      )}
      <ConnectionsCard connections={data.connections} edit={edit} />

      <Section title="Setup choices" description="What the business asked for during setup." action={edit("integrations", "Edit in setup", true)}>
        {setupData.integrations ? (
          <Facts rows={[
            ["Phone setup", label(phone?.mode)],
            ...(phone?.mode !== "new_number"
              ? [["Forward from", phone?.forward_from || phone?.existing_number], ["Forward when", label(phone?.forward_when)]]
              : []),
            ["Preferred area code", phone?.area_code],
            ["Call transfer number", setupData.integrations.transfer_number],
            ["Calendar", label(setupData.integrations.calendar)],
            ["Email", label(setupData.integrations.email)],
            ["Lead sources", Object.entries(setupData.integrations.lead_sources || {})
              .filter(([, on]) => on).map(([k]) => ({ meta: "Meta", website: "Website", google: "Google" })[k]).join(", ")],
          ]} />
        ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The Phone & integrations step isn't done yet. Its choices show here once it is saved.</p>}
      </Section>

      {/* the fallback number is the Phone numbers card's last row; without the card (an older server) it stays a line */}
      <NumbersCard numbers={data.numbers} canAssign={can?.("telephony.manage")} businessId={businessId} fallback={esc ? esc.fallback_number ?? "" : undefined} />
      {esc && !data.numbers && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Fallback number, where calls go when the AI receptionist can't take them: {esc.fallback_number || "not set"}.</p>}
      {data.integrations.length > 0 && (
        <Section flush title="Other provider records" description="Store and other provider connections recorded for this business. Numbers, calendars and lead sources are checked above.">
          <Table>
            <TableHeader><TableRow><TableHead className="tw:ps-6">Provider</TableHead><TableHead>Type</TableHead><TableHead>Status</TableHead><TableHead>Account</TableHead><TableHead>Last sync</TableHead><TableHead className="tw:pe-6">Problems</TableHead></TableRow></TableHeader>
            <TableBody>
              {data.integrations.map((i) => (
                <TableRow key={i.id}>
                  <TableCell className="tw:ps-6">{humanize(i.provider)}</TableCell>
                  <TableCell>{humanize(i.integration_type)}</TableCell>
                  <TableCell><StatusBadge tone={i.status === "active" ? "success" : i.status === "error" ? "danger" : "neutral"}>{humanize(i.status) || "Not known"}</StatusBadge></TableCell>
                  <TableCell>{i.account_email || <span className="tw:text-muted-foreground">Not shown</span>}</TableCell>
                  <TableCell>{formatDateTime(i.last_synced_at) || <span className="tw:text-muted-foreground">Never</span>}</TableCell>
                  <TableCell className="tw:pe-6 tw:min-w-56 tw:whitespace-normal tw:text-muted-foreground">{i.error_message ? "The connection reported a problem. The business can reconnect it in Settings, Integrations." : "No problems"}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </Section>
      )}
    </div>
  );
}
