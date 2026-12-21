// Development only: the failed payment stop banner (R12e) and the receptionist card while stopped, as the CRM draws
// them, with made up answers, for screenshots (?role=owner|admin|staff, &state=paused|stale|unknown|renewal). Nothing is read.
import "../BusinessApp.css";
import { PaymentStopBanner } from "../PaymentStopBanner";
import { ReceptionistCard } from "../navigation/Sidebar";
import { receptionistState } from "../businessWorkspace";

const STATES = {
  paused: { paused: true, since: "2026-12-18T15:00:00Z" },
  stale: { paused: true, since: "2026-12-18T15:00:00Z", stale: true },
  unknown: { paused: false, since: null, unknown: true },
  renewal: { paused: true, since: "2026-12-18T15:00:00Z", reason: "renewal_unpaid" },
};
export default function PaymentStopPreview() {
  const q = new URLSearchParams(window.location.search);
  const role = q.get("role") ?? "owner";
  const stop = STATES[q.get("state") ?? "paused"] ?? STATES.paused;
  const workspace = { id: "example", name: "Example Salon", role, receptionist: { name: "Ava" } };
  const term = (w) => w;
  return (
    <div className="ba-root tw:min-h-screen">
      <aside className="ba-sidebar" aria-label="Main navigation" style={{ display: "flex", flexDirection: "column", justifyContent: "flex-end" }}>
        <ReceptionistCard workspace={workspace} agent={receptionistState(workspace, stop.paused ? stop : null)} term={term} stopped={Boolean(stop.paused)} onTest={() => {}} />
      </aside>
      <main className="ba-content">
        <PaymentStopBanner role={role} stop={stop} onGo={() => {}} onRetry={() => {}} />
        <h1 className="tw:text-xl tw:font-semibold">Today</h1>
        <p className="ba-muted">Example Salon, signed in as {role === "staff" ? "a staff member" : `the ${role}`}.</p>
      </main>
    </div>
  );
}
