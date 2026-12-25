import { SidebarBrand } from "./navigation/SidebarBrand";
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import { AppearanceSaveNotice } from "./AppearanceSaveNotice";
import { ErrorBoundary, Icon, loadBusinessFonts } from "./BusinessUI";
import { DockToggle } from "./navigation/DockToggle";
import "./OwnerDashboard.css";
import CreateBusinessWizard, { callOwnerFunction } from "./CreateBusinessWizard";
import OwnerOverview from "./OwnerOverview";
import BusinessDetails from "./BusinessDetails";
import { DEFAULT_TAB, detailTabOf, movedTabPath } from "./business/tabs";
import { setupPath, wizardStepFromPath } from "./wizardProgress";
import { SECTION_GROUPS, crumbsOf, sectionLinks, sectionOf, subNavOf, visibleSections } from "./navigation/adminSections";
import { SectionLinks } from "./navigation/SectionLinks";
import AuditLogs from "./AuditLogs";
import IndustriesPage from "./admin/industries/IndustriesPage";
import UsersAccess from "./UsersAccess";
import Onboarding from "./settings/panels/Onboarding";
import SupportPage from "./admin/supportChat/SupportPage";
import ChatWaitingToast from "./admin/supportChat/ChatWaitingToast";
import PlansOffersPage from "./admin/plansKit/PlansOffersPage.jsx";
import OperationsPage from "./admin/opsKit/OperationsPage.jsx";
import { opsLegacyTarget } from "./admin/opsKit/opsWords.js";
import SettingsPage from "./SettingsPage";
import AiPhonePage from "./admin/aiphone/AiPhonePage";
import { legacyTarget } from "./admin/aiPhone.js";
import MessagingPage from "./admin/MessagingPage";
import ProvidersPage from "./admin/ProvidersPage";
import ModulesKit from "./admin/industries/ModulesKit";
import VerificationDesk from "./admin/VerificationDesk.jsx";
import SignupsPage from "./admin/signups/SignupsPage.jsx";
import { signupLegacyTarget, signupTabOf } from "./admin/signups/signupsList.js";
import { useSignupsWaiting } from "./admin/signups/signupsApi.js";
import HelpAssistantPage from "./admin/helpAssistant/HelpAssistantPage.jsx";
import { supportChatRedirect, chatPath, openChatOf } from "./admin/helpAssistant/helpAssistantNav.js";
import SecurityAbuse from "./SecurityAbuse";
import AdminAlertsBell from "./AdminAlertsBell";
import { mayAcknowledgeAlerts } from "./admin/honestNumbers.js";
import { supabase } from "./supabase";
import { applyProfileZone, setScreenZone, setViewerZone, viewerRevision } from "./lib/time";
import { useZones } from "./lib/useZones";
import BusinessesPage, { useBusinessList } from "./BusinessesPage";
import { STAGE_OPTIONS } from "./businessList";
import { navigate, segments, usePath } from "./router";
import { maintenanceText, usePlatformInfo } from "./platformInfo";
import { ACCESS, hasPermission, useAdminAccess } from "./adminPermissions";
import { friendlyError } from "./admin/adminOps";
// Phone navigation (under 768 wide, approved 25 Nov 2026): bottom bar, side panel, sheets (navigation/PhoneNav.jsx).
import { adminTabs, selectedTab } from "./navigation/phoneTabs";
import { adminStripFor, createTabMemory, signalCount } from "./navigation/phoneHelpers";
import { useKeyboardOpen, usePhoneLayout, usePhoneRoot, usePullToRefresh, useRootFlag, useScrolledPast } from "./navigation/usePhoneLayout";
import { BottomBar, LiveStrip, PanelAccount, PhoneBottom, PhoneTopBar, PullIndicator, SidePanel, Skeleton, TabStack, Toast, scrollToTop, sendWaitingChanges, usePendingStore, useTabScroll, useToast } from "./navigation/PhoneNav";
import { useSheetEnhancer } from "./navigation/BottomSheet";
import { PhoneUi } from "./navigation/phoneContext";
import { BusinessSheet, useAdminSignals } from "./navigation/AdminPhone";
import { AdminPopups } from "./ui/popupContext.js";
import { adminRoleLabel, isPlatformOwner } from "./lib/platformOwner.js";
import ApprovalPopup from "./admin/ApprovalPopup";

loadBusinessFonts();

// The admin sidebar. `label` is the page's key (addresses and links use it); `title`, when set, is how it is shown
// (sentence case, docs/ZELLA_PRODUCT_VOICE.md). Each page lists the permission it needs (the same one the server checks for its data), so an
// admin with a restricted role only sees pages they can use. Items with `tabs` take a tab in the address (<path>/<tab>).
const NAVIGATION = [
  { label: "Overview", icon: "space_dashboard", path: "/", group: null, perm: "businesses.view" },
  { label: "Businesses", icon: "storefront", path: "/businesses", group: "Businesses", perm: "businesses.view" },
  // Signups, part of Businesses (owner, 21 Dec 2026, D-348): /signups, /signups/<id> and /signups/<id>/<tab> for one
  // signup with the business page's look (admin/signups/SignupsPage.jsx)
  { label: "Signups", icon: "how_to_reg", path: "/signups", group: "Businesses", perm: "businesses.view" },
  { label: "Verification", icon: "verified_user", path: "/verification", group: "Businesses", perm: "businesses.manage" },
  { label: "Industry configuration", icon: "category", path: "/industries", group: "Configuration", perm: "businesses.view" },
  { label: "Modules & features", icon: "widgets", path: "/modules", group: "Configuration", perm: "businesses.view" },
  { label: "Plans & subscriptions", icon: "credit_card", path: "/plans", title: "Plans", group: "Configuration", perm: "billing.view" },
  { label: "Offers & promotions", icon: "sell", path: "/offers", title: "Offers", group: "Configuration", perm: "billing.view" },
  // AI and phone (owner decision AP1): one area for AI receptionists, Voice and numbers and the AI and switch panels.
  // /ai-phone/<view>, and /ai-phone/numbers/<id> or /ai-phone/calls/<id> for one item; /agents and /voice/* redirect.
  { label: "AI and phone", icon: "smart_toy", path: "/ai-phone", tabs: true, group: "AI & communications", perm: "businesses.view" },
  { label: "Messaging", icon: "forum", path: "/messaging", tabs: true, group: "AI & communications", perm: "businesses.view" },
  // Providers (owner, 14 Dec 2026: its own sidebar item, not under Settings): /providers and /providers/<service>
  { label: "Providers", icon: "hub", path: "/providers", tabs: true, group: "AI & communications", perm: "businesses.view" },
  // Operations (owner, 20 Dec 2026): one page with four tabs, /operations[/go-live|automations[/<view>]|integrations].
  // Automations and Integrations stay as names so links to them land on their tab; /automations/* and /integrations
  // redirect (opsLegacyTarget).
  { label: "Platform operations", icon: "monitor_heart", path: "/operations", group: "Operations", perm: "businesses.view" },
  { label: "Automations", icon: "bolt", path: "/operations/automations", group: "Operations", perm: "businesses.view" },
  { label: "Integrations", icon: "hub", path: "/operations/integrations", group: "Operations", perm: "businesses.view" },
  { label: "Support", icon: "support_agent", path: "/support", group: "Operations", perm: "support.manage" },
  // its own page right below Support (owner, 21 Dec 2026; D-349): Live chat, the assistant's knowledge, behavior and
  // tests (D-346, ARCHITECTURE §10.22.12). /help-assistant/<tab>, and /help-assistant/chat/<chat id> for one chat.
  { label: "Help assistant", icon: "smart_toy", path: "/help-assistant", group: "Operations", perm: "support.manage" },
  { label: "Security & abuse", icon: "gpp_maybe", path: "/security-abuse", group: "Operations", perm: "security.view" },
  { label: "Users & access", icon: "group", path: "/users", group: "Administration", perm: "security.view" },
  { label: "Audit logs", icon: "history", path: "/audit-logs", group: "Administration", perm: "audit.view" },
  { label: "Settings", icon: "settings", path: "/settings", group: "Administration", perm: null },
];
// The sidebar shows these pages in ten sections (navigation/adminSections.js); a page's other section pages are linked
// at its top (SectionLinks).
const navItem = (label) => NAVIGATION.find((n) => n.label === label);

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Which page, business and setup wizard the address shows.
//   /businesses/new             new business wizard
//   /businesses/<id>            business details
//   /businesses/<id>/setup      setup wizard for that business
//   /businesses/<id>/setup/<step>  the same, opened at that step (wizardProgress.js WIZARD_STEPS)
//   /settings/<section>         a Settings category
// Anything else unknown shows "Page not found".
function readRoute(path) {
  const [first = "", second, third, fourth, fifth] = segments(path);
  const item = NAVIGATION.find((n) => n.path && n.path === `/${first}`);
  if (!item) return { activePage: null, wizard: null, detailId: null, section: null, sub: null };
  const route = { activePage: item.label, wizard: null, detailId: null, section: null, sub: null };
  if (item.label === "Businesses" && second) {
    if (second === "new" && !third) route.wizard = { businessId: null };
    else if (UUID_RE.test(second) && third !== "setup") {
      // /businesses/<id>/<tab> (business/tabs.js); an unknown tab shows Overview (BIZ-30)
      route.detailId = second;
      route.detailTab = detailTabOf(third);   // an old tab address (support) opens the tab that has it now
      // /businesses/<id>/locations/<locationId>[/close]: one location, or its close flow (business/LocationsTab.jsx)
      if (third === "locations" && UUID_RE.test(fourth ?? "")) { route.detailSub = fourth; route.detailSubAction = fifth === "close" ? "close" : null; }
    }
    else if (UUID_RE.test(second) && third === "setup") route.wizard = { businessId: second, step: wizardStepFromPath(fourth) };
    else route.activePage = null;
  } else if (item.label === "Settings" && second) {
    route.section = second;
    route.sub = third ?? null;
  } else if (item.label === "Industry configuration" && second && !fourth) {
    // /industries/<slug> and /industries/<slug>/<tab> (admin/industries/industries.js); an unknown tab opens Overview
    route.sub = second;
    route.itemId = third ?? null;
  } else if (item.label === "Signups" && second && UUID_RE.test(second) && !fourth) {
    route.itemId = second;
    route.sub = third ? signupTabOf(third) : null;
  } else if (item.label === "Help assistant" && second && (!third || (second === "chat" && UUID_RE.test(third))) && !fourth) {
    route.sub = second;
    route.itemId = third ?? null;
  } else if (item.label === "AI and phone" && second && (!third || UUID_RE.test(third)) && !fourth) {
    route.sub = second;
    route.itemId = third ?? null;
  } else if (item.label === "Platform operations" && second && !fourth && (!third || second === "automations")) {
    route.sub = second;   // the tab; OperationsPage reads the tab and the Automations view from the address
  } else if (item.tabs && second && !third) {
    route.sub = second;
  } else if (second) {
    route.activePage = null;
  }
  return route;
}

const loadAdminAccess = () => callOwnerFunction("me_admin");
const pathFor = (label) => NAVIGATION.find((n) => n.label === label)?.path ?? "/";

export default function OwnerDashboard({ onSignOut }) {
  useZones();   // times on screen follow the profile's zone once it loads (AA23)
  const path = usePath();
  // Permissions first: nothing below loads or shows protected data before they have (see the note further down).
  const { access, retry: retryAccess } = useAdminAccess(loadAdminAccess, supabase.auth);
  const me = access.me;
  const authorized = access.state === ACCESS.AUTHORIZED;
  const notice = maintenanceText(usePlatformInfo());
  const { activePage, wizard, detailId, detailTab, detailSub, detailSubAction, section, sub, itemId } = readRoute(path);
  // a signup just approved (Businesses, Signups): /businesses?approved=<business id> says so above the list (D-348)
  const approvedSignup = activePage === "Businesses" ? (UUID_RE.test(new URLSearchParams(window.location.search).get("approved") ?? "") ? new URLSearchParams(window.location.search).get("approved") : null) : null;
  // the old AI receptionists and Voice and numbers addresses open the AI and phone view that has them now (AP1)
  useEffect(() => { const to = legacyTarget(path) ?? movedTabPath(path); if (to) navigate(to + window.location.search, { replace: true, force: true }); }, [path]);
  // the rejected Drafts design's address (/signups/draft-<id>) opens that signup's Signup tab
  useEffect(() => { const to = signupLegacyTarget(path); if (to) navigate(to, { replace: true, force: true }); }, [path]);
  // the old Automations and Integrations pages, and /operations?view=go-live, open their tab of Operations
  useEffect(() => { const to = opsLegacyTarget(path, window.location.search); if (to) navigate(to, { replace: true, force: true }); }, [path]);
  // Live chat moved from Support to the Help assistant page (D-349): old Support chat addresses open it there
  useEffect(() => { const to = supportChatRedirect(path, window.location.search); if (to) navigate(to, { replace: true, force: true }); }, [path]);
  const setActivePage = (label) => navigate(pathFor(label));
  const setDetailId = (id) => navigate(id ? `/businesses/${id}` : "/businesses");
  const setWizard = (next) => navigate(next
    ? next.businessId ? setupPath(next.businessId, next.step) : "/businesses/new"
    : detailId ? `/businesses/${detailId}` : pathFor(activePage ?? "Businesses"));
  const [search, setSearch] = useState("");
  const [signupCrumb, setSignupCrumb] = useState(null);   // one open signup's name, for the breadcrumb
  // The Businesses list (BusinessesPage.jsx): its state lives here so it survives going to another page and back.
  const businessList = useBusinessList({
    active: activePage === "Businesses" && !wizard && !detailId && hasPermission(access, "businesses.view"),
    authorized, search,
  });

  // The setup wizard's industry list. dashboard_data keeps its shape for this (and for Offers), on old and new servers.
  const [industries, setIndustries] = useState([]);
  const [industryError, setIndustryError] = useState("");
  const [loadingIndustries, setLoadingIndustries] = useState(false);
  const [industriesLoaded, setIndustriesLoaded] = useState(false);
  const industryEpoch = useRef(0);
  const industryRequest = useRef(0);
  const loadIndustries = useCallback(async () => {
    const epoch = industryEpoch.current;
    const request = ++industryRequest.current;
    setLoadingIndustries(true);
    try {
      const data = await callOwnerFunction("dashboard_data");
      if (epoch !== industryEpoch.current || request !== industryRequest.current) return;
      // an answer without an industry list can't be read: never treat it as "no industries" (an empty list is real)
      if (!Array.isArray(data?.industries)) throw new Error("The industry list didn't load.");
      setIndustries(data.industries);
      setIndustryError("");
      setIndustriesLoaded(true);
    } catch (error) {
      if (epoch !== industryEpoch.current || request !== industryRequest.current) return;
      console.error("Industry list loading failed:", error);
      setIndustryError(friendlyError(error) || "Industries didn't load.");
    } finally {
      if (epoch === industryEpoch.current && request === industryRequest.current) setLoadingIndustries(false);
    }
  }, []);

  // The admin has no business clock: its times are the person's own zone (their profile's, else the device's),
  // labelled (owner decision AA23).
  useEffect(() => {
    if (!authorized) return undefined;
    let live = true;
    // an earlier account's zone (module state survives signing out) is dropped: the device's until this profile loads,
    // and a zone saved while the request is out is newer than its answer (display only, nothing stored changes)
    setScreenZone(null);
    setViewerZone(null);
    const asked = viewerRevision();
    supabase.rpc("zella_my_profile").then(({ data }) => { if (live && data) applyProfileZone(asked, data.display_timezone); });
    return () => { live = false; };
  }, [authorized]);

  // Signed out, switching account or re-checking access: drop what was loaded for the earlier session.
  useEffect(() => {
    if (authorized) return;
    industryEpoch.current++;
    setIndustries([]); setIndustryError(""); setIndustriesLoaded(false); setLoadingIndustries(false);
  }, [authorized]);

  // The setup wizard needs the industry list even when opened from Overview. Load once per opening: a successful load
  // with no industries must not trigger another request.
  useEffect(() => {
    if (wizard && hasPermission(access, "businesses.manage") && !industriesLoaded && !loadingIndustries && !industryError) {
      loadIndustries();
    }
  }, [wizard, access, industriesLoaded, loadingIndustries, industryError, loadIndustries]);

  const isBusinesses = activePage === "Businesses";

  function goTo(page) {
    navigate(pathFor(page));
  }

  // Who is signed in: their role and permissions decide which pages the sidebar offers. The server checks the same
  // permission for every action, so hiding a page is a convenience, never the protection. Until the permissions have
  // loaded, or if loading them fails, nothing protected is shown (adminPermissions.js).
  const [email, setEmail] = useState("");
  useEffect(() => {
    let live = true;
    supabase.auth.getUser().then(({ data }) => live && setEmail(data?.user?.email ?? ""));
    return () => { live = false; };
  }, [me]);
  const can = (perm) => hasPermission(access, perm);
  const allowed = (item) => Boolean(item) && can(item.perm);
  // a section is current when the open page is one of its pages
  const isCurrent = (section) => section.pages.includes(activePage);
  // A direct link to a page this role can't use says so, instead of drawing a page whose every action would fail.
  const currentItem = NAVIGATION.find((n) => n.label === activePage);
  const blocked = authorized && ((wizard && !can("businesses.manage")) || (!wizard && detailId && !can("businesses.view"))
    || (!wizard && currentItem && !allowed(currentItem)));

  // ⌘K / Ctrl+K jumps to the business search, as the hint in the search box says.
  const searchBox = useRef(null);
  useEffect(() => {
    const onKey = (e) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") { e.preventDefault(); searchBox.current?.focus(); }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  // Phone-width menu: the sidebar opens as a drawer and closes as soon as the address changes.
  const [navOpenAt, setNavOpenAt] = useState(null);
  const navOpen = navOpenAt === path;
  useEffect(() => {
    if (!navOpen) return undefined;
    const onKey = (e) => { if (e.key === "Escape") setNavOpenAt(null); };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [navOpen]);

  // Where the Overview's numbers lead (each only when this admin may open that page): the Businesses list with the
  // matching filter, or the page that lists them.
  const openList = (filters) => { businessList.clearFilters(); if (filters) businessList.setFilters(filters); setSearch(""); goTo("Businesses"); };
  // The same links opened in a new tab (or typed): /businesses?industry=<id> (an id only) or ?stage=<stage> (a known
  // stage) applies that filter once, then the address goes back to /businesses so a refresh or a later visit isn't
  // stuck on the filter.
  const { clearFilters: clearListFilters, setFilters: setListFilters } = businessList;
  useEffect(() => {
    if (path !== "/businesses") return;
    const params = new URLSearchParams(window.location.search);
    const industry = params.get("industry");
    if (industry && /^[0-9a-f-]{36}$/i.test(industry)) {
      clearListFilters(); setListFilters({ industryId: industry }); setSearch("");
      navigate("/businesses", { replace: true, force: true });
      return;
    }
    const stage = params.get("stage");
    if (!stage || !STAGE_OPTIONS.some(([value]) => value === stage)) return;
    clearListFilters(); setListFilters({ stage }); setSearch("");
    navigate("/businesses", { replace: true, force: true });
  }, [path, clearListFilters, setListFilters]);
  const [supportReset, setSupportReset] = useState(0);
  const [ticketToStart, setTicketToStart] = useState(null);   // Live chat's "Create ticket from this chat" opens Support
  const [ticketToOpen, setTicketToOpen] = useState(null);   // Operations, Integrations: a business's integration request opens its ticket in Support (D-387)
  // the chat Live chat opens comes from the address only: the waiting toast goes to /help-assistant/chat[/<id>] (#931)
  const chatFromRoute = activePage === "Help assistant" ? openChatOf(sub, itemId) : null;
  const helpAssistantProps = {
    sub: activePage === "Help assistant" ? sub ?? undefined : undefined,
    onTab: (key) => navigate(`/help-assistant/${key}`, { replace: true, force: true }),   // the page already asked about unsaved words
    openChat: chatFromRoute,
    onOpenBusiness: setDetailId,
    onOpenSignup: (id) => navigate(`/signups/${id}`),
    onCreateTicket: (t) => { setTicketToStart({ ...t, key: Date.now() }); goTo("Support"); },
  };
  const openTicket = allowed(navItem("Support")) ? (id) => { setTicketToStart(null); setTicketToOpen({ id }); goTo("Support"); } : null;
  const overviewLink = (label, href = pathFor(label), onClick = () => navigate(href)) =>
    allowed(navItem(label)) ? { href, onClick } : null;
  const overviewLinks = {
    businesses: overviewLink("Businesses", pathFor("Businesses"), () => openList(null)),
    drafts: overviewLink("Businesses", "/businesses?stage=draft", () => openList({ stage: "draft" })),
    receptionists: overviewLink("AI and phone", "/ai-phone/receptionists"),
    calls: overviewLink("AI and phone", "/ai-phone/calls"),
    support: overviewLink("Support", pathFor("Support"), () => {
      setSupportReset((value) => value + 1);
      goTo("Support");
    }),
  };

  // The admin sections in the sidebar's groups; the same list fills the phone's side panel. Each opens the first page of
  // its section the admin may use.
  const sections = visibleSections((page) => allowed(navItem(page)));
  // how many signups wait for review: the badge on Businesses, Signups (read again on each page change)
  const signupsWaiting = useSignupsWaiting(authorized && access.state === ACCESS.AUTHORIZED && can("businesses.view"), path);
  const navList = (onPick) => (
    <nav className="owner-nav" aria-label="Admin pages">
      {SECTION_GROUPS.map((group) => {
        const items = sections.filter((section) => section.group === group);
        if (!items.length) return null;
        return (
          <div key={group ?? "top"} className="owner-nav-group">
            {group && <div className="owner-nav-label">{group}</div>}
            {items.map((section) => (
              // a real link (its address opens in a new tab with Ctrl or Cmd, or the middle button); a plain click stays in
              // the app, which also closes the phone's side panel
              <a
                key={section.key}
                href={pathFor(section.entry)}
                className={`owner-nav-item ${isCurrent(section) ? "active" : ""}`}
                onClick={(event) => {
                  if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
                  event.preventDefault();
                  onPick(section.entry);
                }}
                title={section.key}
                aria-current={isCurrent(section) ? "page" : undefined}
              >
                <span className="owner-nav-icon"><Icon name={section.icon} /></span>
                <span>{section.key}</span>
              </a>
            )).flatMap((link, i) => {
              // Businesses' pages as sub items under it (owner, 21 Dec 2026, D-348): All businesses, Signups (with how many
              // are waiting for review) and Verification; only the ones this admin may open
              const section = items[i];
              const subs = subNavOf(section).filter((x) => section.open.includes(x.page));
              if (subs.length < 2) return [link];
              return [link, (
                <div key={`${section.key}:sub`} className="owner-nav-sub" role="group" aria-label={`${section.key} pages`}>
                  {subs.map((x) => {
                    const here = x.page === activePage || (x.page === "Businesses" && Boolean(detailId));
                    const n = x.page === "Signups" ? signupsWaiting : 0;
                    // its own name, so the icon alone in the narrow rail is still named (PR 935, 5006907828)
                    const subLabel = n > 0 ? `${x.label}, ${n} waiting for review` : x.label;
                    return (
                      <a key={x.page} href={pathFor(x.page)} className={`owner-nav-subitem ${here ? "active" : ""}`} aria-current={here ? "page" : undefined}
                        aria-label={subLabel} title={x.label}
                        onClick={(event) => {
                          if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
                          event.preventDefault();
                          onPick(x.page);
                        }}>
                        <span className="owner-nav-subicon" aria-hidden="true"><Icon name={x.icon} /></span>
                        <span className="owner-nav-subtext">{x.label}</span>
                        {n > 0 ? <span className="owner-nav-count" aria-hidden="true">{n}</span> : null}
                      </a>
                    );
                  })}
                </div>
              )];
            })}
          </div>
        );
      })}
    </nav>
  );
  // The other pages of the open page's section, as links at its top (list pages only, not a business or the wizard).
  const pageLinks = authorized && access.state === ACCESS.AUTHORIZED && !blocked && !wizard && !detailId && activePage
    ? sectionLinks(activePage, (page) => allowed(navItem(page))) : [];

  // ---------- Phone navigation (under 768 wide; P1 to P29, approved 25 Nov 2026) ----------
  // The admin gets the full version too. From 600 to 767 the phone layout replaces the icon rail (owner decision 7);
  // 768 and wider never reach any of this.
  const phone = usePhoneLayout();
  usePhoneRoot(phone, "admin");
  useKeyboardOpen(phone);
  useSheetEnhancer(phone);
  const toaster = useToast("admin");
  const pendingStore = usePendingStore("admin");   // quick changes waiting for their Undo window, kept across pages
  // signing out sends the changes still waiting first (on purpose: nothing chosen is lost by signing out)
  const signOut = async () => { await sendWaitingChanges(pendingStore); return onSignOut(); };
  const [tabMemory] = useState(createTabMemory);
  const [searchOpen, setSearchOpen] = useState(false);
  const [bizSheet, setBizSheet] = useState(null);
  const tabs = phone && authorized ? adminTabs(NAVIGATION, can) : [];
  const phoneTabbed = phone && authorized && !blocked && !wizard && !detailId && tabs.some((t) => t.key === activePage);
  const tabKey = phoneTabbed ? activePage : `page:${path}`;
  const panelOpen = phone && navOpen;
  useTabScroll(phone, tabKey, tabMemory, phoneTabbed);
  const signals = useAdminSignals({ enabled: phone && authorized, can });
  // only with businesses.view (platform incidents are part of it); a failed read says so, never looks calm
  const strip = phone && authorized && can("businesses.view") && activePage !== "Platform operations" ? adminStripFor(signals.incidents) : null;
  const action = phoneTabbed && ["Overview", "Businesses"].includes(activePage) && can("businesses.manage")
    ? { label: "Create business", icon: "add", onClick: () => setWizard({ businessId: null }) } : null;
  useRootFlag("pn-has-action", Boolean(action));
  useRootFlag("pn-has-strip", Boolean(strip));
  const scrolled = useScrolledPast(phone);
  // P17: pull to refresh on Overview, Businesses and Support; each page reads again with its own Refresh
  const pullable = phoneTabbed && ["Overview", "Businesses", "Support"].includes(activePage);
  // each page hands over its own refresh (a promise), so the indicator stays until the read has finished
  const pageRefresh = useRef({});
  const overviewRefresh = useCallback((fn) => { pageRefresh.current.Overview = fn; }, []);
  const supportRefresh = useCallback((fn) => { pageRefresh.current.Support = fn; }, []);
  const pull = usePullToRefresh({ enabled: pullable, onRefresh: () => {
    if (activePage === "Businesses") return businessList.reload({ fresh: true });
    return pageRefresh.current[activePage]?.();
  } });
  const selectTab = (key) => {
    if (key === activePage && phoneTabbed) { scrollToTop(); return; }
    goTo(key);
  };
  const countOf = (key) => (key === "Support" ? signalCount(signals.tickets) : key === "Platform operations" ? signalCount(signals.alerts) : { count: 0, state: "ok" });
  const countFor = (key) => countOf(key).count;
  const nounFor = (key) => (key === "Support" ? "open" : countFor(key) === 1 ? "open alert" : "open alerts");
  // Business onboarding, below the Businesses list on a phone and on a computer alike (it moved there from Settings)
  const onboardingAfter = <div className="tw:mt-6"><Onboarding me={me} openSetup={(id) => setWizard({ businessId: id })} openBusiness={(id) => navigate(`/businesses/${id}`)} /></div>;
  const tabView = (label) => (
    label === "Overview" ? (
      <OwnerOverview showNumbers={can("analytics.view")}
        onCreateBusiness={can("businesses.manage") ? () => setWizard({ businessId: null }) : null}
        onOpenBusiness={setDetailId}
        onContinueSetup={can("businesses.manage") ? (id) => setWizard({ businessId: id }) : null}
        onOpenIndustry={allowed(navItem("Businesses")) ? (id) => openList({ industryId: id }) : null}
        onNavigate={setActivePage}
        links={overviewLinks}
        refreshRef={overviewRefresh}
      />
    ) : label === "Businesses" ? (
      <BusinessesPage
        state={businessList}
        search={search}
        onSearch={setSearch}
        canManage={can("businesses.manage")}
        onCreate={() => setWizard({ businessId: null })}
        onOpen={(id) => setBizSheet(id)}
        onSetup={(id) => setWizard({ businessId: id })}
        after={onboardingAfter}
        approvedId={approvedSignup}
        onOpenSignups={allowed(navItem("Signups")) ? () => goTo("Signups") : null}
      />
    ) : label === "Support" ? <SupportPage onOpenBusiness={setDetailId} myEmail={email} statusReset={supportReset} refreshRef={supportRefresh} startTicket={ticketToStart} openTicket={ticketToOpen} onTicketTaken={() => setTicketToOpen(null)} />
      : label === "Platform operations" ? <OperationsPage me={me} onNavigate={goTo} onOpenBusiness={setDetailId} onOpenTicket={openTicket} />
        : label === "Verification" ? <VerificationDesk onOpenBusiness={setDetailId} />
        : label === "Signups" ? <SignupsPage itemId={itemId} tab={sub} onOpenBusiness={setDetailId} onCrumb={setSignupCrumb} />
          : label === "Help assistant" ? <HelpAssistantPage {...helpAssistantProps} />
          : label === "Audit logs" ? <AuditLogs onOpenBusiness={setDetailId} /> : null
  );
  const sheetRow = bizSheet ? businessList.list?.rows?.find((r) => r.id === bizSheet) : null;

  return (
    <PhoneUi.Provider value={{ phone, toast: toaster.show, pending: pendingStore }}>
    <AdminPopups.Provider value>
    <div className="owner-app" data-pn-action={action ? "" : undefined} data-pn-pull={pullable ? "" : undefined}>
      {!phone && navOpen && <button type="button" className="zella-nav-backdrop" aria-label="Close menu" onClick={() => setNavOpenAt(null)} />}
      {/* The column carries the sidebar's background and border down the whole page; only the nav inside is sticky. */}
      {!phone && <div className="owner-sidebar-col">
      <aside id="owner-sidebar" className={`owner-sidebar ${navOpen ? "open" : ""}`} aria-label="Main navigation">
        <SidebarBrand caption="Platform control" toggle={<DockToggle />} />

        <div className="owner-workspace">
          <div className="owner-workspace-icon">Z</div>
          <div className="owner-workspace-copy">
            <strong>Zella Voice Platform</strong>
            <span>{adminRoleLabel(me) ?? (access.state === ACCESS.LOADING ? "Loading role…" : "Role not loaded")}</span>
          </div>
        </div>

        {navList(goTo)}

        {can("businesses.view") && <button type="button" className="owner-sidebar-bottom op-status-link" onClick={() => goTo("Platform operations")}
          aria-label="Platform status: view system health" title="Platform status">
          <div className="owner-status-dot" />
          <div>
            <strong>Platform status</strong>
            <span>View system health</span>
          </div>
        </button>}
      </aside>
      </div>}

      {phone && (
        <SidePanel open={panelOpen} onClose={() => setNavOpenAt(null)} head={<SidebarBrand caption="Platform control" />}>
          <div className="pn-card-btn" role="group" aria-label="Platform">
            <span className="owner-workspace-icon" aria-hidden="true">Z</span>
            <span><strong>Zella Voice Platform</strong><small>{adminRoleLabel(me) ?? (access.state === ACCESS.LOADING ? "Loading role…" : "Role not loaded")}</small></span>
          </div>
          {authorized && navList((label) => { setNavOpenAt(null); goTo(label); })}
          {can("businesses.view") && <button type="button" className="owner-sidebar-bottom op-status-link" onClick={() => { setNavOpenAt(null); goTo("Platform operations"); }}
            aria-label="Platform status: view system health">
            <div className="owner-status-dot" />
            <div><strong>Platform status</strong><span>View system health</span></div>
          </button>}
          <PanelAccount name={email || "Platform admin"} detail={adminRoleLabel(me)} initials={(email || "A").slice(0, 1).toUpperCase()}
            rows={[
              { label: "My profile", icon: "person", onClick: () => { setNavOpenAt(null); navigate("/settings/account"); } },
              { label: "Password and security", icon: "lock", onClick: () => { setNavOpenAt(null); navigate("/settings/account"); } },
              { label: "Appearance and theme", icon: "palette", onClick: () => { setNavOpenAt(null); navigate("/settings/account"); } },
              { label: "Sign out", icon: "logout", onClick: () => { setNavOpenAt(null); signOut(); } },
            ]} />
        </SidePanel>
      )}

      <main className="owner-main" inert={panelOpen ? true : undefined}>
        {phone && (
          <PhoneTopBar searchOpen={searchOpen}
            actions={<>
              {can("businesses.view") && (
                <button type="button" className="pn-iconbtn" aria-label="Search businesses" aria-expanded={searchOpen} onClick={() => setSearchOpen((o) => !o)}>
                  <Icon name={searchOpen ? "close" : "search"} />
                </button>
              )}
              {can("businesses.view") && <AdminAlertsBell onOpenMonitoring={() => goTo("Platform operations")} canAcknowledge={mayAcknowledgeAlerts(can)} />}
            </>}
            search={(
              <div className="owner-search">
                <Icon name="search" size="sm" />
                <input autoFocus type="search" value={search} enterKeyHint="search" aria-label="Search businesses" placeholder="Search businesses"
                  onKeyDown={(e) => { if (e.key === "Escape") setSearchOpen(false); }}
                  onChange={(event) => {
                    setSearch(event.target.value);
                    if (event.target.value.trim() && !wizard && (activePage !== "Businesses" || detailId)) goTo("Businesses");
                  }} />
              </div>
            )}>
            <div className={`pn-title ${scrolled ? "scrolled" : ""}`}>
              <img src="/brand/zella-two-bars.svg" alt="Zella Voice" />
              <span aria-hidden={scrolled ? undefined : true}>{activePage ? (currentItem?.title ?? activePage) : "Page not found"}</span>
            </div>
          </PhoneTopBar>
        )}
        {!phone && <header className="owner-topbar">
          <button type="button" className="owner-icon-button zella-menu-btn owner-menu-btn" aria-label="Open menu" aria-controls="owner-sidebar" aria-expanded={navOpen}
            onClick={() => setNavOpenAt(navOpen ? null : path)}>
            <Icon name="menu" />
          </button>
          <div className="owner-breadcrumb">
            <span>Platform</span>
            <span>/</span>
            {/* a new business being made (approved mock-up): Platform / Businesses / Create a business */}
            {wizard && !wizard.businessId ? <>
              <span>Businesses</span>
              <span>/</span>
              <strong>Create a business</strong>
            </> : activePage ? crumbsOf(activePage, { title: currentItem?.title ?? activePage, item: activePage === "Signups" && itemId ? signupCrumb : null })
              .map((c, i, all) => i === all.length - 1 ? <strong key={i}>{c}</strong> : <Fragment key={i}><span>{c}</span><span>/</span></Fragment>)
              : <strong>Page not found</strong>}
          </div>

          <div className="owner-top-actions">
            {can("businesses.view") && <div className="owner-search">
              <Icon name="search" size="sm" />
              <input
                ref={searchBox}
                value={search}
                onChange={(event) => {
                  setSearch(event.target.value);
                  if (event.target.value.trim() && !wizard && (activePage !== "Businesses" || detailId)) {
                    goTo("Businesses");
                  }
                }}
                placeholder="Search businesses"
                aria-label="Search businesses"
              />
              <kbd>⌘ K</kbd>
            </div>}
            {can("businesses.view") && <AdminAlertsBell onOpenMonitoring={() => goTo("Platform operations")} canAcknowledge={mayAcknowledgeAlerts(can)} />}
            {can("support.manage") && <ChatWaitingToast onJoin={(id) => navigate(chatPath(id))} onOpenList={() => navigate(chatPath())} />}
            <button className="owner-icon-button" type="button" aria-label="Appearance and theme" title="Appearance and theme"
              onClick={() => navigate("/settings/account")}>
              <Icon name="palette" />
            </button>
            <div className="owner-avatar" title={[email, adminRoleLabel(me)].filter(Boolean).join(", ") || "Platform admin"}>
              {(email || "A").slice(0, 1).toUpperCase()}
            </div>
            <button className="owner-signout" type="button" onClick={signOut}>
              Sign out
            </button>
          </div>
        </header>}

        <div className="owner-content">
          {pullable && <PullIndicator distance={pull.distance} refreshing={pull.refreshing} />}
          <AppearanceSaveNotice />
          <ErrorBoundary resetKey={path}>
          {notice && <div className="owner-form-error op-gap" role="status">{notice}</div>}
          {pageLinks.length > 0 && <SectionLinks section={sectionOf(activePage).key} pages={pageLinks.map((page) => ({ page, title: navItem(page).title ?? page, href: pathFor(page) }))} active={activePage} onPick={goTo} />}
          {phone && authorized && <TabStack tabs={tabs} active={phoneTabbed ? activePage : null} render={tabView} />}
          {phoneTabbed ? null : access.state === ACCESS.LOADING && phone ? (
            <Skeleton label="Checking your access" />
          ) : access.state === ACCESS.LOADING ? (
            <div className="owner-empty-state" role="status" aria-busy="true" data-access="loading">
              <strong>Checking your access…</strong>
              <p>Your admin pages appear once your role has loaded.</p>
            </div>
          ) : access.state === ACCESS.FAILED ? (
            <div className="owner-empty-state" role="alert" data-access="failed">
              <strong>Your admin permissions couldn't be loaded</strong>
              <p>Nothing is shown until they are. Check your connection and try again.</p>
              <button type="button" className="owner-primary-button" onClick={retryAccess}>Try again</button>
              {/* a phone has no top bar Sign out: keep it reachable here (the admin pages stay closed) */}
              {phone && <button type="button" className="owner-secondary-button" onClick={signOut}>Sign out</button>}
            </div>
          ) : access.state === ACCESS.UNAUTHORIZED ? (
            <div className="owner-empty-state" role="alert" data-access="unauthorized">
              <strong>No admin access</strong>
              <p>{access.reason === "MFA_REQUIRED" ? "Enter the code from your authenticator app: sign out and sign in again."
                : "This account isn't allowed to use the Zella Voice admin, or its access has changed. Sign out and sign in with an admin account, or ask a Zella Voice owner."}</p>
              <button type="button" className="owner-primary-button" onClick={signOut}>Sign out</button>
            </div>
          ) : blocked ? (
            <div className="owner-empty-state" role="status" data-access="denied">
              <strong>This page isn't available</strong>
              <p>Your admin role ({adminRoleLabel(me) ?? "restricted"}) doesn't include it. Ask a Zella Voice owner if you need access.</p>
            </div>
          ) : wizard && !industriesLoaded ? (
            // The wizard fills industry defaults (automations, booking length) from this list when it loads a saved
            // business, so it opens only once the list is here; a failed load says so instead of guessing.
            industryError ? (
              <div className="owner-empty-state" role="alert" data-wizard="industries-failed">
                <strong>Industries didn't load</strong>
                <p>Setup needs the industry list.</p>
                <div><button type="button" className="owner-secondary-button op-small" onClick={loadIndustries} disabled={loadingIndustries}>{loadingIndustries ? "Trying again…" : "Try again"}</button></div>
              </div>
            ) : (
              <div className="owner-empty-state" role="status" aria-busy="true" data-wizard="industries-loading">
                <strong>Loading setup</strong>
              </div>
            )
          ) : wizard ? (
            <CreateBusinessWizard
              key={`${wizard.businessId ?? "new"}:${wizard.step ?? ""}`}
              businessId={wizard.businessId}
              startStep={wizard.step}
              industries={industries}
              industryError={industryError}
              onRetryIndustries={loadIndustries}
              loadingIndustries={loadingIndustries}
              onClose={() => navigate(wizard.businessId ? `/businesses/${wizard.businessId}` : "/businesses")}
            />
          ) : detailId ? (
            <BusinessDetails
              key={detailId}
              businessId={detailId}
              onBack={() => navigate("/businesses")}
              onOpenSetup={(id, step) => setWizard({ businessId: id, step })}
              can={can}
              tab={detailTab}
              onTab={(slug) => navigate(slug === DEFAULT_TAB ? `/businesses/${detailId}` : `/businesses/${detailId}/${slug}`, { replace: true })}
              locationId={detailTab === "locations" ? detailSub ?? null : null}
              locationAction={detailSubAction ?? null}
              onLocation={(id, action) => navigate(`/businesses/${detailId}/locations${id ? `/${id}${action ? `/${action}` : ""}` : ""}`)}
            />
          ) : activePage === "Overview" ? (
            <OwnerOverview showNumbers={can("analytics.view")}
              onCreateBusiness={can("businesses.manage") ? () => setWizard({ businessId: null }) : null}
              onOpenBusiness={setDetailId}
              onContinueSetup={can("businesses.manage") ? (id) => setWizard({ businessId: id }) : null}
              onOpenIndustry={allowed(navItem("Businesses")) ? (id) => openList({ industryId: id }) : null}
              onNavigate={setActivePage}
              links={overviewLinks}
            />
          ) : activePage === "Verification" ? (
            <VerificationDesk onOpenBusiness={setDetailId} />
          ) : activePage === "Signups" ? (
            <SignupsPage itemId={itemId} tab={sub} onOpenBusiness={setDetailId} onCrumb={setSignupCrumb} />
          ) : activePage === "Security & abuse" ? (
            <SecurityAbuse permissions={me?.permissions ?? []} onOpenBusiness={setDetailId} />
          ) : activePage === "Audit logs" ? (
            <AuditLogs onOpenBusiness={setDetailId} />
          ) : activePage === "Industry configuration" ? (
            <IndustriesPage sub={sub} itemId={itemId}
              onOpenIndustryBusinesses={allowed(navItem("Businesses")) ? (id) => openList({ industryId: id }) : null} />
          ) : activePage === "Modules & features" ? (
            <ModulesKit />
          ) : activePage === "Users & access" ? (
            <UsersAccess me={me} />
          ) : activePage === "Help assistant" ? (
            <HelpAssistantPage {...helpAssistantProps} />
          ) : activePage === "Support" ? (
            <SupportPage onOpenBusiness={setDetailId} myEmail={email} statusReset={supportReset} startTicket={ticketToStart} openTicket={ticketToOpen} onTicketTaken={() => setTicketToOpen(null)} />
          ) : activePage === "Plans & subscriptions" || activePage === "Offers & promotions" ? (
            <PlansOffersPage key={activePage} onOpenBusiness={setDetailId} />
          ) : activePage === "Platform operations" ? (
            <OperationsPage me={me} onNavigate={goTo} onOpenBusiness={setDetailId} onOpenTicket={openTicket} />
          ) : activePage === "AI and phone" ? (
            <AiPhonePage me={me} sub={sub} itemId={itemId} onOpenBusiness={setDetailId} />
          ) : activePage === "Messaging" ? (
            <MessagingPage me={me} sub={sub} onOpenBusiness={setDetailId} />
          ) : activePage === "Providers" ? (
            <ProvidersPage sub={sub} me={me} />
          ) : activePage === "Settings" ? (
            <SettingsPage onNavigate={goTo} section={section} sub={sub} onSignOut={signOut}
              onOpenBusiness={setDetailId} onOpenSetup={(id) => setWizard({ businessId: id })} />
          ) : isBusinesses ? (
            <BusinessesPage
              state={businessList}
              search={search}
              onSearch={setSearch}
              canManage={can("businesses.manage")}
              onCreate={() => setWizard({ businessId: null })}
              onOpen={(id, tab) => navigate(tab && tab !== DEFAULT_TAB ? `/businesses/${id}/${tab}` : `/businesses/${id}`)}
              onSetup={(id) => setWizard({ businessId: id })}
              after={onboardingAfter}
              approvedId={approvedSignup}
              onOpenSignups={allowed(navItem("Signups")) ? () => goTo("Signups") : null}
            />
          ) : (
            <section className="owner-page">
              <div className="owner-eyebrow">Platform control center</div>
              <h1>Page not found</h1>
              <p className="owner-page-description">
                There's no admin page at this address. It may have moved, or the link may be incomplete.
              </p>
              <div className="owner-panel owner-overview-panel">
                <button type="button" className="owner-primary-button" onClick={() => goTo("Overview")}>
                  Go to Overview
                </button>
              </div>
            </section>
          )}
          </ErrorBoundary>
        </div>
      </main>

      {phone && (
        <PhoneBottom hidden={panelOpen}
          action={action && <button type="button" className="owner-primary-button" onClick={action.onClick}><Icon name={action.icon} />{action.label}</button>}
          strip={strip && <LiveStrip {...strip} onAction={() => goTo("Platform operations")} />}
          bar={tabs.length > 0 && (
            <BottomBar label="Admin" tabs={tabs.map((t) => ({ ...t, count: countFor(t.key), countState: countOf(t.key).state, countNoun: nounFor(t.key) }))}
              selected={panelOpen ? "more" : selectedTab(tabs, phoneTabbed || detailId || wizard ? activePage : null)} onSelect={selectTab}
              onMore={() => setNavOpenAt(panelOpen ? null : path)} moreOpen={panelOpen} />
          )} />
      )}
      {/* the same toast store in every layout: an Undo still in its time stays reachable past the phone width */}
      {(phone || toaster.toast) && <Toast toast={toaster.toast} onDismiss={toaster.dismiss} />}
      {/* a request this owner may decide pops up on any page; never to the one who asked (owner, 14 Dec 2026) */}
      {isPlatformOwner(me) && <ApprovalPopup me={me} />}
      {/* fail closed: only for a signed in admin who may see businesses */}
      {phone && authorized && can("businesses.view") && sheetRow && (
        <BusinessSheet b={sheetRow} canManage={can("businesses.manage")} onClose={() => setBizSheet(null)}
          onOpen={(id, tab) => navigate(tab ? `/businesses/${id}/${tab}` : `/businesses/${id}`)} onSetup={(id) => setWizard({ businessId: id })} />
      )}
    </div>
    </AdminPopups.Provider>
    </PhoneUi.Provider>
  );
}
