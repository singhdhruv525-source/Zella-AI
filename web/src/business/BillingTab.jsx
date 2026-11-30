// One business's page, Billing tab: its own plan (Change plan opens Plan & pricing, where a billing admin either saves
// a local plan or starts a Stripe change for a saved version), this period's usage with Add pack (billing.manage), and its invoices from
// zella_admin_invoices filtered to this business on the server (billing.view; the database checks it again). Payments,
// refunds and disputes for every business stay on Plans & subscriptions.
import { navigate } from "../router";
import { Invoices } from "../admin/BillingRecords";
import { GrantPack, PlanCard, UsageCard } from "./OverviewCards";
import { Card, Empty } from "./shared";

export default function BillingTab({ data, businessId, can, load, edit }) {
  return (
    <div className="op-grid">
      <PlanCard plan={data.plan} action={can?.("billing.manage") && edit("plan", "Change plan")} />
      <UsageCard usage={data.usage} action={can?.("billing.manage") && <GrantPack businessId={businessId} onGranted={() => load()} />} />
      <Card title="Invoices" description="What Stripe billed this business, as Zella Voice recorded it."
        action={can?.("billing.view") && <button type="button" className="owner-secondary-button op-small" onClick={() => navigate("/plans")}>All payments and refunds</button>}>
        {can?.("billing.view") ? <Invoices businessId={businessId} /> : <Empty>Invoices are shown to admins who can see billing.</Empty>}
      </Card>
    </div>
  );
}
