// Pieces every tab of one business's page uses (BusinessDetails.jsx and business/*Tab.jsx), in the owner's UI Kit
// (owner-approved mock-up of the one business page, 20 Dec 2026, web/src/dev/KitBusinessPage.jsx): a kit card with its
// heading, description and action; label and value rows; status words (StatusBadge); tables; outline buttons that
// are touch size (UX-19).
import { Icon } from "../BusinessUI";
import { Button } from "@/components/ui/button";
import { Card as KitCard, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { cn } from "@/lib/utils";
import { humanize } from "../copy/labels";
import { EmptyState } from "../ui/EmptyState";
import { ZellaLoader } from "../ui/ZellaLoader";
export const TERM_ROWS = [
  ["customer", "customers", "Customers"],
  ["staff", "staff_plural", "Staff"],
  ["service", "services", "Services"],
  ["appointment", "appointments", "Appointments"],
  ["job", "jobs", "Jobs"],
  ["visit", "visits", "Visits"],
];

export const DAYS = [
  ["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"], ["thu", "Thursday"],
  ["fri", "Friday"], ["sat", "Saturday"], ["sun", "Sunday"],
];

export const LABELS = {
  answer_questions: "Answer questions", answer_calls: "Answer calls", handle_sms: "Reply to texts",
  send_emails: "Send emails", book_appointments: "Book appointments",
  reschedule_appointments: "Reschedule appointments", cancel_appointments: "Cancel appointments",
  collect_customer_info: "Collect customer details", follow_up_leads: "Follow up with leads",
  take_messages: "Take messages",
  customer_requests_human: "Caller asks for a person", unknown_answer: "AI receptionist doesn't know the answer",
  upset_customer: "Caller is upset", emergency: "Emergency", sensitive_issue: "Sensitive issue",
  complex_request: "Complex request", billing_question: "Billing question",
  owner: "Business owner", manager: "Manager", team_member: "Team member", phone_number: "Phone number",
  "en-US": "English", "es-US": "Spanish", "en-US+es-US": "English and Spanish",
  new_number: "New Zella Voice number", call_forwarding: "Call forwarding", existing_number: "Call forwarding",
  always: "All calls", no_answer: "When nobody answers", busy_or_no_answer: "When busy or nobody answers",
  after_hours: "After business hours",
  google: "Google", outlook: "Outlook", gmail: "Gmail", none: "None",
};

export const label = (key) => LABELS[key] ?? key;

export const POLICY_LABELS = {
  cancellation: "Cancellation", refund: "Refund", payment: "Payment",
  emergency: "Emergency", appointment: "Appointment", other: "Other information",
};

const beforeText = (h) => (h < 1 ? `${Math.round(h * 60)} min` : `${h} h`);

export function describeSettings(settings = {}) {
  const parts = [];
  if (Array.isArray(settings.hours_before)) {
    parts.push(settings.hours_before.length ? `${settings.hours_before.map(beforeText).join(", ")} before` : "no reminder times");
  } else if (settings.hours_before) parts.push(`${beforeText(settings.hours_before)} before`);
  if (settings.hours_after) parts.push(`${settings.hours_after} h after`);
  if (settings.minutes_after != null) parts.push(settings.minutes_after === 0 ? "immediately" : `after ${settings.minutes_after} min`);
  if (settings.max_attempts) parts.push(`up to ${settings.max_attempts} tries`);
  if (settings.retry_after_hours) parts.push(`retry after ${settings.retry_after_hours} h`);
  if (settings.channel) parts.push(`by ${settings.channel.replace("sms_and_call", "text and call").replace("sms", "text")}`);
  if (settings.fallback_sms) parts.push("text if unanswered");
  return parts.join(", ") || "Default settings";
}

// label on the left, the value on the right, one row each (the kit's settings rows); an empty value says "Not set"
export function Facts({ items }) {
  return (
    <dl className="tw:m-0 tw:flex tw:flex-col tw:divide-y tw:divide-border">
      {items.map(([term, value]) => (
        <div key={term} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-4 tw:gap-y-1 tw:py-2">
          <dt className="tw:font-medium tw:text-foreground">{term}</dt>
          <dd className="tw:m-0 tw:min-w-0 tw:text-right tw:text-sm tw:break-words">{value || <span className="tw:text-muted-foreground">Not set</span>}</dd>
        </div>
      ))}
    </dl>
  );
}

// A kit card: its heading (h2), one line about it, an action on the right, then its content
export function Card({ title, description, action, children, className }) {
  return (
    <KitCard className={cn("zv tw:min-w-0", className)}>
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2></CardTitle>
        {description && <CardDescription>{description}</CardDescription>}
        {action && <CardAction>{action}</CardAction>}
      </CardHeader>
      <CardContent className="tw:min-w-0">{children}</CardContent>
    </KitCard>
  );
}

// the tabs' outline button (kit), touch size
export function Btn({ children, className, variant = "outline", ...rest }) {
  return <Button type="button" variant={variant} size="sm" className={cn("tw:pointer-coarse:min-h-[var(--zella-tap-min)]", className)} {...rest}>{children}</Button>;
}

// a status word in its tone (UX-14): the admin pages' tones (success, warning, danger, info, neutral; "" is neutral)
export function Pill({ tone = "neutral", children }) {
  const text = typeof children === "string" ? humanize(children) : children;
  return <StatusBadge tone={tone || "neutral"}>{text}</StatusBadge>;
}

// a quiet line under a card's content
export const Note = ({ children, className }) => <p className={cn("tw:m-0 tw:mt-3 tw:text-sm tw:text-muted-foreground", className)}>{children}</p>;

// cards one under another, or side by side on a wide screen
export const Stack = ({ children }) => <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">{children}</div>;
export const Grid = ({ children }) => <div className="tw:grid tw:min-w-0 tw:gap-4 tw:lg:grid-cols-2 tw:[&>*]:min-w-0">{children}</div>;

// a kit table. columns: [heading, (row) => cell, className?]; rowKey: (row) => key
export function KitTable({ columns, rows, rowKey = (r) => r.id }) {
  return (
    <Table>
      <TableHeader><TableRow>{columns.map(([h], i) => <TableHead key={i}>{h}</TableHead>)}</TableRow></TableHeader>
      <TableBody>
        {rows.map((r) => (
          <TableRow key={rowKey(r)}>{columns.map(([, cell, cls], i) => <TableCell key={i} className={cls}>{cell(r)}</TableCell>)}</TableRow>
        ))}
      </TableBody>
    </Table>
  );
}

// A plain "Loading …" message is a wait, not an empty state: it shows the Zella Voice loader with those words.
export function Empty({ children, title, icon = "inbox", action, alert = false }) {
  if (!title && !action && typeof children === "string" && /^loading\b/i.test(children)) return <ZellaLoader label={children.replace(/[.…]+$/, "")} />;
  return <EmptyState compact icon={icon} title={title} action={action} alert={alert}>{children}</EmptyState>;
}

// notNeeded: passed without the thing happening (shown neutral, never as done)
// pending: a check not done yet is grey "to do", not a red failure (go live checks; design review, 1 Dec 2026)
export function Check({ ok, later, notNeeded, pending, title, detail }) {
  const kind = notNeeded ? "later" : ok ? "ok" : later ? "later" : pending ? "todo" : "missing";
  const ink = { ok: "tw:text-[var(--zella-success)]", later: "tw:text-muted-foreground", todo: "tw:text-muted-foreground", missing: "tw:text-[var(--zella-warning)]" }[kind];
  return (
    <li className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:gap-3 tw:py-2">
      <span className={cn("tw:mt-0.5 tw:shrink-0", ink)} role="img"
        aria-label={notNeeded ? "Not needed" : ok ? "Done" : later ? "Not yet, can wait" : pending ? "To do" : "Needed"}><Icon name={notNeeded ? "remove" : ok ? "check_circle" : later ? "more_horiz" : pending ? "radio_button_unchecked" : "priority_high"} size="sm" /></span>
      <div className="tw:min-w-0">
        <strong className="tw:block tw:font-medium">{title}</strong>
        <span className="tw:text-sm tw:text-muted-foreground">{detail}</span>
      </div>
    </li>
  );
}

// the list a Check sits in
export const Checks = ({ children }) => <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">{children}</ul>;
