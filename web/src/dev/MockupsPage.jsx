// Development only (/dev/mockups/<page>): mock-ups of the admin pages for the owner to approve before they are built,
// made from the real building blocks with example data. Never in a production bundle (App.jsx, import.meta.env.DEV).
//   /dev/mockups/menu-today      the admin menu as approved on 29 Nov
//   /dev/mockups/menu-shadcn     the admin menu laid out the way shadcn's admin blocks do it (decision 1)
//   /dev/mockups/overview        Overview: what needs the owner now
//   /dev/mockups/overview-kit    Overview built from the owner's shadcn UI Kit CRM dashboard
//   /dev/mockups/businesses      Businesses: every business, with filters
//   /dev/mockups/settings        Settings: category tabs with the category's pages in a dropdown (decision 2)
import { useState } from "react";
import { Button } from "@/components/ui/button";
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { AppShell } from "@/components/zv/AppShell.jsx";
import { DataTable } from "@/components/zv/DataTable.jsx";
import { FormField } from "@/components/zv/FormField.jsx";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { ADMIN_SECTIONS, SECTION_GROUPS } from "@/navigation/adminSections.js";
import { SidebarBrand } from "@/navigation/SidebarBrand.jsx";
import { KitOverview } from "./KitOverview.jsx";
import { KitBusinesses } from "./KitBusinesses.jsx";
import { KitBusinessProfile } from "./KitBusinessProfile.jsx";
import { KitVerification } from "./KitVerification.jsx";
import { KitBusinessActivity, KitBusinessAutomations, KitBusinessCalls } from "./KitBusinessTabs.jsx";
import { KitBusinessConfiguration, KitBusinessLocations, KitBusinessPeople, KitBusinessPhone, KitBusinessReceptionist } from "./KitBusinessTabs2.jsx";
import { KitPlanChangeAdmin, KitPlanChangeCrm } from "./KitPlanChange.jsx";
import { KitBusinessBilling, KitBusinessSupport, SetupBilling, SetupSupport } from "./KitBusinessTabs3.jsx";
import { KitCreateNew, KitCreatePhoneForward, KitCreatePhoneNew, KitCreatePlan, KitCreateReview, KitCreateTexting } from "./KitCreateBusiness.jsx";
import { KitProviderTelnyx, KitProviders } from "./KitProviders.jsx";
import { KitApprovalPopup, KitNumberApprove, KitNumberForward, KitNumberNew, KitNumberTelnyx, KitNumberTexting } from "./KitNumbers.jsx";
import { KitIndustries, KitIndustryLive, KitIndustryModules, KitIndustrySetup, KitIndustryWords } from "./KitIndustries.jsx";
import { SetupActivity, SetupAutomations, SetupCalls, SetupConfiguration, SetupLocations, SetupPeople, SetupPhone, SetupReceptionist } from "./KitBusinessSetupTabs.jsx";

// industry identities, copied from sql/zella_industry_identity.sql (tint, deep, ink)
const SPACES = [
  { name: "Dental", tint: "#E3F7F2", deep: "#8BD0BF", ink: "#1F5C4C", icon: "dentistry", live: 12, setup: 2 },
  { name: "Plumbing", tint: "#E3EDF7", deep: "#8BADD0", ink: "#1F3D5C", icon: "plumbing", live: 9, setup: 1 },
  { name: "Restaurant", tint: "#F7E5E3", deep: "#D0918B", ink: "#5C241F", icon: "restaurant", live: 7, setup: 3 },
  { name: "Beauty & Salon", tint: "#F7E7E3", deep: "#D0998B", ink: "#5C2B1F", icon: "content_cut", live: 15, setup: 0 },
  { name: "HVAC", tint: "#E3F0F7", deep: "#8BB9D0", ink: "#1F475C", icon: "hvac", live: 6, setup: 1 },
  { name: "Fitness", tint: "#F7EDE3", deep: "#D0AD8B", ink: "#5C3D1F", icon: "fitness_center", live: 4, setup: 2 },
];

const SUB = {
  Businesses: ["Businesses", "Verification"],
  Industries: ["Industry configuration", "Modules and features"],
  "Plans and offers": ["Plans", "Offers"],
  Operations: ["Platform operations", "Automations", "Integrations"],
  Security: ["Security and abuse", "Users and access", "Audit logs"],
};

function menuToday(current) {
  return SECTION_GROUPS.map((g) => {
    const items = ADMIN_SECTIONS.filter((s) => s.group === g).map((s) => ({ id: s.key, label: s.key, icon: s.icon, href: "#" }));
    // mock-up (owner, 14 Dec 2026): Providers is its own sidebar item, not under Settings
    const at = items.findIndex((i) => i.id === "Messaging");
    if (at >= 0) items.splice(at + 1, 0, { id: "Providers", label: "Providers", icon: "hub", href: "#" });
    return { label: g ?? undefined, items };
  });
}
function menuShadcn() {
  const main = ADMIN_SECTIONS.filter((s) => s.key !== "Settings").map((s) => ({
    id: s.key, label: s.key, icon: s.icon, href: "#",
    children: SUB[s.key]?.map((p) => ({ id: `${s.key}:${p}`, label: p })),
  }));
  return [
    { items: main },
    { label: " ", items: [
      { id: "status", label: "Platform status", icon: "monitor_heart", href: "#" },
      { id: "search", label: "Search businesses", icon: "search", href: "#" },
      { id: "settings", label: "Settings", icon: "settings", href: "#" },
    ] },
  ];
}

function Brand({ withAction }) {
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-4 tw:px-2 tw:pt-3">
      <SidebarBrand caption="Platform control" />
      <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-3">
        <span aria-hidden="true" className="tw:grid tw:size-10 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-primary tw:font-semibold tw:text-primary-foreground">Z</span>
        <span className="tw:flex tw:min-w-0 tw:flex-col">
          <span className="tw:truncate tw:text-base tw:font-semibold">Zella Voice Platform</span>
          <span className="tw:truncate tw:text-sm tw:text-muted-foreground">Zella Voice owner</span>
        </span>
      </div>
      {withAction ? <Button className="tw:w-full"><Icon name="add" size="sm" />Add a business</Button> : null}
    </div>
  );
}

function StatusFooter() {
  return (
    <div className="zv tw:flex tw:items-center tw:gap-3 tw:border-t tw:border-border tw:px-3 tw:py-3">
      <span aria-hidden="true" className="tw:size-2.5 tw:rounded-full tw:bg-[var(--zella-success)]" />
      <span className="tw:flex tw:flex-col">
        <span className="tw:text-sm tw:font-semibold">Platform status</span>
        <span className="tw:text-sm tw:text-muted-foreground">All systems working</span>
      </span>
    </div>
  );
}

function PersonFooter() {
  return (
    <div className="zv tw:flex tw:items-center tw:gap-3 tw:border-t tw:border-border tw:px-3 tw:py-3">
      <span aria-hidden="true" className="tw:grid tw:size-10 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)] tw:font-semibold">A</span>
      <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col">
        <span className="tw:truncate tw:text-sm tw:font-semibold">Alex Example</span>
        <span className="tw:truncate tw:text-sm tw:text-muted-foreground">owner@example.com</span>
      </span>
      <Icon name="unfold_more" size="sm" className="tw:text-muted-foreground" />
    </div>
  );
}

function TopBar({ crumbs, withSearch = true }) {
  return (
    <div className="zv tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
      <nav aria-label="Breadcrumb" className="tw:flex tw:items-center tw:gap-2 tw:text-base">
        {crumbs.map((c, i) => (
          <span key={c} className="tw:flex tw:items-center tw:gap-2">
            {i ? <span aria-hidden="true" className="tw:text-muted-foreground">/</span> : null}
            <span className={i === crumbs.length - 1 ? "tw:font-semibold" : "tw:text-muted-foreground"} aria-current={i === crumbs.length - 1 ? "page" : undefined}>{c}</span>
          </span>
        ))}
      </nav>
      <div className="tw:flex tw:items-center tw:gap-2">
        {withSearch ? (
          <label className="tw:hidden tw:h-[var(--zella-tap-min)] tw:w-72 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-card tw:px-4 tw:text-muted-foreground tw:lg:flex">
            <Icon name="search" size="sm" />
            <input aria-label="Search businesses" placeholder="Search businesses" className="tw:min-w-0 tw:flex-1 tw:bg-transparent tw:text-base tw:text-foreground tw:outline-none" />
            <kbd className="tw:rounded-md tw:border tw:border-border tw:px-1.5 tw:text-xs">⌘K</kbd>
          </label>
        ) : null}
        <Button variant="outline" size="icon" aria-label="Alerts, 1 new"><Icon name="notifications" size="sm" /></Button>
        <Button variant="outline" size="icon" aria-label="Appearance"><Icon name="palette" size="sm" /></Button>
      </div>
    </div>
  );
}

function Card({ title, summary, action, children, className = "" }) {
  return (
    <section className={`zv tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-6 tw:shadow-[var(--zella-shadow-md)] ${className}`}>
      {title ? (
        <header className="tw:mb-4 tw:flex tw:items-start tw:justify-between tw:gap-3">
          <div>
            <h2 className="tw:text-lg tw:font-semibold">{title}</h2>
            {summary ? <p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">{summary}</p> : null}
          </div>
          {action}
        </header>
      ) : null}
      {children}
    </section>
  );
}

function Kpi({ label, value, note }) {
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-5 tw:shadow-[var(--zella-shadow-sm)]">
      <span className="tw:text-sm tw:text-muted-foreground">{label}</span>
      <span className="tw:font-[family-name:var(--zella-display,var(--zella-font))] tw:text-[length:var(--zella-text-kpi)] tw:font-bold tw:leading-none tw:tracking-[-0.02em] tw:tabular-nums">{value}</span>
      <span className="tw:text-sm tw:text-muted-foreground">{note}</span>
    </div>
  );
}

function NeedsRow({ name, industry, why, tone, action }) {
  return (
    <li className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:border-t tw:border-border tw:py-3 tw:first:border-t-0">
      <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col">
        <span className="tw:font-semibold">{name}</span>
        <span className="tw:text-sm tw:text-muted-foreground">{industry}</span>
      </span>
      <StatusBadge tone={tone}>{why}</StatusBadge>
      <Button variant="outline" size="sm" className="tw:min-h-[var(--zella-tap-min)]">{action}</Button>
    </li>
  );
}

function Industries() {
  return (
    <section className="zv tw:mt-10">
      <h2 className="tw:mb-4 tw:text-lg tw:font-semibold">Your industries</h2>
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-3">
        {SPACES.map((s) => (
          <a key={s.name} href="#" className="tw:flex tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:p-5 tw:shadow-[var(--zella-shadow-sm)] tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-[var(--ring)]" style={{ background: s.tint, borderColor: s.deep, color: s.ink }}>
            <span aria-hidden="true" className="tw:grid tw:size-12 tw:place-items-center tw:rounded-full" style={{ background: s.deep }}><Icon name={s.icon} /></span>
            <span className="tw:flex tw:flex-col">
              <span className="tw:text-lg tw:font-semibold">{s.name}</span>
              <span className="tw:text-sm">{s.live} live, {s.setup} setting up</span>
            </span>
          </a>
        ))}
      </div>
    </section>
  );
}

function Overview() {
  return (
    <>
      <PageHeader title="Overview" summary="What needs you right now across every business on Zella Voice. Figures are examples." action={{ label: "Add a business", icon: "add" }} />
      <div className="tw:grid tw:gap-6 tw:xl:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]">
        <Card title="Needs you" summary="Fix these first. Each opens the business on the right step.">
          <ul className="tw:m-0">
            <NeedsRow name="Example Dental Studio" industry="Dental" why="Blocked from going live" tone="danger" action="Finish setup" />
            <NeedsRow name="Example Plumbing Co" industry="Plumbing" why="Number not verified" tone="warning" action="Verify number" />
            <NeedsRow name="Example Bistro" industry="Restaurant" why="Payment overdue" tone="warning" action="Open billing" />
            <NeedsRow name="Example Salon" industry="Beauty & Salon" why="Canceling Jan 31" tone="info" action="See details" />
          </ul>
        </Card>
        <div className="tw:grid tw:grid-cols-2 tw:gap-4 tw:self-start">
          <Kpi label="Live businesses" value="53" note="2 more than last week" />
          <Kpi label="AI receptionists live" value="51" note="2 paused by owners" />
          <Kpi label="Calls, last 30 days" value="8,412" note="96% answered" />
          <Kpi label="Open support tickets" value="4" note="1 waiting over a day" />
        </div>
      </div>
      <Industries />
    </>
  );
}

const ROWS = [
  { id: 1, name: "Example Dental Studio", owner: "Jordan Lee", industry: "Dental", plan: "Nova", status: "Live", tone: "success", calls: 214, updated: "Dec 12" },
  { id: 2, name: "Example Plumbing Co", owner: "Sam Patel", industry: "Plumbing", plan: "Core", status: "Setting up", tone: "info", calls: 0, updated: "Dec 12" },
  { id: 3, name: "Example Salon", owner: "Riley Chen", industry: "Beauty & Salon", plan: "Nova", status: "Payment overdue", tone: "warning", calls: 87, updated: "Dec 11" },
  { id: 4, name: "Example Bistro", owner: "Morgan Diaz", industry: "Restaurant", plan: "Core", status: "Suspended", tone: "danger", calls: 12, updated: "Dec 10" },
  { id: 5, name: "Example HVAC Pros", owner: "Casey Kim", industry: "HVAC", plan: "Nova", status: "Live", tone: "success", calls: 133, updated: "Dec 9" },
  { id: 6, name: "Example Fitness Club", owner: "Avery Brooks", industry: "Fitness", plan: "Core", status: "Live", tone: "success", calls: 58, updated: "Dec 9" },
];

function Businesses() {
  const [sort, setSort] = useState({ column: "name", dir: "asc" });
  return (
    <>
      <PageHeader title="Businesses" summary="Every business on Zella Voice. 96 in total; these rows are examples." action={{ label: "Add a business", icon: "add" }} />
      <Tabs defaultValue="all" className="tw:mb-4 tw:max-w-full tw:overflow-x-auto">
        <TabsList>
          <TabsTrigger value="all">All 96</TabsTrigger>
          <TabsTrigger value="live">Live 53</TabsTrigger>
          <TabsTrigger value="setup">Setting up 31</TabsTrigger>
          <TabsTrigger value="attention">Needs attention 12</TabsTrigger>
        </TabsList>
      </Tabs>
      <div className="tw:mb-4 tw:flex tw:flex-wrap tw:items-end tw:gap-3">
        <div className="tw:w-full tw:max-w-sm"><Input aria-label="Search businesses" placeholder="Search name, owner, email or phone" /></div>
        <Select defaultValue="all"><SelectTrigger aria-label="Industry" className="tw:w-48"><SelectValue /></SelectTrigger>
          <SelectContent><SelectItem value="all">All industries</SelectItem><SelectItem value="dental">Dental</SelectItem><SelectItem value="plumbing">Plumbing</SelectItem></SelectContent></Select>
        <Select defaultValue="all"><SelectTrigger aria-label="Plan" className="tw:w-40"><SelectValue /></SelectTrigger>
          <SelectContent><SelectItem value="all">All plans</SelectItem><SelectItem value="core">Core</SelectItem><SelectItem value="nova">Nova</SelectItem><SelectItem value="apex">Apex</SelectItem><SelectItem value="custom">Custom</SelectItem></SelectContent></Select>
      </div>
      <DataTable
        label="Businesses"
        columns={[
          { key: "name", label: "Business", sortable: true, render: (r) => <span className="tw:flex tw:flex-col"><span className="tw:font-semibold">{r.name}</span><span className="tw:text-sm tw:text-muted-foreground">{r.owner}</span></span> },
          { key: "industry", label: "Industry" },
          { key: "plan", label: "Plan" },
          { key: "status", label: "Status", render: (r) => <StatusBadge tone={r.tone}>{r.status}</StatusBadge> },
          { key: "calls", label: "Calls this week", align: "end", sortable: true },
          { key: "updated", label: "Updated", sortable: true },
        ]}
        rows={ROWS}
        total={96}
        page={1}
        pageSize={25}
        sort={sort}
        onSort={setSort}
        rowActions={() => <Button variant="ghost" size="icon" aria-label="Open business"><Icon name="chevron_right" size="sm" /></Button>}
      />
    </>
  );
}

const CATS = {
  Platform: ["Platform profile", "Branding and appearance", "Localization", "Platform maintenance", "Operational rules"],
  Businesses: ["Business onboarding", "Business provisioning", "Data lifecycle"],
  "Admins and roles": ["Platform roles", "Permissions", "Authentication policies"],
  "Plans and limits": ["Plan management", "Plan entitlements", "Subscription management", "Trials and promotions", "Entitlement enforcement"],
  Billing: ["Billing overview", "Payments", "Calling usage", "Billing configuration"],
  "Texts and email": ["SMS configuration", "Email configuration", "Communication templates", "Delivery monitoring"],
  "Security and privacy": ["Security overview", "Data isolation", "Secrets and credentials", "Data retention", "Privacy controls", "Security audit"],
};

function Settings() {
  const [cat, setCat] = useState("Platform");
  const [page, setPage] = useState("Platform profile");
  return (
    <>
      <PageHeader title="Settings" summary="Platform wide settings for Zella Voice. Values are examples." />
      <div className="zv tw:mb-6 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:overflow-x-auto">
        {Object.keys(CATS).map((c) => c === cat ? (
          <DropdownMenu key={c}>
            <DropdownMenuTrigger asChild>
              <Button variant="secondary" className="tw:bg-[var(--zella-nav-active)]" aria-label={`${c}: ${page}. Choose a page`}>
                {c}<span className="tw:font-normal tw:text-muted-foreground">{page}</span><Icon name="expand_more" size="sm" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start">
              {CATS[c].map((p) => <DropdownMenuItem key={p} onSelect={() => setPage(p)}>{p}</DropdownMenuItem>)}
            </DropdownMenuContent>
          </DropdownMenu>
        ) : (
          <Button key={c} variant="ghost" onClick={() => { setCat(c); setPage(CATS[c][0]); }}>{c}</Button>
        ))}
        <Button variant="ghost">More<Icon name="expand_more" size="sm" /></Button>
      </div>
      <div className="tw:grid tw:max-w-[880px] tw:gap-6">
        <Card title={page} summary="Shown to every business owner and in every email Zella Voice sends.">
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            <FormField id="m-name" label="Platform name"><Input defaultValue="Zella Voice" /></FormField>
            <FormField id="m-support" label="Support email" hint="Businesses reply here."><Input defaultValue="support@example.com" /></FormField>
            <FormField id="m-phone" label="Support phone"><Input defaultValue="+1 555 555 0100" /></FormField>
            <FormField id="m-zone" label="Default time zone"><Input defaultValue="America/New_York" /></FormField>
          </div>
        </Card>
        <Card title="Maintenance notice" summary="Shows a banner to every signed in person.">
          <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-4">
            <label htmlFor="m-maint" className="tw:text-base">Show the maintenance banner</label>
            <Switch id="m-maint" />
          </div>
        </Card>
        <div className="zv tw:sticky tw:bottom-4 tw:flex tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4 tw:shadow-[var(--zella-shadow-pop)]">
          <span className="tw:text-sm tw:text-muted-foreground">All changes saved</span>
          <span className="tw:flex tw:gap-2"><Button variant="outline" disabled>Discard</Button><Button disabled>Save changes</Button></span>
        </div>
      </div>
    </>
  );
}

const PAGES = {
  "menu-today": { crumbs: ["Platform", "Overview"], body: Overview, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  "menu-shadcn": { crumbs: ["Platform", "Businesses"], body: Businesses, nav: menuShadcn, current: "Businesses:Businesses", footer: <PersonFooter />, action: true },
  "business-calls": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessCalls },
  "business-automations": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessAutomations },
  "business-activity": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessActivity },
  "business-receptionist": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessReceptionist },
  "business-receptionist-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupReceptionist },
  "business-phone": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessPhone },
  "business-phone-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupPhone },
  "business-people": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessPeople },
  "business-people-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupPeople },
  "business-configuration": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessConfiguration },
  "business-configuration-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupConfiguration },
  "business-locations": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessLocations },
  "business-locations-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupLocations },
  "business-calls-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupCalls },
  "business-automations-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupAutomations },
  "business-activity-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupActivity },
  "business-billing": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessBilling },
  "business-billing-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupBilling },
  "business-support": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: KitBusinessSupport },
  "business-support-setup": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], nav: menuToday, current: "Businesses", footer: <StatusFooter />, body: SetupSupport },
  "plan-change-admin": { crumbs: ["Platform", "Businesses", "Example Pipe Pros", "Billing"], body: KitPlanChangeAdmin, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "plan-change-crm": { crumbs: ["Example Pipe Pros", "Settings", "Plan"], body: KitPlanChangeCrm, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "verification-kit": { crumbs: ["Platform", "Verification"], body: KitVerification, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "business-profile-live": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: () => <KitBusinessProfile live />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "business-profile": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: KitBusinessProfile, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-new": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitCreateNew, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-phone-new": { crumbs: ["Platform", "Businesses", "Example Rivera Plumbing", "Setup"], body: KitCreatePhoneNew, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-phone-forward": { crumbs: ["Platform", "Businesses", "Example Rivera Plumbing", "Setup"], body: KitCreatePhoneForward, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-texting": { crumbs: ["Platform", "Businesses", "Example Rivera Plumbing", "Setup"], body: KitCreateTexting, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "number-texting": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: KitNumberTexting, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-plan": { crumbs: ["Platform", "Businesses", "Example Rivera Plumbing", "Setup"], body: KitCreatePlan, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-review": { crumbs: ["Platform", "Businesses", "Example Rivera Plumbing", "Setup"], body: KitCreateReview, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "number-new": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: KitNumberNew, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  providers: { crumbs: ["Platform", "Providers"], body: KitProviders, nav: menuToday, current: "Providers", footer: <StatusFooter /> },
  "provider-telnyx": { crumbs: ["Platform", "Providers", "Telnyx"], body: KitProviderTelnyx, nav: menuToday, current: "Providers", footer: <StatusFooter /> },
  "number-popup": { crumbs: ["Platform", "Overview"], body: KitApprovalPopup, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  "number-approve": { crumbs: ["Platform", "Overview"], body: KitNumberApprove, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  "number-forward": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: KitNumberForward, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "number-telnyx": { crumbs: ["Platform", "Settings", "Phone provider"], body: KitNumberTelnyx, nav: menuToday, current: "Settings", footer: <StatusFooter /> },
  "industries-kit": { crumbs: ["Platform", "Industries"], body: KitIndustries, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-setup": { crumbs: ["Platform", "Industries", "Healthcare"], body: KitIndustrySetup, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-live": { crumbs: ["Platform", "Industries", "Plumbing"], body: KitIndustryLive, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-words": { crumbs: ["Platform", "Industries", "Plumbing"], body: KitIndustryWords, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-modules": { crumbs: ["Platform", "Industries", "Plumbing"], body: KitIndustryModules, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "businesses-kit": { crumbs: ["Platform", "Businesses"], body: KitBusinesses, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "overview-kit": { crumbs: ["Platform", "Overview"], body: () => <KitOverview Spaces={Industries} />, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  overview: { crumbs: ["Platform", "Overview"], body: Overview, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  businesses: { crumbs: ["Platform", "Businesses"], body: Businesses, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  settings: { crumbs: ["Platform", "Settings"], body: Settings, nav: menuToday, current: "Settings", footer: <StatusFooter /> },
};

export default function MockupsPage() {
  const key = window.location.pathname.split("/")[3] || "overview";
  const p = PAGES[key] ?? PAGES.overview;
  const Body = p.body;
  return (
    <div className="owner-app">
      <AppShell nav={p.nav(p.current)} current={p.current} brand={<Brand withAction={p.action} />} footer={p.footer} header={<TopBar crumbs={p.crumbs} />}>
        <div data-block="app-shell" className="zv tw:mx-auto tw:max-w-[1240px]"><Body /></div>
      </AppShell>
    </div>
  );
}
