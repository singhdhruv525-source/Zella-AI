// Development only: the built Support page in the admin shell, for screenshots beside the mock-up
// (/dev/mockups/support-built). Its reads are answered by the screenshot script's routed fake answers.
import SupportTickets from "../SupportTickets.jsx";

export function SupportBuilt() {
  return <SupportTickets onOpenBusiness={() => {}} myEmail="admin@example.com" />;
}
