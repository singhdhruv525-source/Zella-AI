// Zella Voice: the one email intent worker (docs/PAYMENTS_ARCHITECTURE.md §6.11, sql/zella_email_intents_one_queue.sql).
// The database decides each notice (billing_email_intents: billing codes A to I, location and number codes P and S7);
// this renders it with the shared catalogue, strictly (a fact the email needs and the data doesn't have holds that
// email instead of inventing a value), and queues one copy per person in the platform outbox. Every copy is rendered
// before any is queued, so a gap stops them all. Called by the billing worker and by platform-emails (the same code).
// Nothing is sent here: the platform outbox stays in test mode while email_live is off.
import * as catalogue from "./businessEmails.js";
import type { Rpc } from "./billingWorker.ts";

// the catalogue is plain JavaScript shared with the web app's preview; its data shape is the sample's, which strict mode checks at run time
const renderEmail = catalogue.renderEmail as unknown as (code: string, data: Record<string, unknown>, o: { strict: boolean }) => { subject: string; html: string; text: string; mandatory: boolean };

type Person = { key?: string; user_id: string | null; email: string; owner?: string; role?: string };
type Intent = { id: string; business_id: string; code: string; dedupe_key: string; data: Record<string, unknown>; recipients: Person[]; mandatory?: boolean | null };

export async function queueBillingEmails(rpc: Rpc, limit = 20): Promise<Record<string, number>> {
  const counts: Record<string, number> = {};
  const rows = (await rpc("zella_billing_email_claim", { p_limit: limit })) as Intent[] | null;
  for (const it of rows ?? []) {
    let status = "queued", error: string | null = null;
    try {
      if (!it.recipients?.length) throw new Error("NO_RECIPIENT");
      const copies = it.recipients.map((r) => {
        const data: Record<string, unknown> = { ...it.data };
        if (r.owner !== undefined) data.owner = r.owner;
        // the business id lets Pay now and Update card open this business's Payments page (an invoice's own page when the data names it)
        data.businessId = it.business_id;
        // the footer names the reader's real role: a billing intent (no people named) goes to the business's active
        // owners only (zella_billing_email_claim), so those readers are owners; a named person comes with their role
        data.role = r.role ?? (r.owner !== undefined ? "owner" : undefined);
        data.recipientEmail = r.email;
        return { r, mail: renderEmail(it.code, data, { strict: true }) };
      });
      for (const { r, mail } of copies) {
        await rpc("zella_queue_platform_email", {
          p_business: it.business_id, p_code: it.code, p_dedupe_key: `${it.dedupe_key}:${r.key ?? r.user_id}`, p_to: r.email,
          p_subject: mail.subject, p_html: mail.html, p_text: mail.text, p_mandatory: it.mandatory ?? mail.mandatory, p_user: r.user_id ?? null, p_cc: [],
        });
      }
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      // a missing fact or no recipient is held for a person; anything else is tried again
      status = /^(MISSING_FIELD|UNKNOWN_EMAIL|NO_RECIPIENT)/.test(msg) ? "held" : "pending";
      error = msg.slice(0, 300);
    }
    await rpc("zella_billing_email_done", { p_id: it.id, p_status: status, p_error: error });
    counts[status] = (counts[status] ?? 0) + 1;
  }
  return counts;
}
