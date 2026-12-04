// One business's page, Support tab: its latest support tickets (business_detail returns the newest 10), with the same
// labels as the Support page. Answering, assigning and notes happen on the Support page.
import { navigate } from "../router";
import { Pill } from "../OwnerOverview";
import { formatDate } from "../ownerFormat";
import { PRIORITIES, PRIORITY_TONE, STATUSES, STATUS_TONE, categoryText, label as text } from "../supportLabels";
import { Card, Empty } from "./shared";

const SHOWN_TICKETS = 10;   // business_detail returns the newest 10

export default function SupportTab({ data, can }) {
  const tickets = data.tickets ?? [];
  const open = tickets.filter((t) => t.status === "open" || t.status === "in_progress").length;
  return (
    <Card title="Support tickets"
      description={tickets.length ? `${open} open or in progress. ${tickets.length >= SHOWN_TICKETS ? `The latest ${SHOWN_TICKETS} are shown.` : ""}`.trim() : "Requests this business sent to Zella Voice."}
      action={can?.("support.manage") && <button type="button" className="owner-secondary-button op-small" onClick={() => navigate("/support")}>Open Support</button>}>
      {tickets.length ? (
        <ul className="op-list">
          {tickets.map((t) => (
            <li key={t.id}>
              <div>
                <strong>{t.subject || "No subject"}</strong>
                <span>{[categoryText(t.category), `opened ${formatDate(t.created_at)}`].filter(Boolean).join(", ")}</span>
              </div>
              <div className="bd-ticket-pills">
                <Pill tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{text(PRIORITIES, t.priority)}</Pill>
                <Pill tone={STATUS_TONE[t.status] ?? "neutral"}>{text(STATUSES, t.status)}</Pill>
              </div>
            </li>
          ))}
        </ul>
      ) : <Empty>No support tickets from this business.</Empty>}
    </Card>
  );
}
