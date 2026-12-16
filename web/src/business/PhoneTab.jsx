// One business's page, Phone and integrations tab, in the kit's layout (owner-approved mock-ups KitBusinessTabs2.jsx and
// KitBusinessSetupTabs.jsx): one card per connection with its state in a word and its action, as the mock-up: the phone
// number (with the business's own numbers, the fallback number and Assign a number), the voice connection (with the last
// call it answered), the calendar and the lead sources. Before live a strip says what the server's go live checks still
// want here; after live, connections the server counts as needing attention lead the tab. What the setup asked for and
// any other provider records are kept in Details (owner-approved density, compare/differences.md 13 Dec 2026).
import { formatDateTime } from "../ownerFormat";
import { humanize } from "../copy/labels";
import { navigate } from "../router";
import { formatPhone } from "../lib/format.js";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { label } from "./shared";
import { Details, Facts, Notice, Section, ToDo } from "./kit";
import { connectionCards, connectionProblems, sectionTodo, wentLive } from "./sectionKit.js";
import TextingProfileCard from "./TextingProfileCard";
import NumberOrderPanel from "../wizard/NumberOrderPanel";

// The one definition of connected, answering and live (sql/zella_connection_state.sql, docs/PRODUCT.md §9.1), the same
// the Overview, AI receptionists and Integrations pages read: business_detail's `connections`, as one card each
// (sectionKit.js connectionCards). action(c): the card's action, or null.
// whether the connection cards render (the checks loaded): the fallback number shows in the phone card then, and on its
// own line otherwise (CodeAnt on pull request 816)
export const connectionCardsShown = (connections) => Boolean(connections?.available && connections.state);
export function ConnectionsCard({ connections, numbers, calendar, fallback, action = () => null }) {
  if (!connectionCardsShown(connections)) {
    return (
      <Section title="Connections">
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Connection checks didn't load, or aren't switched on yet. Refresh to try again, or ask the Zella Voice team.</p>
      </Section>
    );
  }
  const cards = connectionCards(connections, { numbers: numbers?.available ? numbers.rows : [], calendar });
  return (
    <ul className="tw:m-0 tw:grid tw:list-none tw:gap-4 tw:p-0 tw:md:grid-cols-2 tw:xl:grid-cols-4" aria-label="Connections">
      {cards.map((c) => (
        <li key={c.key} className="tw:min-w-0">
          <Card className="tw:h-full tw:gap-3 tw:px-6">
            <div className="tw:flex tw:items-start tw:justify-between tw:gap-2">
              <span className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]" aria-hidden="true"><Icon name={c.icon} /></span>
              <StatusBadge tone={c.tone}>{c.word}</StatusBadge>
            </div>
            <div className="tw:min-w-0">
              <h3 className="tw:m-0 tw:text-sm tw:font-medium tw:text-foreground">{c.name}</h3>
              <p className="tw:m-0 tw:text-sm tw:break-words tw:text-muted-foreground">{c.text}</p>
              {c.key === "phone" && numbers && !numbers.available && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">The numbers didn't load. Reload the page to try again.</p>}
              {c.key === "phone" && fallback !== undefined && (
                <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">Fallback number: {fallback ? formatPhone(fallback) || fallback : "Not set"}</p>
              )}
            </div>
            {(() => { const a = action(c); return a ? <div className="tw:mt-auto tw:flex tw:flex-wrap tw:gap-2">{a}</div> : null; })()}
          </Card>
        </li>
      ))}
    </ul>
  );
}

export default function PhoneTab({ data, b, setupData, phone, esc, can, businessId, checks, canManage, isCancelled, setupDone, onOpenSetup, edit = () => null }) {
  const problems = connectionProblems(data.connections) ?? 0;
  // the server refuses a canceled (BUSINESS_CLOSED) or suspended (BUSINESS_NOT_AVAILABLE) business, so no button for one
  const canAssign = Boolean(can?.("telephony.manage")) && !b?.cancelled_at && !b?.suspended_at;
  // every card has its action, as the mock-up: once setup is finished, the Phone and integrations step (a live business
  // confirms first); before, setup resumes where it is; Assign a number for admins who manage numbers
  const action = (c) => {
    if (!["phone", "calendar", "leads", "voice"].includes(c.key)) return null;
    const step = setupDone ? edit("integrations", c.ok ? "Manage" : c.key === "phone" ? "Set up" : "Connect", true)
      : canManage && !isCancelled && !b?.suspended_at && c.key !== "voice" ? <Button type="button" variant="outline" size="sm" onClick={() => onOpenSetup(b.id)}>{c.key === "phone" ? "Set up" : "Connect"}</Button> : null;
    return <>
      {canAssign && c.key === "phone" && <Button type="button" variant="outline" size="sm" onClick={() => navigate(`/ai-phone/numbers?assign=${businessId}`)}>Assign a number</Button>}
      {c.key === "voice" && !c.ok ? null : step}
    </>;
  };
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {!wentLive(b) && (
        <ToDo todo={sectionTodo(checks, "phone")}
          action={canManage && !isCancelled && !b?.suspended_at && !setupDone && <Button type="button" variant="outline" size="sm" onClick={() => onOpenSetup(b.id)}>Continue setup</Button>} />
      )}
      {wentLive(b) && problems > 0 && (
        <Notice tone="warning" icon="error" title={`${problems} ${problems === 1 ? "connection needs" : "connections need"} attention.`}>
          Disconnected or in error. The business can reconnect them in Settings, Integrations.
        </Notice>
      )}
      <ConnectionsCard connections={data.connections} numbers={data.numbers} calendar={setupData.integrations?.calendar}
        fallback={esc ? esc.fallback_number ?? "" : undefined} action={action} />
      {/* the business's own Zella Voice number: picked, approved by a second owner, bought and assigned (owner, 14 Dec 2026).
          Always shown: without the tab's numbers the panel reads them itself, and says when that read failed, with Try
          again; it offers a number only once they are known (CodeAnt on #832) */}
      <Section title="Zella Voice number" description="Asked for here; a second Zella Voice owner approves every purchase.">
        <NumberOrderPanel businessId={businessId} areaCode={phone?.area_code ?? ""}
          numbers={data.numbers?.available && Array.isArray(data.numbers.rows) ? data.numbers.rows : undefined}
          forwarding={phone?.mode === "call_forwarding" || phone?.mode === "existing_number"} />
      </Section>
      <TextingProfileCard businessId={businessId} business={b} manage={can?.("telephony.manage")} />
      {esc && !connectionCardsShown(data.connections) && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Fallback number, where calls go when the AI receptionist can't take them: {esc.fallback_number || "not set"}.</p>}

      {(setupData.integrations || data.integrations.length > 0) && (
        <Details title="Details" note={[setupData.integrations && "What the business asked for in setup", data.integrations.length > 0 && "other provider records"].filter(Boolean).join(", ")}>
          {setupData.integrations && (
            <Section title="Setup choices" description="What the business asked for during setup." action={edit("integrations", "Edit in setup", true)}>
              <Facts rows={[
                ["Phone setup", label(phone?.mode)],
                ...(phone?.mode !== "new_number"
                  ? [["Forward from", formatPhone(phone?.forward_from || phone?.existing_number) || phone?.forward_from || phone?.existing_number], ["Forward when", label(phone?.forward_when)]]
                  : []),
                ["Preferred area code", phone?.area_code],
                ["Call transfer number", formatPhone(setupData.integrations.transfer_number) || setupData.integrations.transfer_number],
                ["Calendar", label(setupData.integrations.calendar)],
                ["Email", label(setupData.integrations.email)],
                ["Lead sources", Object.entries(setupData.integrations.lead_sources || {})
                  .filter(([, on]) => on).map(([k]) => ({ meta: "Meta", website: "Website", google: "Google" })[k]).join(", ")],
              ]} />
            </Section>
          )}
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
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Email isn't tracked: there is no mailbox connection to check.</p>
        </Details>
      )}
      {!setupData.integrations && data.integrations.length === 0 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Email isn't tracked: there is no mailbox connection to check.</p>}
    </div>
  );
}
