// Messaging, Emails to businesses and Consent. Emails to businesses keeps today's catalogue preview and outbox
// (BusinessEmails.jsx, release and discard with a reason) inside the kit page until it is rebuilt. Consent: the counts
// across every business (zella_admin_messaging_compliance) and the lookup of one number or address of one business, with
// a reason, masked and audited (ContactLookup.jsx, zella_admin_contact_lookup, comms.manage).
import { Card, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { StateView } from "@/components/zv/StateView.jsx";
import BusinessEmails from "../BusinessEmails";
import ContactLookup from "../ContactLookup";
import { num, rpc, useLoad, words } from "../adminOps";
import { Facts, H2, Stat } from "./parts.jsx";

export function BusinessEmailsTab({ onOpenBusiness }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Emails Zella Voice sends to business owners, billing contacts and teams: welcome, invitations, invoices, usage warnings. While emails are off they are held, and a held email can be released or discarded with a reason.</p>
      <Card><CardContent><BusinessEmails onOpenBusiness={onOpenBusiness} /></CardContent></Card>
    </div>
  );
}

export function ConsentTab({ options }) {
  const d = useLoad(() => rpc("zella_admin_messaging_compliance"), []);
  const c = d.data;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Counts across every business. People who opt out (STOP, unsubscribe) aren't messaged again; the sender checks before every message.</p>
      {d.error ? <StateView state="error" detail={`${d.error} Nothing was changed.`} onRetry={d.reload} /> : !c ? <StateView state="loading" rows={2} /> : (
        <>
          <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
            <Stat label="Opted out of texts" value={num(c.opt_outs.sms ?? 0)} />
            <Stat label="Opted out of email" value={num(c.opt_outs.email ?? 0)} />
            <Stat label="Do not contact" value={num(c.do_not_contact)} note={`${num(c.suppressed_emails)} do not email`} />
            <Stat label="Blocked, last 30 days" value={num((c.blocked_30d.sms ?? 0) + (c.blocked_30d.email ?? 0))} note={`${num(c.spam_blocks)} spam blocks`} />
          </div>
          <Card>
            <CardHeader><H2>Rules</H2></CardHeader>
            <CardContent>
              <Facts rows={[["Consent records", Object.entries(c.consents ?? {}).map(([k, v]) => `${words(k)}: ${v}`).join(", ") || "None yet"],
                ["Marketing texts", c.marketing_texts_allowed ? "Allowed, and each says how to stop" : "Off: only reminders, confirmations and other expected texts"],
                ["STOP, START and HELP", "Handled automatically on texts customers send"]]} />
            </CardContent>
          </Card>
        </>
      )}
      <Card>
        <CardHeader><H2>Why isn't a customer getting messages?</H2><CardDescription>Look up one number or address of one business. The answer shows it masked, and your reason is recorded.</CardDescription></CardHeader>
        <CardContent>
          <ContactLookup options={options.data} optionsLoading={options.loading}
            optionsProblem={options.loading ? "" : options.error || (!options.data ? "The list of businesses didn't load." : "")} onRetryOptions={options.reload} />
        </CardContent>
      </Card>
    </div>
  );
}
