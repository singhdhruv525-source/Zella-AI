// One business's page, its support tickets card (owner, 20 Dec 2026: support tickets joined Activity, as one "Activity
// and support" tab; this card sits there, business/ActivityTab.jsx). Its latest support tickets (business_detail returns
// the newest 10), with the same labels as the Support page. Answering, assigning and notes happen on the Support page.
import { navigate } from "../router";
import { formatDate } from "../ownerFormat";
import { PRIORITIES, PRIORITY_TONE, STATUSES, STATUS_TONE, categoryText, label as text } from "../supportLabels";
import { Btn, Card, Empty, Pill } from "./shared";

const SHOWN_TICKETS = 10;   // business_detail returns the newest 10

export default function SupportTab({ data, can }) {
  const tickets = data.tickets ?? [];
  const open = tickets.filter((t) => t.status === "open" || t.status === "in_progress").length;
  return (
    <Card title="Support tickets"
      description={tickets.length ? `${open} open or in progress. ${tickets.length >= SHOWN_TICKETS ? `The latest ${SHOWN_TICKETS} are shown.` : ""}`.trim() : "Requests this business sent to Zella Voice. Answering happens on Support."}
      action={can?.("support.manage") && <Btn onClick={() => navigate("/support")}>Open Support</Btn>}>
      {tickets.length ? (
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
          {tickets.map((t) => (
            <li key={t.id} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-2">
              <div className="tw:min-w-0">
                <strong className="tw:block tw:font-medium">{t.subject || "No subject"}</strong>
                <span className="tw:text-sm tw:text-muted-foreground">{[categoryText(t.category), `opened ${formatDate(t.created_at)}`].filter(Boolean).join(", ")}</span>
              </div>
              <div className="tw:flex tw:gap-1.5">
                <Pill tone={PRIORITY_TONE[t.priority] ?? "neutral"}>{text(PRIORITIES, t.priority)}</Pill>
                <Pill tone={STATUS_TONE[t.status] ?? "neutral"}>{text(STATUSES, t.status)}</Pill>
              </div>
            </li>
          ))}
        </ul>
      ) : <Empty icon="support_agent">No support tickets from this business.</Empty>}
    </Card>
  );
}
