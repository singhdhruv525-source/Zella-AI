// Support: tickets only (owner, 21 Dec 2026: "bot should get own page below support"; D-349). Live chat moved to the
// Help assistant page, its own sidebar item right below Support. startTicket: { key, businessId, subject, description }
// opens a new ticket filled in, from Live chat's "Create ticket from this chat".
import SupportTickets from "../../SupportTickets";

export default function SupportPage({ onOpenBusiness, myEmail, statusReset, refreshRef, startTicket }) {
  return (
    <SupportTickets onOpenBusiness={onOpenBusiness} myEmail={myEmail} statusReset={statusReset} refreshRef={refreshRef} startTicket={startTicket} />
  );
}
