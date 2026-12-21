// Development only: the built Renew plan page (settings/billing/renew) in the CRM's own frame, answered by a stand in
// for billing-api (renewFake.js), for screenshots. ?s=renew|custom|paused|bill|autopay|notyet|error, &role=owner|admin|staff,
// &outcome=paid|failed (what the payment does). Nothing is read from a server.
import { useState } from "react";
import "../BusinessApp.css";
import RenewPlanPage from "../billing/RenewPlanPage.jsx";
import { createRenewFake } from "./renewFake.js";

export default function RenewPlanPreview() {
  const q = new URLSearchParams(window.location.search);
  const role = q.get("role") ?? "owner";
  const [fake] = useState(() => createRenewFake(q.get("s") ?? "renew", { outcome: q.get("outcome") ?? "paid" }));
  // the stand in answers Pay as a payment already with Stripe (processing), so Stripe's form is never loaded here
  const api = fake;
  const workspace = { id: "example", name: "Example Salon", role };
  return (
    <div className="ba-root tw:min-h-screen">
      <main className="ba-content">
        <div className="zv tw:mx-auto tw:max-w-[1240px]"><RenewPlanPage workspace={workspace} api={api} onGo={() => {}} /></div>
      </main>
    </div>
  );
}
