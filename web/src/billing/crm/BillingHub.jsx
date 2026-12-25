// The Billing page (D-379; the owner approved the design on 25 Dec 2026, drawn from the UI Kit's Finance Dashboard and its Settings, Billing page; ARCHITECTURE 18.4b). It takes
// Money's place in the menu. Two tabs, each with its own address and its own gate: Plan and usage (/app/billing, the owner only, TEN-9) and Customer payments (/app/money, whoever
// works with money). A person with one of them sees that one, without a row of tabs.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { Icon } from "@/Icon";
import { PAYMENT_STOP_READ_ONLY } from "../../paymentStop";
import { useStopped } from "../../paymentStopContext";
import { navigate } from "../../router";
import { CustomerPayments } from "./CustomerPayments";
import { PlanUsage } from "./PlanUsage";
import { mayAddCharges, tabsFor } from "./billingModel";
import { H } from "./parts";

export function BillingSection({ page, pages, workspace, base, refreshKey, onNotice, onOpenPerson }) {
  const tabs = tabsFor(pages), tab = tabs.some(([k]) => k === page) ? page : tabs[0]?.[0], stopped = useStopped(), [panel, setPanel] = useState(null);
  const plan = tab === "billing", canAdd = !plan && mayAddCharges(workspace.role) && !stopped;
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">{tabs.length > 1 || plan ? "Billing" : "Customer payments"}</h1>
        <p className="tw:m-0 tw:pt-1 tw:text-sm tw:text-muted-foreground">{plan ? "Your Zella Voice plan, what you have used and what you pay." : "Payments your team records. Zella Voice doesn't charge your customers."}</p></div>
        {plan ? !stopped && <Button type="button" className={H} onClick={() => setPanel({ kind: "buy", resource: "minutes" })}><Icon name="add" size="sm" />Buy more</Button>
          : canAdd && <Button type="button" className={H} onClick={() => setPanel({ kind: "new" })}><Icon name="add" size="sm" />Add charge</Button>}</div>
      {tabs.length > 1 && <Tabs value={tab} onValueChange={(v) => { setPanel(null); navigate(`${base}/${v}`); }} activationMode="manual" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" aria-label="Billing" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{tabs.map(([k, l]) => <TabsTrigger key={k} value={k} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{l}</TabsTrigger>)}</TabsList></Tabs>}
      {stopped && !plan && workspace.role !== "viewer" && <Notice icon="lock">{PAYMENT_STOP_READ_ONLY}</Notice>}
      {plan ? <PlanUsage workspace={workspace} base={base} refreshKey={refreshKey} onNotice={onNotice} panel={panel} setPanel={setPanel} />
        : <CustomerPayments workspace={workspace} refreshKey={refreshKey} onNotice={onNotice} onOpenPerson={onOpenPerson} panel={panel} setPanel={setPanel} />}
    </div>
  );
}
