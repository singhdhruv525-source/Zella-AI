// One business's page, Support tab, in the kit's layout (owner-approved mock-up KitBusinessTabs3.jsx): its latest
// support tickets (business_detail returns the newest 10) in a table, with the same labels as the Support page.
// Answering, assigning and notes happen on the Support page. Before and after go live it is the same list; with no
// tickets it says what will appear here (UX-11).
import { navigate } from "../router";
import { formatDate } from "../ownerFormat";
import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { PRIORITIES, PRIORITY_TONE, STATUSES, STATUS_TONE, categoryText, label as text } from "../supportLabels";
import { EmptyBlock, Section } from "./kit";
import { SHOWN_TICKETS } from "./sectionKit.js";

export default function SupportTab({ data, can }) {
  const tickets = data.tickets ?? [];
  const open = tickets.filter((t) => t.status === "open" || t.status === "in_progress").length;
  return (
    <Section flush title="Support tickets"
      description={tickets.length
        ? `${open} open or in progress. ${tickets.length >= SHOWN_TICKETS ? `The latest ${SHOWN_TICKETS} are shown. ` : ""}Answering, assigning and notes happen in Support.`
        : "Requests this business sends to Zella Voice."}
      action={can?.("support.manage") && <Button type="button" variant="outline" size="sm" onClick={() => navigate("/support")}>Open Support</Button>}>
      {tickets.length ? (
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="tw:ps-6">Ticket</TableHead>
              <TableHead className="tw:hidden tw:md:table-cell">Opened</TableHead>
              <TableHead className="tw:hidden tw:sm:table-cell">Priority</TableHead>
              <TableHead className="tw:pe-6">Status</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {tickets.map((t) => (
              <TableRow key={t.id}>
                <TableCell className="tw:ps-6 tw:py-3 tw:whitespace-normal">
                  <div className="tw:font-medium tw:break-words">{t.subject || "No subject"}</div>
                  <div className="tw:text-sm tw:text-muted-foreground">
                    {categoryText(t.category) || "No category"}<span className="tw:md:hidden">, opened {formatDate(t.created_at)}</span>
                  </div>
                  {/* on a phone the priority folds under the subject, still as a word (UX-21) */}
                  <div className="tw:mt-1 tw:sm:hidden"><StatusBadge tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{`${text(PRIORITIES, t.priority)} priority`}</StatusBadge></div>
                </TableCell>
                <TableCell className="tw:hidden tw:md:table-cell tw:text-muted-foreground">{formatDate(t.created_at)}</TableCell>
                <TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{text(PRIORITIES, t.priority)}</StatusBadge></TableCell>
                <TableCell className="tw:pe-6"><StatusBadge tone={STATUS_TONE[t.status] ?? "neutral"}>{text(STATUSES, t.status)}</StatusBadge></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      ) : (
        <EmptyBlock icon="support_agent" title="No support tickets yet">
          Requests this business sends to Zella Voice appear here, with their priority and status.
        </EmptyBlock>
      )}
    </Section>
  );
}
