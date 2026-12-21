// The admin Overview's "Needs you" list (UX-8): what is waiting for a person, most urgent first. The database decides
// what counts, in what order, and what this admin may see (zella_admin_attention, sql/zella_admin_attention.sql). This
// file only gives each kind its words and the page where it is handled. Pure: tested in web/tests/needsYou.test.mjs.

// kind (a stable code from the database) -> words, the page's NAVIGATION label (OwnerDashboard.jsx), its address
export const NEEDS_YOU = Object.freeze({
  alert_urgent: { label: "Alerts not acknowledged", page: "Platform operations", path: "/operations" },
  incident_open: { label: "Open incidents", page: "Platform operations", path: "/operations" },
  refund_uncertain: { label: "Refunds to check with Stripe", page: "Plans & subscriptions", path: "/plans" },
  billing_held: { label: "Payments waiting for a person", page: "Plans & subscriptions", path: "/plans" },
  refund_requested: { label: "Refunds to decide", page: "Plans & subscriptions", path: "/plans" },
  document_review: { label: "Documents to review", page: "Verification", path: "/verification" },
  number_order_check: { label: "Number orders to check", page: "AI and phone", path: "/ai-phone/numbers" },
  number_order_decide: { label: "Number orders to decide", page: "AI and phone", path: "/ai-phone/numbers" },
  deletion_requested: { label: "Account deletions to confirm", page: "Settings", path: "/settings/security/retention" },
  export_requested: { label: "Data exports to approve", page: "Settings", path: "/settings/tenants/data" },
  retention_requested: { label: "Retention runs to approve", page: "Settings", path: "/settings/security/retention" },
  dead_letter: { label: "Automations that stopped after failing", page: "Automations", path: "/operations/automations/failed" },
  spam_review: { label: "Spam incidents to review", page: "Security & abuse", path: "/security-abuse" },
  email_held: { label: "Emails to businesses held", page: "Messaging", path: "/messaging/business-emails" },
  message_failed: { label: "Texts and emails that failed in the last 24 hours", page: "Messaging", path: "/messaging/sms" },
});

// Kinds the database puts first and the page marks "Urgent"; businesses blocked from going live come right after them.
export const URGENT = new Set(["alert_urgent", "incident_open"]);

const isCount = (n) => Number.isInteger(n) && n > 0;

// zella_admin_attention's answer as read: anything but a list is a failed read, so the Overview never says
// nothing is waiting when it couldn't tell (UX-1).
export function attentionAnswer(rows) {
  if (!Array.isArray(rows)) throw new Error("The list of what needs you couldn't be read.");
  return rows;
}

// items: zella_admin_attention's answer ([{ kind, count, oldest_at }], in the database's order) or null when it
// couldn't be read. blocked: how many businesses can't go live (the Overview's own list), or null when unknown.
// Returns rows { kind, label, count, oldestAt, path, page }, in order. A kind this version doesn't know still shows,
// in words and without a link, so nothing waiting is ever hidden.
export function needsYouRows(items, blocked) {
  const rows = (Array.isArray(items) ? items : [])
    .filter((i) => i && typeof i.kind === "string" && isCount(Number(i.count)))
    .map((i) => {
      const known = Object.hasOwn(NEEDS_YOU, i.kind) ? NEEDS_YOU[i.kind] : null;
      return {
        kind: i.kind,
        label: known?.label ?? `Other: ${i.kind.replace(/_/g, " ")}`,
        count: Number(i.count),
        oldestAt: i.oldest_at ?? null,
        path: known?.path ?? null,
        page: known?.page ?? null,
      };
    });
  if (isCount(blocked)) {
    const at = rows.findIndex((r) => !URGENT.has(r.kind));
    const row = { kind: "blocked", label: "Businesses blocked from going live", count: blocked, oldestAt: null, path: null, page: null };
    rows.splice(at === -1 ? rows.length : at, 0, row);
  }
  return rows;
}

// The total for the "Needs you" card: null when nothing could be counted (never a made-up 0).
export function needsYouTotal(items, blocked) {
  if (!Array.isArray(items) && typeof blocked !== "number") return null;
  return needsYouRows(items, blocked).reduce((sum, r) => sum + r.count, 0);
}
