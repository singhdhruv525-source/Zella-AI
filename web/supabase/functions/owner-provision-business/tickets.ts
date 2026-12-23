// Support ticket categories: a fixed list (owner, 20 Dec 2026), the same keys as the database's check
// support_tickets_category_check (sql/zella_support_ticket_categories.sql) and the page's words (web/src/supportLabels.js).
export const TICKET_CATEGORIES = ["calls", "texts_email", "calendar", "billing", "setup", "account", "other"] as const;
export type TicketCategory = typeof TICKET_CATEGORIES[number];

export const CATEGORY_REFUSAL = "Choose a category from the list: Calls, Texts and email, Calendar and bookings, Billing, Setup, Account and access, or Other.";
export const CATEGORY_REQUIRED = "Choose a category for the ticket.";

// The key to store, or the words to refuse with. A new ticket needs one, and a change may not clear it (an older
// ticket's empty category stays empty until someone chooses one; ticket_update only checks a category it is sent).
export function ticketCategory(value: unknown): { key: TicketCategory } | { refusal: string } {
  if (value === undefined || value === null || (typeof value === "string" && value.trim() === "")) return { refusal: CATEGORY_REQUIRED };
  if (typeof value !== "string" || !(TICKET_CATEGORIES as readonly string[]).includes(value)) return { refusal: CATEGORY_REFUSAL };
  return { key: value as TicketCategory };
}

// The name shown for a person a ticket can be assigned to: their email, never their user id.
export function assigneeName(email: string | null | undefined): string {
  return email && email.trim() ? email : "A staff member without an email";
}
