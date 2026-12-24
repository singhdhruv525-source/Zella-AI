import PaymentStopPreview from "./PaymentStopPreview.jsx";
import { CRM_BASE } from "./KitCrmBase.jsx";
import { CRM_COMMON } from "./KitCrmCommonBase.jsx";
import { CALLS_FULL } from "./KitCallsFull.jsx";
import { MESSAGES_FULL } from "./KitMessagesFull.jsx";
import { TASKS_FULL } from "./KitTasksFull.jsx";
import { CALENDAR_FULL } from "./KitCalendarFull.jsx";
import { SIVA_FULL } from "./KitSivaFull.jsx";
import { SIVA_LOOKS } from "./KitSivaLooks.jsx";
import { SIVA_FLOW } from "./KitSivaFlow.jsx";
import { SIVA_PAGES } from "./KitSivaPages.jsx";
import { SIVA_STUDIO } from "./KitSivaStudio.jsx";
import { SIVA_SIMPLE } from "./KitSivaSimple.jsx";
import { SIVA_PAGE } from "./KitSivaPage.jsx";
import { SIVA_TABS } from "./KitSivaTabs.jsx";
import { CLIENTS_FULL } from "./KitClientsFull.jsx";
import RenewPlanPreview, { PayNowPreview } from "./RenewPlanPreview.jsx";
// Development only (/dev/mockups/<page>): mock-ups of the admin pages for the owner to approve before they are built,
// made from the real building blocks with example data. Never in a production bundle (App.jsx, import.meta.env.DEV).
//   /dev/mockups/menu-today      the admin menu as approved on 29 Nov
//   /dev/mockups/menu-shadcn     the admin menu laid out the way shadcn's admin blocks do it (decision 1)
//   /dev/mockups/overview        Overview: what needs the owner now
//   /dev/mockups/overview-kit    Overview built from the owner's shadcn UI Kit CRM dashboard
//   /dev/mockups/businesses      Businesses: every business, with filters
//   /dev/mockups/settings        Settings: category tabs with the category's pages in a dropdown (decision 2)
//   /dev/mockups/set-platform|rules|data|legal|system|account  Settings in the UI Kit, six tabs (mock up)
//   /dev/mockups/create-team     Create a business, step 6: the team, in the industry's own word
//   /dev/mockups/create-automations  Create a business, the Automations step
//   /dev/mockups/sec-* and audit-*  Security and abuse, and Audit logs, in the UI Kit (KitSecurityAudit.jsx)
//   /dev/mockups/sec-built and audit-built  the built pages, for screenshots with faked server answers
//   /dev/mockups/signups-built[?id=<id>&tab=<tab>|?show=<status>]  the built Signups list and one signup (D-348 layout), faked answers
//   /dev/mockups/businesses-built[?approved=<id>]  the built All businesses list with Came from (faked rows)
//   /dev/mockups/drafts-customer-built  the business's real "Filled in by Zella Voice" banner on the real step frame, faked answers
//   /dev/mockups/livechat-built[?id=<id>] the built Help assistant page on its Live chat tab (D-341, D-349), for screenshots with faked answers
//   /dev/mockups/supportpage-built           the built Support page, tickets only (D-349)
//   /dev/mockups/assistant-built[?tab=<tab>&article=<id|new>] the built Help assistant page (D-346), for screenshots with faked answers
//   /dev/mockups/create-team-built  the built team step in the real wizard, for screenshots beside the mock-up
//   /dev/mockups/mod-*, mod-android-*, mod-dark-*  the app's sign-up, modern interface in the Zella Voice colours
//   /dev/mockups/app-ios-*, app-android-*  the app's sign-up, modern iOS and Android (D-324); notes at sua-notes
//   /dev/mockups/sua-1-account, sua-3-business, sua-5-plan, sua-7-payment  the website's sign-up at desktop width
//   /dev/mockups/admin-signup*   the admin's New signups list, the approval review and Ask for changes
//   /dev/mockups/signups2-*      Signups as part of Businesses (owner, 21 Dec 2026): list, one signup with the business page look, after approval
//   /dev/mockups/support-built   the built Support page, for screenshots beside the mock-up
//   /dev/mockups/base-*         the CRM common base, six groups (ARCHITECTURE 18.4a, D-352, D-353) (KitCrmCommonBase.jsx)
//   /dev/mockups/crmb-*         the business CRM base in the UI Kit, following the kit's industry templates (KitCrmBase.jsx)
//   /dev/mockups/ops-built[-golive|-automations|-failed|-integrations]  the built Operations page, for screenshots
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
import { KitLiveEdit } from "./KitLiveEdit.jsx";
import { KitTextInbox } from "./KitTextInbox.jsx";
import { CrmFrame } from "./CrmFrame.jsx";
import { builtBusinessPage } from "./BuiltBusinessPage.jsx";
import { KitTeamStep } from "./KitTeamStep.jsx";
import { SuAlmostReady, SuTwoStep, SuAccount, SuBusiness, SuChanges, SuChecklist, SuConsent, SuDeclined, SuDemo, SuNotes, SuNotifications, SuPayment, SuPhone, SuPlan, SuReceptionist, SuReview, SuTeach, SuWaiting, SuWelcome } from "./KitSelfSignup.jsx";
import { AdminSignupReview, AdminSignups } from "./KitSignupAdmin.jsx";
import { DraftAdminContinue, DraftAdminList, DraftCustomerFilled } from "./KitSignupDrafts.jsx";
import { BusinessesAfterApproval, SignupOpen, SignupsApproved, SignupsList, menuSignups } from "./KitSignupsUnderBusiness.jsx";
import { ChatAdminList, ChatAdminOpen, ChatCustomer } from "./KitSupportChat.jsx";
import HelpAssistantPage from "../admin/helpAssistant/HelpAssistantPage.jsx";
import SupportPage from "../admin/supportChat/SupportPage";
import ChatWaitingToast from "../admin/supportChat/ChatWaitingToast";
import { AssistBehavior, AssistEditor, AssistKnowledge, AssistTest } from "./KitHelpAssistant.jsx";
import { AppNotes, AppRoute } from "./KitAppSignup.jsx";
import { AuthAdmin, AuthAdminCode, AuthCode, AuthForgot, AuthInvite, AuthPassword, AuthReset, AuthSignIn } from "./KitAuthScreens.jsx";
import { ModernRoute } from "./KitAppModern.jsx";
import { KitSettingsAccount, KitSettingsData, KitSettingsLegal, KitSettingsPlatform, KitSettingsRules, KitSettingsSystem } from "./KitSettings.jsx";
import SecurityAbuse from "../SecurityAbuse.jsx";
import AuditLogs from "../AuditLogs.jsx";
import { KitAuditEmpty, KitAuditEntry, KitAuditError, KitAuditList, KitSecCoverage, KitSecIncident, KitSecIncidents, KitSecNotSetUp, KitSecOverview, KitSecReadOnly, KitSecRules } from "./KitSecurityAudit.jsx";
import { TeamStepBuilt } from "./TeamStepBuilt.jsx";
import { KitPlanStep } from "./KitPlanStep.jsx";
import { KitReceptionistStep } from "./KitReceptionistStep.jsx";
import { KitHoursStep } from "./KitHoursStep.jsx";
import { KitAddonsStep } from "./KitAddonsStep.jsx";
import { KitReviewStep } from "./KitReviewStep.jsx";
import { KitSupportList, KitSupportTicket, KitSupportAccess, KitSupportNew } from "./KitSupport.jsx";
import { SupportBuilt } from "./SupportBuilt.jsx";
import PlansOffersPage from "../admin/plansKit/PlansOffersPage.jsx";
import SettingsPage from "../SettingsPage.jsx";
import UsersAccess from "../UsersAccess.jsx";
import OwnerOverview from "../OwnerOverview.jsx";
import { KitPlansOverview, KitPlansBusinesses, KitPlansPrice, KitPlansApprovals, KitOffers, KitOfferNew, KitOffersAutomation, KitOffersReports } from "./KitPlansOffers.jsx";
import { KitOpsHealth, KitOpsGoLive, KitOpsAutomations, KitOpsIntegrations } from "./KitOperations.jsx";
import OperationsPage from "../admin/opsKit/OperationsPage.jsx";
// the built Operations page as a Zella Voice owner sees it (every button), for screenshots beside the mock-up
const PREVIEW_ME = { platform_owner: true, permissions: ["businesses.view", "integrations.manage", "support.manage", "platform.configure"] };
import { KitAutomationsStep } from "./KitAutomationsStep.jsx";
import { KitMsgOverview, KitMsgDelivery, KitMsgTemplates, KitMsgBusinessEmails, KitMsgConsent, KitMsgSender } from "./KitMessaging.jsx";
import { KitAiToday, KitAiNumbers, KitAiReceptionists, KitAiCalls, KitAiQuality, KitAiSwitches } from "./KitAiPhone.jsx";
import IndustriesPage from "../admin/industries/IndustriesPage.jsx";
import BusinessesPage from "../BusinessesPage.jsx";
import SignupsPage from "../admin/signups/SignupsPage.jsx";
import ModulesKit from "../admin/industries/ModulesKit.jsx";
import { KitIndustriesList, KitIndustryAi, KitIndustryHealthcare, KitIndustryLaunch, KitIndustryModules, KitIndustryPlumbing, KitIndustryWords, KitModulesPage } from "./KitIndustriesV2.jsx";
import ProvidersPage from "../admin/ProvidersPage.jsx";
import MessagingPage from "../admin/MessagingPage.jsx";
import AiPhonePage from "../admin/aiphone/AiPhonePage.jsx";
import { TeamMarksProvider } from "../signup/TeamFilled.jsx";
import { SignupFrame } from "../signup/SignupFrame.jsx";
// the built AI and phone page for screenshots next to the mock-up: ?v=<view> opens one view
const AiPhoneBuilt = () => <AiPhonePage me={{ permissions: ["businesses.view", "telephony.manage"] }} sub={new URLSearchParams(window.location.search).get("v")} onOpenBusiness={() => {}} />;

// The built Providers page in the admin shell, for screenshots next to the mock-up: ?p=<service> opens one service.
// The built Messaging page, for screenshots next to the mock-up: ?v=<tab> opens one tab.
const MessagingBuilt = () => <MessagingPage me={{ permissions: ["businesses.view", "comms.manage"] }} sub={new URLSearchParams(window.location.search).get("v") || null} onOpenBusiness={() => {}} />;
const ProvidersBuilt = () => <ProvidersPage sub={new URLSearchParams(window.location.search).get("p") || null} />;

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
  return SECTION_GROUPS.map((g) => ({
    label: g ?? undefined,
    items: ADMIN_SECTIONS.filter((s) => s.group === g).map((s) => ({ id: s.key, label: s.key, icon: s.icon, href: "#" })),
  }));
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
  { id: 1, name: "Example Dental Studio", owner: "Jordan Lee", industry: "Dental", plan: "Apex", status: "Live", tone: "success", calls: 214, updated: "Dec 12" },
  { id: 2, name: "Example Plumbing Co", owner: "Sam Patel", industry: "Plumbing", plan: "Core", status: "Setting up", tone: "info", calls: 0, updated: "Dec 12" },
  { id: 3, name: "Example Salon", owner: "Riley Chen", industry: "Beauty & Salon", plan: "Apex", status: "Payment overdue", tone: "warning", calls: 87, updated: "Dec 11" },
  { id: 4, name: "Example Bistro", owner: "Morgan Diaz", industry: "Restaurant", plan: "Core", status: "Suspended", tone: "danger", calls: 12, updated: "Dec 10" },
  { id: 5, name: "Example HVAC Pros", owner: "Casey Kim", industry: "HVAC", plan: "Apex", status: "Live", tone: "success", calls: 133, updated: "Dec 9" },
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
          <SelectContent><SelectItem value="all">All plans</SelectItem><SelectItem value="pro">Pro</SelectItem><SelectItem value="starter">Starter</SelectItem></SelectContent></Select>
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

// The built Industries pages in the admin shell, for screenshots next to the mock-up: ?i=<slug>&t=<tab>
const IndustriesBuilt = () => { const q = new URLSearchParams(window.location.search); return <IndustriesPage sub={q.get("i")} itemId={q.get("t")} onOpenIndustryBusinesses={() => {}} />; };

// The built Signups pages (Businesses, Signups) in the admin shell, for screenshots with faked server answers: ?id=<id>
// opens one signup, &tab=<tab> its tab
const AssistantBuilt = () => { const q = new URLSearchParams(window.location.search); const a = q.get("article");
  return <HelpAssistantPage initialTab={q.get("tab") || "knowledge"} initialArticle={a === "new" ? null : a || undefined} />; };
// Live chat is a tab of the Help assistant page, its own item below Support (D-349); Support is tickets only
const LiveChatBuilt = () => { const id = new URLSearchParams(window.location.search).get("id"); return <><HelpAssistantPage initialTab="chat" openChat={id ? { id, key: 1 } : { id: null, key: 0 }} onOpenBusiness={() => {}} onOpenSignup={() => {}} />{new URLSearchParams(window.location.search).get("toast") ? <ChatWaitingToast onJoin={() => {}} /> : null}</>; };
const SupportPageBuilt = () => <SupportPage onOpenBusiness={() => {}} myEmail="owner@example.com" />;
const SignupsBuilt = () => { const q = new URLSearchParams(window.location.search); return <SignupsPage itemId={q.get("id")} tab={q.get("tab")} onOpenBusiness={() => {}} />; };
// the built All businesses list with faked rows, to show Came from and the banner after an approval
const BUILT_BIZ = [
  ["b1", "Example Pipe Pros", "Plumbing", "self_signup", "draft", "2026-12-21T14:40:00Z"], ["b2", "Example Law Office", "Legal", "self_signup", "draft", "2026-12-20T21:12:00Z"],
  ["b3", "Example Smile Dental", "Dental", "team", "live", "2026-12-12T15:00:00Z"], ["b4", "Example Pet Care", "Pet care", "self_signup", "live", "2026-12-19T15:05:00Z"],
  ["b5", "Example Salon", "Beauty & Salon", "team", "live", "2026-12-10T15:00:00Z"],
].map(([id, name, industry, from, stage, at]) => ({ id: `0000000${id.slice(1)}-0000-4000-8000-00000000000${id.slice(1)}`, name, industry_name: industry, cameFrom: from, stage,
  onboarding_status: stage === "live" ? "active" : "started", is_active: stage === "live", created_at: at, owner: { name: "Owner Example", email: `owner@${name.split(" ")[1].toLowerCase()}.example.com`, status: "accepted" },
  plan: { tier: "nova", version: 12, billing_interval: "monthly" }, problems: { count: 0, items: [] }, lastCallAt: stage === "live" ? "2026-12-21T12:00:00Z" : null }));
const BusinessesBuilt = () => {
  const approved = new URLSearchParams(window.location.search).get("approved") ? BUILT_BIZ[0].id : null;
  const state = { list: { rows: BUILT_BIZ, total: BUILT_BIZ.length, page: 0, filtered: false, stats: { totalBusinesses: 5, live: 3, drafts: 2 }, industries: [] },
    loading: false, error: "", loadedAt: new Date("2026-12-21T15:00:00Z"), filters: {}, setFilters: () => {}, clearFilters: () => {}, setPage: () => {}, pageable: true, reload: () => {} };
  return <BusinessesPage state={state} search="" onSearch={() => {}} canManage onCreate={() => {}} onOpen={() => {}} onSetup={() => {}} approvedId={approved} onOpenSignups={() => {}} />;
};

// self sign-up: the customer's screens are full pages (no admin shell)
// the website's sign-up at desktop width (the owner's UI Kit, D-325); the app's screens are app-ios-* and app-android-*
const SIGNUP = {
  "su-00-welcome": SuDemo,
  "su-01-account": SuAccount, "su-02-account-code": () => <SuAccount code />,
  "su-03-consent": SuConsent,
  "su-04-business": SuBusiness, "su-04-business-save-failed": () => <SuBusiness saved="failed" />, "su-05-business-industries": () => <SuBusiness open />,
  "su-06-teach-importing": () => <SuTeach state="importing" />, "su-07-teach": SuTeach, "su-08-teach-failed": () => <SuTeach state="failed" />,
  "su-09-receptionist": SuReceptionist,
  "su-09-receptionist-spanish": () => <SuReceptionist lang="en+es" />,
  // every sign-in and sign-up screen on the one split layout (owner, 21 Dec 2026)
  "auth-signin": AuthSignIn, "auth-code": AuthCode, "auth-password": AuthPassword, "auth-forgot": AuthForgot, "auth-reset": AuthReset,
  "auth-signup": SuAccount, "auth-admin": AuthAdmin, "auth-admin-code": AuthAdminCode, "auth-invite": AuthInvite,
  "auth-demo-mid": () => <AuthSignIn frame={3} />, "auth-demo-booked": () => <AuthSignIn frame={6} />,
  "su-10-plan": SuPlan, "su-11-plan-yearly": () => <SuPlan initialYearly />,
  "su-12-review": SuReview, "su-12-review-busy": () => <SuReview busy />,
  "su-13-payment": SuPayment, "su-14-payment-declined": () => <SuPayment declined />, "su-14-payment-paid": () => <SuPayment paid />,
  "su-15-checklist": SuChecklist, "su-16-checklist-id": () => <SuChecklist stage="id" />,
  "su-17-phone-new": SuPhone, "su-18-phone-keep": () => <SuPhone pick="keep" />,
  "su-19-notifications": SuNotifications,
  "su-20-test-call": () => <SuChecklist stage="call" />, "su-21-checklist-ready": () => <SuChecklist stage="ready" />,
  "su-22-waiting": SuWaiting, "su-23-waiting-after-hours": () => <SuWaiting afterHours />,
  "su-24-changes": SuChanges, "su-25-declined": SuDeclined,
  "su-26-welcome": SuWelcome,
  // the Zella Voice Help chat and signup drafts (owner, 21 Dec 2026), KitSupportChat.jsx and KitSignupDrafts.jsx
  "chat-bubble": () => <ChatCustomer />,
  ...Object.fromEntries(["open", "answer", "plans", "ask", "critical", "handoff", "card", "closed"].map((k) => [`chat-${k}`, () => <ChatCustomer state={k} />])),
  "chat-customer-filled": DraftCustomerFilled,
  // the built banner on the real step frame (D-348), with faked answers for zella_signup_draft_marks
  "drafts-customer-built": () => (
    <TeamMarksProvider enabled go={() => {}}>
      <SignupFrame step="setup" title="Almost there" lead="A few quick things before we go live. Your answers save as you go." next="Submit" hint="Check the steps Zella Voice filled in first." onNext={() => {}}>
        <p className="tw:m-0 tw:text-muted-foreground">Your checklist shows here.</p>
      </SignupFrame>
    </TeamMarksProvider>
  ),
  "su-25b-almost-ready": SuAlmostReady, "su-25c-two-step": SuTwoStep,
  "su-notes": SuNotes,
  // the earlier keys, kept so old links still open
  "sua-1-account": SuAccount, "sua-3-business": SuBusiness, "sua-5-plan": SuPlan, "sua-7-payment": SuPayment,
};

// The built Security and abuse and Audit logs pages in the admin shell, for screenshots with faked server answers:
// ?perms=view shows an admin who may only view.
const builtPerms = () => (new URLSearchParams(window.location.search).get("perms") === "view" ? ["security.view", "audit.view"] : ["security.view", "security.manage", "platform.configure", "audit.view"]);
const SecurityBuilt = () => <SecurityAbuse permissions={builtPerms()} onOpenBusiness={() => {}} />;
const AuditBuilt = () => <AuditLogs onOpenBusiness={() => {}} />;

const PAGES = {
  "admin-signups": { crumbs: ["Platform", "Businesses", "New signups"], body: AdminSignups, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-signup-review": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: AdminSignupReview, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-signup-decline": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: () => <AdminSignupReview decline />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-signup-approve": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: () => <AdminSignupReview approve />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-provision-working": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: () => <AdminSignupReview provision="working" />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-provision-waiting": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: () => <AdminSignupReview provision="waiting" />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-provision-failed": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: () => <AdminSignupReview provision="failed" />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-signup-review-model": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: () => <AdminSignupReview modelOpen />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "admin-signup-changes": { crumbs: ["Platform", "Businesses", "New signups", "Example Pipe Pros"], body: () => <AdminSignupReview changes />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  // the built admin Settings (owner, 20 Dec 2026), each section with the server's answers faked for screenshots
  ...Object.fromEntries(["platform", "rules", "data", "legal", "system", "account"].map((k) => [`set-built-${k}`,
    { crumbs: ["Platform", "Settings"], body: () => <SettingsPage section={k === "platform" ? undefined : k} onSignOut={() => {}} />, nav: menuToday, current: "Settings", footer: <StatusFooter /> }])),
  "users-built": { crumbs: ["Platform", "Users & access"], body: () => <UsersAccess me={{ platform_owner: true, role: "zella_owner", permissions: ["roles.manage", "security.view"] }} />, nav: menuToday, current: "Users & access", footer: <StatusFooter /> },
  "overview-built": { crumbs: ["Platform", "Overview"], body: () => <OwnerOverview onOpenBusiness={() => {}} onNavigate={() => {}} showNumbers />, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  "support-list": { crumbs: ["Platform", "Support"], body: KitSupportList, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "support-ticket": { crumbs: ["Platform", "Support"], body: KitSupportTicket, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "support-access": { crumbs: ["Platform", "Support"], body: KitSupportAccess, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "support-new": { crumbs: ["Platform", "Support"], body: KitSupportNew, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "support-built": { crumbs: ["Platform", "Support"], body: SupportBuilt, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "plans-built": { crumbs: ["Platform", "Plans and offers"], body: () => <PlansOffersPage onOpenBusiness={() => {}} />, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  "plans-overview": { crumbs: ["Platform", "Plans and offers"], body: KitPlansOverview, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  "plans-businesses": { crumbs: ["Platform", "Plans and offers", "Businesses"], body: KitPlansBusinesses, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  "plans-price": { crumbs: ["Platform", "Plans and offers", "Price list"], body: KitPlansPrice, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  "plans-approvals": { crumbs: ["Platform", "Plans and offers", "Approvals"], body: KitPlansApprovals, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  offers: { crumbs: ["Platform", "Plans and offers", "Offers"], body: KitOffers, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  "offers-new": { crumbs: ["Platform", "Plans and offers", "New offer"], body: KitOfferNew, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  "offers-automation": { crumbs: ["Platform", "Plans and offers", "Automation"], body: KitOffersAutomation, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  "offers-reports": { crumbs: ["Platform", "Plans and offers", "Reports"], body: KitOffersReports, nav: menuToday, current: "Plans and offers", footer: <StatusFooter /> },
  // Settings in the UI Kit (owner, 20 Dec 2026): six tabs, mock up only
  ...Object.fromEntries([["platform", KitSettingsPlatform], ["rules", KitSettingsRules], ["data", KitSettingsData], ["legal", KitSettingsLegal], ["system", KitSettingsSystem], ["account", KitSettingsAccount]]
    .map(([k, body]) => [`set-${k}`, { crumbs: ["Platform", "Settings"], body, nav: menuToday, current: "Settings", footer: <StatusFooter /> }])),
  "ops-health": { crumbs: ["Platform", "Operations"], body: KitOpsHealth, nav: menuToday, current: "Operations", footer: <StatusFooter /> },
  "ops-golive": { crumbs: ["Platform", "Operations"], body: KitOpsGoLive, nav: menuToday, current: "Operations", footer: <StatusFooter /> },
  "ops-automations": { crumbs: ["Platform", "Operations"], body: KitOpsAutomations, nav: menuToday, current: "Operations", footer: <StatusFooter /> },
  "ops-integrations": { crumbs: ["Platform", "Operations"], body: KitOpsIntegrations, nav: menuToday, current: "Operations", footer: <StatusFooter /> },
  ...Object.fromEntries([["", "health"], ["-golive", "go-live"], ["-automations", "automations"], ["-failed", "automations", "failed"], ["-integrations", "integrations"]].map(([suffix, tab, view]) => [`ops-built${suffix}`,
    { crumbs: ["Platform", "Operations"], body: () => <OperationsPage me={PREVIEW_ME} preview={{ tab, view: view ?? "directory" }} onNavigate={() => {}} onOpenBusiness={() => {}} />, nav: menuToday, current: "Operations", footer: <StatusFooter /> }])),
  "crm-text-inbox": { body: KitTextInbox, crm: "inbox" },
  "messaging-overview": { crumbs: ["Platform", "Messaging"], body: KitMsgOverview, nav: menuToday, current: "Messaging", footer: <StatusFooter /> },
  "messaging-delivery": { crumbs: ["Platform", "Messaging"], body: KitMsgDelivery, nav: menuToday, current: "Messaging", footer: <StatusFooter /> },
  "messaging-templates": { crumbs: ["Platform", "Messaging"], body: KitMsgTemplates, nav: menuToday, current: "Messaging", footer: <StatusFooter /> },
  "messaging-business-emails": { crumbs: ["Platform", "Messaging"], body: KitMsgBusinessEmails, nav: menuToday, current: "Messaging", footer: <StatusFooter /> },
  "messaging-consent": { crumbs: ["Platform", "Messaging"], body: KitMsgConsent, nav: menuToday, current: "Messaging", footer: <StatusFooter /> },
  "messaging-sender": { crumbs: ["Platform", "Providers"], body: KitMsgSender, nav: menuToday, current: "Messaging", footer: <StatusFooter /> },
  "aiphone-built": { crumbs: ["Platform", "AI and phone"], body: AiPhoneBuilt, nav: menuToday, current: "AI and phone", footer: <StatusFooter /> },
  "aiphone-today": { crumbs: ["Platform", "AI and phone"], body: KitAiToday, nav: menuToday, current: "AI and phone", footer: <StatusFooter /> },
  "aiphone-numbers": { crumbs: ["Platform", "AI and phone"], body: KitAiNumbers, nav: menuToday, current: "AI and phone", footer: <StatusFooter /> },
  "aiphone-receptionists": { crumbs: ["Platform", "AI and phone"], body: KitAiReceptionists, nav: menuToday, current: "AI and phone", footer: <StatusFooter /> },
  "aiphone-calls": { crumbs: ["Platform", "AI and phone"], body: KitAiCalls, nav: menuToday, current: "AI and phone", footer: <StatusFooter /> },
  "aiphone-quality": { crumbs: ["Platform", "AI and phone"], body: KitAiQuality, nav: menuToday, current: "AI and phone", footer: <StatusFooter /> },
  "aiphone-switches": { crumbs: ["Platform", "AI and phone"], body: KitAiSwitches, nav: menuToday, current: "AI and phone", footer: <StatusFooter /> },
  "sec-overview": { crumbs: ["Platform", "Security and abuse"], body: KitSecOverview, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "sec-incidents": { crumbs: ["Platform", "Security and abuse"], body: KitSecIncidents, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "sec-incident": { crumbs: ["Platform", "Security and abuse"], body: KitSecIncident, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "sec-coverage": { crumbs: ["Platform", "Security and abuse"], body: KitSecCoverage, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "sec-rules": { crumbs: ["Platform", "Security and abuse"], body: KitSecRules, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "sec-readonly": { crumbs: ["Platform", "Security and abuse"], body: KitSecReadOnly, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "sec-notsetup": { crumbs: ["Platform", "Security and abuse"], body: KitSecNotSetUp, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "audit-list": { crumbs: ["Platform", "Audit logs"], body: KitAuditList, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "audit-entry": { crumbs: ["Platform", "Audit logs"], body: KitAuditEntry, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "audit-empty": { crumbs: ["Platform", "Audit logs"], body: KitAuditEmpty, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "audit-error": { crumbs: ["Platform", "Audit logs"], body: KitAuditError, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "sec-built": { crumbs: ["Platform", "Security and abuse"], body: SecurityBuilt, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "audit-built": { crumbs: ["Platform", "Audit logs"], body: AuditBuilt, nav: menuToday, current: "Security", footer: <StatusFooter /> },
  "menu-today": { crumbs: ["Platform", "Overview"], body: Overview, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  "menu-shadcn": { crumbs: ["Platform", "Businesses"], body: Businesses, nav: menuShadcn, current: "Businesses:Businesses", footer: <PersonFooter />, action: true },
  "create-receptionist": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitReceptionistStep, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-hours-kit": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitHoursStep, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-addons-kit": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitAddonsStep, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-review-kit": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitReviewStep, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-plan": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitPlanStep, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-automations": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitAutomationsStep, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "messaging-built": { crumbs: ["Platform", "Messaging"], body: MessagingBuilt, nav: menuToday, current: "Messaging", footer: <StatusFooter /> },
  "providers-built": { crumbs: ["Platform", "Providers"], body: ProvidersBuilt, nav: menuToday, current: "Providers", footer: <StatusFooter /> },
  "industries-v2": { crumbs: ["Platform", "Industries"], body: KitIndustriesList, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-v2-plumbing": { crumbs: ["Platform", "Industries", "Plumbing"], body: KitIndustryPlumbing, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-v2-healthcare": { crumbs: ["Platform", "Industries", "Healthcare"], body: KitIndustryHealthcare, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-v2-launch": { crumbs: ["Platform", "Industries", "Healthcare"], body: KitIndustryLaunch, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-v2-words": { crumbs: ["Platform", "Industries", "Plumbing"], body: KitIndustryWords, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-v2-ai": { crumbs: ["Platform", "Industries", "Healthcare"], body: KitIndustryAi, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "industry-v2-modules": { crumbs: ["Platform", "Industries", "Plumbing"], body: KitIndustryModules, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  // the Help assistant page (owner, 21 Dec 2026, D-346): mock-ups only, KitHelpAssistant.jsx
  "assist-knowledge": { crumbs: ["Platform", "Support", "Help assistant"], body: AssistKnowledge, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "assist-editor": { crumbs: ["Platform", "Support", "Help assistant"], body: AssistEditor, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "assist-behavior": { crumbs: ["Platform", "Support", "Help assistant"], body: AssistBehavior, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "assist-test": { crumbs: ["Platform", "Support", "Help assistant"], body: AssistTest, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "chat-admin-list": { crumbs: ["Platform", "Support"], body: ChatAdminList, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "chat-admin-alert": { crumbs: ["Platform", "Support"], body: () => <ChatAdminList alert />, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "chat-admin-open": { crumbs: ["Platform", "Support", "Live chat"], body: ChatAdminOpen, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "chat-admin-joined": { crumbs: ["Platform", "Support", "Live chat"], body: () => <ChatAdminOpen joined />, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "chat-admin-context-signup": { crumbs: ["Platform", "Support", "Live chat"], body: () => <ChatAdminOpen kind="signup" />, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "chat-admin-context-live": { crumbs: ["Platform", "Support", "Live chat"], body: () => <ChatAdminOpen kind="live" />, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  // Sign-ups as part of Businesses (owner, 21 Dec 2026; replaces the Drafts mock-ups): KitSignupsUnderBusiness.jsx
  "signups2-list": { crumbs: ["Platform", "Businesses", "Signups"], body: SignupsList, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "signups2-list-approved": { crumbs: ["Platform", "Businesses", "Signups"], body: SignupsApproved, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "signups2-open": { crumbs: ["Platform", "Businesses", "Signups", "Example Pipe Pros"], body: () => <SignupOpen />, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "signups2-open-progress": { crumbs: ["Platform", "Businesses", "Signups", "Example HVAC Pros"], body: () => <SignupOpen waiting={false} />, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "signups2-open-overview": { crumbs: ["Platform", "Businesses", "Signups", "Example Pipe Pros"], body: () => <SignupOpen tab="Overview" />, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "signups2-open-billing": { crumbs: ["Platform", "Businesses", "Signups", "Example Pipe Pros"], body: () => <SignupOpen tab="Billing" />, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "signups2-open-chat": { crumbs: ["Platform", "Businesses", "Signups", "Example Pipe Pros"], body: () => <SignupOpen tab="Chat" />, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "signups2-businesses": { crumbs: ["Platform", "Businesses", "All businesses"], body: BusinessesAfterApproval, nav: menuSignups, current: "Businesses:All businesses", footer: <StatusFooter /> },
  "chat-drafts-list": { crumbs: ["Platform", "Businesses", "Signups"], body: DraftAdminList, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  ...Object.fromEntries([["", undefined], ["-delete", "delete"], ["-sent", "sent"]].map(([k, v]) => [`chat-drafts-continue${k}`,
    { crumbs: ["Platform", "Businesses", "Signups", "Example Pipe Pros"], body: () => <DraftAdminContinue variant={v} />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> }])),
  "assistant-built": { crumbs: ["Platform", "Help assistant"], body: AssistantBuilt, nav: menuToday, current: "Help assistant", footer: <StatusFooter /> },
  "livechat-built": { crumbs: ["Platform", "Help assistant", "Live chat"], body: LiveChatBuilt, nav: menuToday, current: "Help assistant", footer: <StatusFooter /> },
  "supportpage-built": { crumbs: ["Platform", "Support"], body: SupportPageBuilt, nav: menuToday, current: "Support", footer: <StatusFooter /> },
  "signups-built": { crumbs: ["Platform", "Businesses", "Signups"], body: SignupsBuilt, nav: menuSignups, current: "Businesses:Signups", footer: <StatusFooter /> },
  "businesses-built": { crumbs: ["Platform", "Businesses", "All businesses"], body: BusinessesBuilt, nav: menuSignups, current: "Businesses:All businesses", footer: <StatusFooter /> },
  "industries-built": { crumbs: ["Platform", "Industries"], body: IndustriesBuilt, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "modules-built": { crumbs: ["Platform", "Industries", "Modules & features"], body: ModulesKit, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "modules-v2": { crumbs: ["Platform", "Industries", "Modules & features"], body: KitModulesPage, nav: menuToday, current: "Industries", footer: <StatusFooter /> },
  "create-team-built": { crumbs: ["Platform", "Businesses", "Example Salon"], body: TeamStepBuilt, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "create-team": { crumbs: ["Platform", "Businesses", "Create a business"], body: KitTeamStep, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "business-live-edit": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: KitLiveEdit, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "business-profile-live": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: () => <KitBusinessProfile live />, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "business-profile": { crumbs: ["Platform", "Businesses", "Example Pipe Pros"], body: KitBusinessProfile, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  // the built page with fake server answers, for screenshots (BuiltBusinessPage.jsx)
  ...Object.fromEntries(["overview", "calls", "automations", "activity", "locations", "receptionist", "phone", "people", "configuration", "billing"].map((t) => [`bizb-${t}`,
    { crumbs: ["Platform", "Businesses", "Example Salon"], body: builtBusinessPage(t), nav: menuToday, current: "Businesses", footer: <StatusFooter /> }])),
  "bizb-people-readonly": { crumbs: ["Platform", "Businesses", "Example Salon"], body: builtBusinessPage("people", true), nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "bizb-activity-readonly": { crumbs: ["Platform", "Businesses", "Example Salon"], body: builtBusinessPage("activity", true), nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "businesses-kit": { crumbs: ["Platform", "Businesses"], body: KitBusinesses, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  "overview-kit": { crumbs: ["Platform", "Overview"], body: () => <KitOverview Spaces={Industries} />, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  overview: { crumbs: ["Platform", "Overview"], body: Overview, nav: menuToday, current: "Overview", footer: <StatusFooter /> },
  businesses: { crumbs: ["Platform", "Businesses"], body: Businesses, nav: menuToday, current: "Businesses", footer: <StatusFooter /> },
  settings: { crumbs: ["Platform", "Settings"], body: Settings, nav: menuToday, current: "Settings", footer: <StatusFooter /> },
};

export default function MockupsPage() {
  const key = window.location.pathname.split("/")[3] || "overview";
  if (key.startsWith("app-")) return <AppRoute routeKey={key} />;
  if (key.startsWith("mod-")) return <ModernRoute routeKey={key} />;
  if (key === "sua-notes") return <AppNotes />;
  if (SIGNUP[key]) { const Screen = SIGNUP[key]; return <Screen />; }
  if (CALLS_FULL[key]) { const Screen = CALLS_FULL[key]; return <Screen />; }   // Calls, with everything that should be there
  if (MESSAGES_FULL[key]) { const Screen = MESSAGES_FULL[key]; return <Screen />; }   // Messages, in the Calls layout
  if (TASKS_FULL[key]) { const Screen = TASKS_FULL[key]; return <Screen />; }   // Tasks, in the same layout
  if (CALENDAR_FULL[key]) { const Screen = CALENDAR_FULL[key]; return <Screen />; }   // the Calendar in three industries
  if (SIVA_FULL[key]) { const Screen = SIVA_FULL[key]; return <Screen />; }   // the receptionist: Overview, Voice, Call rules, Knowledge base, Versions
  if (SIVA_LOOKS[key]) { const Screen = SIVA_LOOKS[key]; return <Screen />; }   // its Overview in three looks
  if (SIVA_FLOW[key]) { const Screen = SIVA_FLOW[key]; return <Screen />; }   // its Overview built from the kit's animated pieces
  if (SIVA_PAGES[key]) { const Screen = SIVA_PAGES[key]; return <Screen />; }   // its Overview as a kit dashboard and as a kit profile
  if (SIVA_STUDIO[key]) { const Screen = SIVA_STUDIO[key]; return <Screen />; }   // the page as a place to work: voice cards, greeting, tone and a live call
  if (SIVA_SIMPLE[key]) { const Screen = SIVA_SIMPLE[key]; return <Screen />; }   // the page as one simple kit form
  if (SIVA_PAGE[key]) { const Screen = SIVA_PAGE[key]; return <Screen />; }   // the page built like the approved CRM pages
  if (SIVA_TABS[key]) { const Screen = SIVA_TABS[key]; return <Screen />; }   // its call rules, knowledge base and versions
  if (CLIENTS_FULL[key]) { const Screen = CLIENTS_FULL[key]; return <Screen />; }   // Clients, Leads and one person
  if (CRM_COMMON[key]) { const Screen = CRM_COMMON[key]; return <Screen />; }   // the CRM common base
  if (CRM_BASE[key]) { const Screen = CRM_BASE[key]; return <Screen />; }   // the CRM base: its own shell
  if (key === "payment-stop") return <PaymentStopPreview />;   // the CRM's own frame, not the admin shell
  if (key === "renew-built") return <RenewPlanPreview />;   // the built Renew plan page, in the CRM's own frame
  if (key === "paynow-built") return <PayNowPreview />;   // Pay now for an open bill, with the stand in billing API
  const p = PAGES[key] ?? PAGES.overview;
  const Body = p.body;
  // a CRM page (the business's own app): the CRM's frame, sidebar and look, not the admin dashboard's
  if (p.crm) return <CrmFrame current={p.crm}><Body /></CrmFrame>;
  return (
    <div className="owner-app">
      <AppShell nav={p.nav(p.current)} current={p.current} brand={<Brand withAction={p.action} />} footer={p.footer} header={<TopBar crumbs={p.crumbs} />}>
        <div data-block="app-shell" className="zv tw:mx-auto tw:max-w-[1240px]"><Body /></div>
      </AppShell>
    </div>
  );
}
