// One business's page, Billing tab: its own plan (Edit saved plan opens the setup wizard's Plan & pricing step, where a
// billing admin reviews and confirms it), this period's usage with Add pack (billing.manage), and its invoices from
// zella_admin_invoices filtered to this business on the server (billing.view; the database checks it again). Payments,
// refunds and disputes for every business stay on Plans & subscriptions.
import { useEffect, useState } from "react";
import { loadPlanInfo } from "../PlanStep";
import { navigate } from "../router";
import { Invoices } from "../admin/BillingRecords";
import { GrantPack, PlanCard, UsageCard } from "./OverviewCards";
import BillingStateCard from "./BillingState";
import { Card, Empty } from "./shared";

function PlanAction({ businessId, edit }) {
  const [info, setInfo] = useState(null);
  useEffect(() => {
    let current = true;
    loadPlanInfo(businessId).then(
      (result) => { if (current) setInfo(result); },
      () => { if (current) setInfo({ unavailable: true }); },
    );
    return () => { current = false; };
  }, [businessId]);

  if (!info || info.denied) return null;
  if (info.stripe_managed) return <span>Managed through Stripe</span>;
  if (info.stripe_managed !== false) return <span>Subscription status unavailable</span>;
  return info.can_edit ? edit("plan", "Edit saved plan") : null;
}

export default function BillingTab({ data, businessId, can, load, edit, isCancelled, platformRole }) {
  return (
    <div className="op-stack">
    {/* the billing state and Change plan first (docs/admin/MANAGE_BACKEND.md §3) */}
    <BillingStateCard businessId={businessId} can={can} isCancelled={isCancelled} platformRole={platformRole} />
    <div className="op-grid">
      {/* Edit saved plan needs both permissions: billing.manage to change a plan (the server checks it again) and
          businesses.manage to open the setup wizard where the Plan & pricing step lives (the edit helper checks it) */}
      <PlanCard plan={data.plan} action={can?.("billing.manage") && <PlanAction key={businessId} businessId={businessId} edit={edit} />} />
      <UsageCard usage={data.usage} action={can?.("billing.manage") && <GrantPack businessId={businessId} onGranted={() => load()} />} />
      <Card title="Invoices" description="What Stripe billed this business, as Zella Voice recorded it."
        action={can?.("billing.view") && <button type="button" className="owner-secondary-button op-small" onClick={() => navigate("/plans")}>All payments and refunds</button>}>
        {can?.("billing.view") ? <Invoices businessId={businessId} /> : <Empty>Invoices are shown to admins who can see billing.</Empty>}
      </Card>
    </div>
    </div>
  );
}
