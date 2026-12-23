// Development only: the built Renew plan page (settings/billing/renew) in the CRM's own frame, answered by a stand in
// for billing-api (renewFake.js), for screenshots.
//   ?s=renew|owned|extras|refused|custom|paused|bill|autopay|notyet|replacing|stuck|error
//   &role=owner|admin|staff
//   &outcome=paid|failed (what the payment does)
//   &quote=ok|fail|changed (whether Stripe's exact total comes back; changed: it moved at Pay)
// Also Pay now for an open bill (/dev/mockups/paynow-built), the existing screen, with the stand in billing API.
// Nothing is read from a server.
import { useEffect, useState } from "react";
import "../BusinessApp.css";
import RenewPlanPage from "../billing/RenewPlanPage.jsx";
import { InvoiceCheckout } from "../billing/PaymentsPanel.jsx";
import { createFakeBillingApi, FAKE_BUSINESS } from "../billing/fakeBillingApi.js";
import { createRenewFake } from "./renewFake.js";

const Frame = ({ children }) => (
  <div className="ba-root tw:min-h-screen">
    <main className="ba-content"><div className="zv tw:mx-auto tw:max-w-[1240px]">{children}</div></main>
  </div>
);

export default function RenewPlanPreview() {
  const q = new URLSearchParams(window.location.search);
  const role = q.get("role") ?? "owner";
  const [api] = useState(() => createRenewFake(q.get("s") ?? "renew", { outcome: q.get("outcome") ?? "paid", quote: q.get("quote") ?? "ok" }));
  return <Frame><RenewPlanPage workspace={{ id: "example", name: "Example Salon", role }} api={api} onGo={() => {}} /></Frame>;
}

export function PayNowPreview() {
  const [api] = useState(() => createFakeBillingApi({ delay: 0 }));
  const [id, setId] = useState(null);
  // the stand in's open bill
  useEffect(() => { api.invoices(FAKE_BUSINESS).then((list) => setId(list.find((i) => i.status === "open")?.invoice_id ?? list.find((i) => i.status === "open")?.id ?? null)); }, [api]);
  return <Frame>{id && <InvoiceCheckout api={api} invoiceId={id} businessId={FAKE_BUSINESS} />}</Frame>;
}
