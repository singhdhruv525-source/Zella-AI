// One business's page, Support tab, in the kit's layout (owner-approved mock-up KitBusinessTabs3.jsx): its latest
// support tickets (business_detail returns the newest 10) in a table, with the same labels as the Support page.
// Answering, assigning and notes happen on the Support page. Before and after go live it is the same list; with no
// tickets it says what will appear here (UX-11). A row opens the ticket in a side panel (the kit's Sheet; owner, 13 Dec
// 2026): its facts from business_detail, and the conversation the business sees from the Support page's own read
// (tickets_list for this one ticket; support.manage, as the Support page), with Go to Support to reply there.

// The conversation of one ticket, from the Support page's read, only for admins who can manage support
function Conversation({ businessId, ticketId }) {
  const r = useLoad(async () => readTickets(await callOwnerFunction("tickets_list", { businessId, ticketId })), [businessId, ticketId]);
  if (r.loading && !r.data) return <BodyState state="loading" rows={3} />;
  if (r.error || !r.data) return <BodyState state="error" title="The conversation didn't load" detail="Nothing was changed. Try again, or open it in Support." onRetry={r.reload} retrying={r.loading} />;
  if (r.data.conversations !== true) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Conversations with businesses aren't switched on yet. Ask the Zella Voice team.</p>;
  const t = r.data.tickets.find((x) => x.id === ticketId);
  if (!t) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">This ticket isn't in the Support list any more. Open Support to find it.</p>;
  const msgs = Array.isArray(t.messages) ? t.messages : [];
  // what the business first asked: tickets_list (support.manage) sends it, business_detail doesn't, so nothing widens
  const asked = typeof t.description === "string" && t.description.trim() ? t.description.trim() : null;
  const first = asked && <div className="tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-card tw:px-3 tw:py-2 tw:text-sm"><p className="tw:m-0 tw:whitespace-pre-wrap tw:break-words">{asked}</p>
    <span className="tw:text-xs tw:text-muted-foreground">What the business asked, {formatDateTime(t.created_at)}</span></div>;
  if (!msgs.length) return <>{first}<p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No replies yet. The business sees everything in this conversation.</p></>;
  return (
    <>{first}
    <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0 tw:text-sm" aria-label="Conversation">
      {msgs.map((m, i) => (
        <li key={i} className={`tw:rounded-[var(--zella-radius-control)] tw:border tw:px-3 tw:py-2 ${m.side === "zella" ? "tw:bg-[var(--zella-alt)]" : "tw:bg-card"}`}>
          <p className="tw:m-0 tw:whitespace-pre-wrap tw:break-words">{m.text}</p>
          <span className="tw:text-xs tw:text-muted-foreground">{m.side === "zella" ? `Zella Voice (${m.author ?? "support"})` : "The business"}, {formatDateTime(m.created_at)}</span>
        </li>
      ))}
    </ol></>
  );
}

function TicketPanel({ t, businessId, canSupport, words, onClose }) {
  return (
    <SheetContent side="right" className="zv tw:w-full tw:gap-0 tw:overflow-y-auto tw:sm:max-w-md">
      <SheetHeader className="tw:border-b tw:p-6 tw:pe-14">
        <SheetTitle className="tw:text-lg tw:break-words">{ticketTitle(t, words)}</SheetTitle>
        <SheetDescription>{categoryText(t.category) || "No category"}, opened {formatDate(t.created_at)}</SheetDescription>
      </SheetHeader>
      <div className="tw:flex tw:flex-col tw:gap-4 tw:p-6">
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <StatusBadge tone={STATUS_TONE[t.status] ?? "neutral"}>{text(STATUSES, t.status)}</StatusBadge>
          <StatusBadge tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{`${text(PRIORITIES, t.priority)} priority`}</StatusBadge>
        </div>
        <Facts rows={[["Status", text(STATUSES, t.status)], ["Priority", text(PRIORITIES, t.priority)], ["Opened", formatDateTime(t.created_at)], ["Category", categoryText(t.category)]]} />
        <div className="tw:flex tw:flex-col tw:gap-2 tw:border-t tw:pt-4">
          <h3 className="tw:m-0 tw:text-sm tw:font-semibold">Conversation with the business</h3>
          {canSupport ? <Conversation businessId={businessId} ticketId={t.id} />
            : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The conversation shows to admins who can manage support.</p>}
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:pt-4">
          <Button type="button" variant="outline" onClick={onClose}>Back to tickets</Button>
          {canSupport && <Button type="button" onClick={() => navigate("/support")}>Go to Support</Button>}
        </div>
        {canSupport && !["open", "in_progress"].includes(t.status) && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">In Support, choose All to find this ticket.</p>}
      </div>
    </SheetContent>
  );
}
import { useRef, useState } from "react";
import { navigate } from "../router";
import { formatDate, formatDateTime } from "../ownerFormat";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { useLoad } from "../admin/adminOps";
import { readTickets } from "../admin/ticketsRead";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { PRIORITIES, PRIORITY_TONE, STATUSES, STATUS_TONE, categoryText, label as text, ticketTitle } from "../supportLabels";
import { TICKET_WORDS_NEED_SUPPORT, ticketSubjectsMayShow } from "../copy/ticketWords.js";
import { BodyState, EmptyBlock, Facts, Section } from "./kit";
import { SHOWN_TICKETS, wentLive } from "./sectionKit.js";
import { Icon } from "@/Icon";

export default function SupportTab({ data, b, can, businessId }) {
  const tickets = data.tickets ?? [];
  const words = ticketSubjectsMayShow(data.ticketSubjectsShown, can);
  const [picked, setPicked] = useState(null);
  const ticket = tickets.find((t) => t.id === picked) ?? null;
  if (picked !== null && !ticket) setPicked(null);
  // ^ a refresh dropped it from the latest ten: let it go, or it would open again by itself if it came back
  // the row's button that opened the panel: focus goes back to it when the panel closes (UX-17)
  const opener = useRef(null);
  const openTicket = (id, el) => { opener.current = el; setPicked(id); };
  const close = () => { setPicked(null); const el = opener.current; requestAnimationFrame(() => el?.isConnected && el.focus()); };
  const open = tickets.filter((t) => t.status === "open" || t.status === "in_progress").length;
  return (
    <Section flush title="Support tickets"
      description={tickets.length
        ? `${tickets.length >= SHOWN_TICKETS ? `${open} of the latest ${SHOWN_TICKETS} are open or in progress. ` : `${open} open or in progress. `}${words ? "Answering, assigning and notes happen in Support." : TICKET_WORDS_NEED_SUPPORT}`
        : "Requests this business sends to Zella Voice."}
      action={can?.("support.manage") && <Button type="button" variant="outline" size="sm" onClick={() => navigate("/support")}>Open Support</Button>}>
      {tickets.length ? (
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="tw:ps-6">Ticket</TableHead>
              <TableHead className="tw:hidden tw:md:table-cell">Opened</TableHead>
              <TableHead className="tw:hidden tw:sm:table-cell">Priority</TableHead>
              <TableHead>Status</TableHead>
              <TableHead className="tw:w-12 tw:pe-6"><span className="tw:sr-only">Open</span></TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {tickets.map((t) => (
              <TableRow key={t.id} className="tw:cursor-pointer" onClick={(e) => { if (!e.target.closest("button")) openTicket(t.id, e.currentTarget.querySelector("button")); }}>
                <TableCell className="tw:ps-6 tw:py-3 tw:whitespace-normal">
                  {/* the row's own button, so the keyboard opens the ticket too (UX-17) */}
                  <button type="button" className="tw:rounded-sm tw:text-start tw:font-medium tw:break-words tw:text-foreground tw:underline-offset-4 tw:outline-none tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring"
                    onClick={(e) => openTicket(t.id, e.currentTarget)}>{ticketTitle(t, words)}</button>
                  <div className="tw:text-sm tw:text-muted-foreground">
                    {words ? categoryText(t.category) || "No category" : "Subject not shown"}<span className="tw:md:hidden">, opened {formatDate(t.created_at)}</span>
                  </div>
                  {/* on a phone the priority folds under the subject, still as a word (UX-21) */}
                  <div className="tw:mt-1 tw:sm:hidden"><StatusBadge tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{`${text(PRIORITIES, t.priority)} priority`}</StatusBadge></div>
                </TableCell>
                <TableCell className="tw:hidden tw:md:table-cell tw:text-muted-foreground">{formatDate(t.created_at)}</TableCell>
                <TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{text(PRIORITIES, t.priority)}</StatusBadge></TableCell>
                <TableCell><StatusBadge tone={STATUS_TONE[t.status] ?? "neutral"}>{text(STATUSES, t.status)}</StatusBadge></TableCell>
                <TableCell className="tw:pe-6"><Icon name="chevron_right" size="sm" className="tw:text-muted-foreground" /></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      ) : (
        <EmptyBlock icon="support_agent" title="No support tickets yet">
          {wentLive(b) ? "Requests this business sends to Zella Voice appear here, with their priority and status."
            : "Once the owner joins, they can ask Zella Voice for help from their CRM."}
        </EmptyBlock>
      )}
      <Sheet open={Boolean(picked)} onOpenChange={(o) => { if (!o) close(); }}>
        {ticket && <TicketPanel key={ticket.id} t={ticket} businessId={businessId} canSupport={Boolean(can?.("support.manage"))} words={words} onClose={close} />}
      </Sheet>
    </Section>
  );
}
