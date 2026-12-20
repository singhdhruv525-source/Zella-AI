// Plans and offers: one page in the UI Kit (owner, 20 Dec 2026: "One combined page", the mock-up approved the same
// day). Seven tabs: Overview (with the unpaid bills and calling usage rules, moved from Settings on 20 Dec 2026), Businesses, Price list, Approvals, Offers, Automation, Reports. /plans opens the
// overview and /offers opens Offers; the tab is kept in the address (#price, #offers...). The shared plans editor of
// the old page is gone (owner, 20 Dec 2026: plans come only from the published price list). Reads billing.view; every
// change is checked again by the server (NN-6). Every discount and every offer waits for an approver
// (sql/zella_offer_approval_always.sql).
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { isPlatformOwner } from "../../lib/platformOwner.js";
import { supabase } from "../../supabase";
import { offerViews, paymentsState, readAllOffers } from "../plans.js";
import { readPriceList } from "../priceList.js";
import { readApprovalsPage } from "../plansHome.js";
import { TABS, headLine, tabFrom, tabHash, waitingBadge } from "./plansKit.js";
import { ApprovalsTab, BusinessesTab, OverviewTab, PriceListTab } from "./PlansTabs.jsx";
import { AutomationTab, OffersTab, ReportsTab } from "./OffersTabs.jsx";
import { TAP, callOwnerFunction, maybe } from "./io.js";
import { CallingUsageLedger, CallingUsageRules, UnpaidBillsCard } from "./BillingRules.jsx";

const settled = (r) => (r.status === "fulfilled" ? r.value : undefined);

export default function PlansOffersPage({ onOpenBusiness }) {
  const [tab, setTab] = useState(() => tabFrom(window.location.pathname, window.location.hash));
  const [me, setMe] = useState(null);
  const [userId, setUserId] = useState(null);
  const [tick, setTick] = useState(0);
  const [loading, setLoading] = useState(true);
  const [catalog, setCatalog] = useState({ state: "loading", value: null });
  const [plans, setPlans] = useState(null);         // plans_page totals and payments
  const [approvals, setApprovals] = useState({ state: "loading", value: null });
  const [approvalsPage, setApprovalsPage] = useState(0);
  const [offers, setOffers] = useState({ state: "loading", value: null });
  const [report, setReport] = useState(null);
  const [openOffer, setOpenOffer] = useState(null);
  const [newOffer, setNewOffer] = useState(false);
  const [drafting, setDrafting] = useState(false);
  const [view, setView] = useState(0);   // which 1,000 offers: offers past 1,000 are reached with Previous and Next
  const request = useRef(0);             // only the latest refresh may change what is shown

  useEffect(() => {
    let live = true;
    callOwnerFunction("me_admin").then((m) => live && setMe(m)).catch(() => live && setMe(null));
    supabase.auth.getSession().then(({ data }) => live && setUserId(data?.session?.user?.id ?? null)).catch(() => {});
    return () => { live = false; };
  }, []);

  const load = useCallback(async () => {
    const mine = ++request.current;
    setLoading(true);
    const [c, p, a, o, r] = await Promise.allSettled([
      maybe("pricing_catalog"),
      maybe("plans_page", { view: "business", page: 0, size: 1 }),
      maybe("approvals_page", { page: approvalsPage, size: 25 }),
      readAllOffers((page, size) => maybe("offers_page", { status: "all", page, size }).then((x) => x ?? { available: false }), { view }),
      maybe("discount_report"),
    ]);
    if (mine !== request.current) return;   // a newer refresh started: this answer is old
    try {
      const v = settled(c);
      setCatalog(c.status === "rejected" ? { state: "error", value: null } : v ? { state: "ready", value: readPriceList(v) } : { state: "empty", value: null });
    } catch { setCatalog({ state: "error", value: null }); }
    setPlans(settled(p) ?? null);
    try {
      const v = settled(a);
      setApprovals(a.status === "rejected" ? { state: "error", value: null } : v ? { state: "ready", value: readApprovalsPage(v) } : { state: "empty", value: null });
    } catch { setApprovals({ state: "error", value: null }); }
    setOffers((was) => (o.status === "rejected" ? { state: was.value ? "stale" : "error", value: was.value } : settled(o) ? { state: "ready", value: settled(o) } : { state: "empty", value: null }));
    setReport(settled(r) ?? null);
    setLoading(false);
  }, [approvalsPage, view]);
  useEffect(() => { Promise.resolve().then(load); }, [load, tick]);

  const go = (to) => {
    if (to === tab) return;
    setTab(to); setOpenOffer(null);   // a new offer being written stays (hidden) until it is saved or cancelled
    window.history.replaceState(window.history.state, "", `/plans${tabHash(to)}`);
  };
  const isOwner = isPlatformOwner(me) || offers.value?.is_owner === true;
  const canManage = isOwner || Boolean(me?.permissions?.includes("billing.manage"));
  const payments = plans?.payments === "on" || plans?.payments === "off" ? plans.payments
    : paymentsState(offers.value?.capabilities?.billing, { stale: offers.state === "stale" });
  const badge = waitingBadge(approvals.value?.total);

  return (
    <section className="zv tw:flex tw:flex-col tw:gap-4">
      <header className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:min-w-0">
          <h1 className="tw:m-0 tw:text-[length:var(--zella-text-page)] tw:font-bold tw:leading-tight">Plans and offers</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">{headLine({ version: catalog.value?.catalog_version, payments })}</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button variant="outline" className={TAP} onClick={() => setTick((t) => t + 1)} disabled={loading}><Icon name="refresh" size="sm" /> {loading ? "Loading" : "Refresh"}</Button>
          {isOwner && tab === "offers" && !newOffer && !openOffer && <Button className={TAP} onClick={() => setNewOffer(true)}><Icon name="add" size="sm" /> New offer</Button>}
        </div>
      </header>
      <nav aria-label="Plans and offers" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, label]) => (
          <button key={k} type="button" aria-current={tab === k ? "page" : undefined} onClick={() => go(k)}
            className={`tw:focus-visible:shadow-[var(--zella-focus)] tw:focus-visible:outline-none tw:inline-flex ${TAP} tw:items-center tw:gap-1.5 tw:whitespace-nowrap tw:border-0 tw:border-b-2 tw:border-solid tw:bg-transparent tw:px-3 tw:text-sm ${tab === k ? "tw:border-[var(--zella-live)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {label}{k === "approvals" && badge && <StatusBadge tone="warning">{badge}</StatusBadge>}
          </button>
        ))}
      </nav>
      {tab === "overview" && (
        <OverviewTab me={me} isOwner={isOwner} catalog={catalog.value} catalogState={catalog.state} totals={plans?.totals} approvals={approvals.value}
          offersTotals={offers.value?.totals} report={report} onTab={go} onOpenBusiness={onOpenBusiness} onRetry={load} />
      )}
      {/* the unpaid bills and calling usage rules (owner, 20 Dec 2026: moved here from Settings) */}
      {tab === "overview" && <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2"><UnpaidBillsCard isOwner={isOwner} /><CallingUsageRules /></div>}
      {tab === "businesses" && <BusinessesTab onOpenBusiness={onOpenBusiness} tick={tick} />}
      {/* a price list draft stays mounted (hidden) while another tab shows: it keeps its catalog and saved state and is
          never reopened on an older catalog; leaving the page still asks first (its own leave guard) */}
      {(tab === "price" || drafting) && (
        <div hidden={tab !== "price"}><PriceListTab isOwner={isOwner} catalog={catalog.value} catalogState={catalog.state} totals={plans?.totals} onRetry={load} onDraftChange={setDrafting} /></div>
      )}
      {tab === "approvals" && <ApprovalsTab isOwner={isOwner} approvals={approvals.value} approvalsState={approvals.state} page={approvalsPage} onPage={setApprovalsPage} onDecided={load} />}
      {(tab === "offers" || newOffer) && (
        <div hidden={tab !== "offers"}><OffersTab list={offers.value} listState={offers.state === "stale" ? "ready" : offers.state} stale={offers.state === "stale"} payments={payments} isOwner={isOwner} canManage={canManage}
          me={offers.value?.me ?? userId} onReload={load} onOpenBusiness={onOpenBusiness} openId={openOffer} onOpen={setOpenOffer} newOpen={newOffer} onNew={setNewOffer}
          views={offerViews(offers.value ?? {})} onView={setView} loading={loading} /></div>
      )}
      {tab === "automation" && <AutomationTab onChanged={load} onOpenOffer={(id) => { go("offers"); setOpenOffer(id); }} />}
      {tab === "reports" && <><ReportsTab payments={payments} /><CallingUsageLedger /></>}
    </section>
  );
}
