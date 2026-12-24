import { ZellaLoader } from "./ui/ZellaLoader";
import { applyProfileZone, formatInstant, setScreenZone, setViewerZone, viewerRevision } from "./lib/time";
import { useZones } from "./lib/useZones";
import { pageFor } from "../supabase/functions/_shared/pageKeys.js";
import { Suspense, lazy, useCallback, useEffect, useRef, useState } from "react";
import { ATTENTION_START, attentionCount, attentionReduce, attentionWarning } from "./crm/attention";
import {
  AutomationsPage,
} from "./BusinessPages";
import { BusinessSettingsPage } from "./BusinessSettings";
import { ReconnectBanner } from "./BusinessReports";
import { LiveNoticeBanner, LiveNoticeModal } from "./BusinessDrafts";
import { StaffSection } from "./staff/StaffHub";
import { STAFF_PAGES } from "./staff/staffModel";
import { SivaSection } from "./siva/SivaHub";
import { SIVA_PAGES } from "./siva/sivaModel";
import { RecordSettingsPage, RecordsPage, useRecordTypes } from "./BusinessRecords";
import { NotificationsBell, WaitlistPage } from "./BusinessWork";
import { MessagesPage } from "./messages/MessagesPage";
import { LIST_TABS, tabPage } from "./messages/messageModel";
import { CallsSection } from "./calls/CallsHub";
import { CALL_PAGES } from "./calls/callsHub";
import { useCallsTodo } from "./calls/useCallsTodo";
import { ClientsSection } from "./clients/ClientsHub";
import { ContactChoices } from "./crm/ContactLink";
import { CLIENT_PAGES, personHref } from "./clients/clientModel";
import { TasksSection } from "./tasks/TasksHub";
import { NewTaskModal } from "./tasks/TaskPanel";
import { TASK_PAGES } from "./tasks/tasksModel";
import { CheckInsPage } from "./BusinessCheckIns";
import { TablesPage } from "./BusinessTables";
import { DispatchPage, RecurringPage, ResourcesPage } from "./BusinessScheduling";
import {
  LeadSourcesPage, ReportsPage,
} from "./BusinessMore";
import { PaymentStopBanner } from "./PaymentStopBanner";
import { retryPaymentStop, usePaymentStop } from "./usePaymentStop";
import "./BusinessApp.css";
import SpamPage from "./SpamPage";
import ReviewsPage from "./ReviewsPage";
import ScorecardsPage from "./ScorecardsPage";
import { supabase } from "./supabase";
import { BusinessSignIn, MfaCodeCard, Welcome, acceptInvitations, emailMeSignInLink } from "./BusinessAuth";
import { useMfaGate } from "./mfa";
import { gateIsOpen } from "./mfaGate";
import { AFTER, couldNotLoad, retryDelay } from "./lib/recheck";
import { maintenanceText, usePlatformInfo } from "./platformInfo";
import "./CrmMotion.css";
import { warm } from "./zellaVoice";
import { latestOnly, workspaceList, workspaceScreen } from "./crm/workspaceScreen";
import { APP_ONLY_WORDS, readWebCrm } from "./lib/webCrm";
import BusinessToday from "./BusinessToday";
import { BillingSection } from "./billing/crm/BillingHub";
import { BILLING_PAGES } from "./billing/crm/billingModel";
import { AddLeadModal } from "./BusinessForms";
import { CalendarSection } from "./calendar/CalendarHub";
import { NewBooking } from "./calendar/NewBooking";
import { AppearanceSaveNotice } from "./AppearanceSaveNotice";
import { ErrorBoundary, Icon, loadBusinessFonts } from "./BusinessUI";
import { formatLongDate } from "./businessTime";
import { friendly } from "./BusinessShared";
import { makeTerm, receptionistState } from "./businessWorkspace";
import { navigate, segments, usePath } from "./router";
import { buildNavigation, capabilityOn, flatten, itemOf } from "./navigation/navConfig";
import { useWorkspaceNavigation } from "./navigation/useWorkspaceNavigation";
import { SidebarState, TestVoiceModal } from "./navigation/Sidebar";
import { CommandSearch, CrmBrand, CrmHeader, PageFamily } from "./navigation/CrmHeader";
import { AppShell } from "./components/zv/AppShell";
import { lookOf, sidebarMode, updateAppearance, useAppearance } from "./appearance";
import { useCrmLook } from "./crmLook";
import { useMenuCounts } from "./home/useMenuCounts";
// Phone navigation (under 768 wide, approved 25 Nov 2026): bottom bar, live strip, toasts (navigation/PhoneNav.jsx).
import { badgeText, crmTabs } from "./navigation/phoneTabs";
import { createTabMemory, crmStrip } from "./navigation/phoneHelpers";
import { useKeyboardOpen, usePhoneLayout, usePhoneRoot, usePullToRefresh, useRootFlag } from "./navigation/usePhoneLayout";
import { BottomBar, LiveStrip, PhoneBottom, PullIndicator, Skeleton, TabStack, Toast, scrollToTop, sendWaitingChanges, usePendingStore, useTabScroll, useToast } from "./navigation/PhoneNav";
import { useSheetEnhancer } from "./navigation/BottomSheet";
import { ListTools, PhoneUi } from "./navigation/phoneContext";
import { useCrmSignals } from "./navigation/useCrmSignals";
import { todayConfig } from "./todayConfig";
import { PaymentStopped } from "./paymentStopContext";
import { RECEPTIONIST } from "./receptionistName.js";

// The CRM each client business uses (Stitch design). Routes:
//   /welcome  set password from an invitation or reset email
//   /welcome/setup  the owner onboarding journey (Welcome to You're all set)
//   /pay      redirects into the CRM: /pay/invoice/<id> (the emailed Pay now link) to /app/settings/billing/pay/<id>
//   /app      sign in, then the business's own workspace

loadBusinessFonts();

// Every page key the app knows, so an address for a page this person can't see
// says "not available" instead of "not found".
const KNOWN_PAGES = new Set([
  "today", "leads", "customers", "calendar", "tables", "dispatch", "resources", "recurring", "follow", "checkins", "waitlist", "tasks", "drafts", "attention", "callbacks",
  "inbox", "messages", "calls", "lead-sources", "receptionist", "transcripts", "automations", "knowledge", "team",
  "access", "approvals", "failed", "security", "reports", "record-settings", "integrations", "settings", "spam", "reviews", "scorecards", "money", "billing",
]);

// Address <-> page:  /app = Home, /app/<key>, /app/records/<type>, /app/settings/<section>.
// Paying inside the CRM (owner, 27 Nov 2026): /app/settings/billing/pay/<invoice id> and /app/settings/billing/pack/<code>
// are their own pages in the CRM shell, opened from Billing and subscription, Invoices and payments.
function readPage(path, base) {
  const rest = path === base || path.startsWith(`${base}/`) ? segments(path.slice(base.length)) : [];
  if (!rest.length) return { key: "today", section: null, sub: null, extra: false };
  if (rest[0] === "records") return { key: `rec:${rest[1] ?? ""}`, section: null, sub: null, extra: rest.length > 2 };
  if (rest[0] === "settings" && rest[1] === "billing" && (rest[2] === "pay" || rest[2] === "pack") && rest[3]) {
    return { key: "settings", section: "billing", sub: "invoices", pay: { kind: rest[2], id: rest[3] }, extra: rest.length > 4 };
  }
  // Renew plan (D-217, D-218; owner approved the screen 21 Dec 2026): its own page in the CRM shell, where the renewal
  // reminder and the paused banner's Renew plan button lead
  if (rest[0] === "settings" && rest[1] === "billing" && rest[2] === "renew") {
    return { key: "settings", section: "billing", sub: "plan", renew: true, extra: rest.length > 3 };
  }
  if (rest[0] === "settings") return { key: "settings", section: rest[1] ?? null, sub: rest[2] ?? null, extra: rest.length > 3 };
  return { key: rest[0], section: null, sub: null, extra: rest.length > 1 };
}
// pages of the old menu that are a tab of Settings now (D-385): their addresses, in notices and saved links, open it
// what the search finds besides the pages of the menu
const SETTINGS_FOUND = [["business", "Business profile", "storefront"], ["hours", "Business hours", "schedule"], ["services", "Services", "sell"], ["communication", "Communication settings", "forum"], ["leads", "Lead settings", "rule"]].map(([k, label, icon]) => ({ id: `set-${k}`, label, icon, settings: k }));
const IN_SETTINGS = { integrations: "integrations", approvals: "security", security: "security" };
const pageUrl = (base, key) =>
  key === "today" ? base : key.startsWith("rec:") ? `${base}/records/${encodeURIComponent(key.slice(4))}` : `${base}/${key}`;

// Pages whose list the header search filters.
const SEARCHABLE = (key) => key === "customers" || key === "leads" || key.startsWith("rec:");

function Blocked({ workspace, onSignOut, signOutError }) {
  const canceled = Boolean(workspace.cancelled_at);
  return (
    <main className="ba-auth">
      <section className="ba-auth-card">
        <div className="ba-brand">
          <div className="ba-logo">Z</div>
          <div className="ba-brand-name">Zella Voice</div>
        </div>
        <div className="ba-eyebrow">{workspace.name}</div>
        <h1>{canceled ? "This plan has ended" : "This workspace is paused"}</h1>
        <p className="ba-auth-description">
          {canceled
            ? "Your Zella Voice plan has ended, so your workspace and AI receptionist are off. Your information is kept. Contact the Zella Voice team to start again."
            : "Your workspace and AI receptionist are paused for now. Please contact the Zella Voice team to get it running again."}
        </p>
        <button type="button" className="ba-btn block" onClick={onSignOut}>Sign out</button>
        {signOutError && <p className="ba-error" role="alert">{signOutError}</p>}
      </section>
    </main>
  );
}

// The web CRM by plan (REQ-MOB-01a, D-307): asks the server (zella_web_crm) before the workspace opens. A plan without
// the web CRM (Core) gets the app words instead; another business this person belongs to can still be opened. Decided
// by the server, refused by the web client, not yet enforced on the server; full enforcement comes with the app.
// `round` changes when the businesses were read again: the plan is asked for again then, behind the open workspace. An
// answer that couldn't be read keeps it open (onFail says so, and it is tried again); app only, or a refusal, closes it at once.
function WebCrmGate({ workspace, workspaces, onSwitch, onSignOut, signOutError, round, onFail, children }) {
  const [answer, setAnswer] = useState({ id: null, access: "loading" });
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    readWebCrm(supabase, workspace.id).then((access) => {
      if (!live) return;
      onFail(access === "error");
      setAnswer((held) => (access === "error" && held.id === workspace.id && (held.access === "open" || held.access === "not_built") ? held : { id: workspace.id, access }));
    });
    return () => { live = false; };
  }, [workspace.id, attempt, round, onFail]);
  const access = answer.id === workspace.id ? answer.access : "loading";
  // the refusal replaces the workspace (or the loading words): its heading takes focus so it is read out
  const heading = useRef(null);
  useEffect(() => { if (access !== "loading") heading.current?.focus(); }, [access]);
  if (access === "loading") return <Loading text="Opening your workspace…" />;
  if (access === "open" || access === "not_built") return children;
  const others = workspaces.filter((w) => w.id !== workspace.id);
  const appOnly = access === "app_only";
  return (
    <main className="ba-auth">
      <section className="ba-auth-card">
        <div className="ba-brand">
          <div className="ba-logo">Z</div>
          <div className="ba-brand-name">Zella Voice</div>
        </div>
        <div className="ba-eyebrow">{workspace.name}</div>
        <h1 ref={heading} tabIndex={-1}>{appOnly ? APP_ONLY_WORDS.title : "We couldn't open your workspace"}</h1>
        {appOnly ? (
          <>
            <p className="ba-auth-description">{APP_ONLY_WORDS.refusal} {APP_ONLY_WORDS.download}</p>
            <p className="ba-auth-description">{APP_ONLY_WORDS.upgrade}</p>
          </>
        ) : (
          <p className="ba-auth-description">{access === "refused" ? "This sign in can't open the business right now. Try again, or sign out and sign in again. If it still doesn't open, ask the business owner."
            : "We couldn't check which plan this business is on. Check your connection and try again."}</p>
        )}
        {!appOnly && <button type="button" className="ba-btn primary block" onClick={() => { setAnswer({ id: null, access: "loading" }); setAttempt((n) => n + 1); }}>Try again</button>}
        {others.map((w) => <button key={w.id} type="button" className="ba-btn block" onClick={() => onSwitch(w.id)}>Open {w.name}</button>)}
        <button type="button" className="ba-btn block" onClick={onSignOut}>Sign out</button>
        {signOutError && <p className="ba-error" role="alert">{signOutError}</p>}
      </section>
    </main>
  );
}

/**
 * Render the business workspace, configured navigation, page content, and shared dialogs.
 * Refresh the waiting-caller count on entry, refresh requests, and every minute;
 * failed checks show an unavailable or stale-count notice with a retry action.
 */
function Workspace({ workspace, workspaces, onSwitch, email, userId, fallbackName, onSignOut, signOutError, onReload, base = "/app", navPreview, invites, checkFailing = false, onCheckAgain }) {
  useZones();   // times on screen follow the profile's zone once it loads (AA23)
  const path = usePath();
  const route = readPage(path, base);
  const page = route.key;
  const setPage = (key) => navigate(pageUrl(base, key));
  // The person's own look (Customize): on the page only while this workspace is on screen.
  const appearance = useAppearance();
  const look = lookOf(appearance);
  useCrmLook(look);
  const [modal, setModal] = useState(null);
  // A walk-in is a booking that starts now; the form opens on today's date and the current time.
  const [bookInitial, setBookInitial] = useState(null);
  const openBooking = (opts) => {
    if (opts?.walkIn) {
      const [date, time] = new Intl.DateTimeFormat("en-CA", { timeZone: workspace.timezone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
        .format(new Date()).split(", ");
      setBookInitial({ day: date, time });
    } else if (opts?.date) setBookInitial({ day: opts.date });   // a booking for the day being looked at (Home's chosen day)
    else setBookInitial(opts?.record || opts?.customer ? { record: opts.record, customer: opts.customer } : null);
    setModal("book");
  };
  const [refreshKey, setRefreshKey] = useState(0);
  const [busy, setBusy] = useState(false);
  const [notice, setNoticeRaw] = useState("");
  const [messagesChanged, setMessagesChanged] = useState(0);   // the menu's count is read again when Messages changes something
  const [messageList, setMessageList] = useState("todo");   // Messages: which of its lists is open (To do, All, Spam)
  // P21: on a phone, messages after an action appear above the bar (a toast) instead of the banner at the top.
  // `phone` and `toaster` are set further down; this only runs later, from an event.
  const setNotice = (message) => (phone && message ? toaster.show(warm(message, workspace)) : setNoticeRaw(warm(message, workspace)));
  const [search, setSearch] = useState("");
  const [searchOpen, setSearchOpen] = useState(false);   // the search box (⌘K)
  const [taskAbout, setTaskAbout] = useState(null);   // who a new task is about, from a person's page
  const [attentionState, setAttentionState] = useState(() => ({ ...ATTENTION_START, businessId: workspace.id }));
  const attention = attentionCount(attentionState);
  const [error, setError] = useState("");
  const term = makeTerm(workspace);
  const records = useRecordTypes(workspace, 0);
  // The sidebar for this business and this person: industry, enabled modules, record types and role (navConfig.js).
  const nav = useWorkspaceNavigation(workspace, navPreview);
  const groups = nav.status === "ready" ? buildNavigation({
    role: workspace.role,
    modules: new Set((nav.data.modules ?? []).filter((m) => m.enabled).map((m) => m.slug)),
    recordTypes: records.types,
    operationsLabel: nav.data.operations_label,
    configured: nav.data.configured,
    capabilities: nav.data.capabilities,
    receptionist: workspace.receptionist?.name,
  }, term) : [];
  // Kinds of work this business does (zella_capabilities). Booking actions only where it takes bookings.
  const caps = nav.status === "ready" ? nav.data.capabilities : undefined;
  // The failed payment stop (R12e): while it is enforced the database refuses members' writes (R12b, D-124), so the
  // shell's add and book actions are hidden and the banner says why (read only state, UX-3). Nothing changes while the
  // switch is off or before the state is known.
  const paymentStop = usePaymentStop(workspace.id, refreshKey, !navPreview);
  const stopped = Boolean(paymentStop?.paused);
  const canBook = nav.status === "ready" && capabilityOn(caps, "scheduling") && workspace.role !== "viewer" && !stopped;
  const [myName, setMyName] = useState("");
  useEffect(() => {
    if (navPreview) return undefined;
    let live = true;
    // an earlier account's zone (module state survives signing out) is dropped: the device's until this profile loads,
    // also when the profile can't be read. The reset counts as a change, so the revision is taken after it; a zone
    // saved while this request is out (Settings > Your time zone) is newer and the answer doesn't replace it
    setViewerZone(null);
    const asked = viewerRevision();
    supabase.rpc("zella_my_profile").then(({ data }) => {
      if (live && data) setMyName([data.first_name, data.last_name].filter(Boolean).join(" "));
      if (live && data) applyProfileZone(asked, data.display_timezone);   // display only: "your time" beside business times (AA23)
    });
    return () => { live = false; };
  }, [navPreview]);
  // settings, billing and history show this business's clock, labelled (AA23, F14)
  useEffect(() => { setScreenZone(workspace.timezone); return () => setScreenZone(null); }, [workspace.timezone]);
  const agent = receptionistState(workspace, paymentStop);
  const isOwner = workspace.role === "owner";
  const maintenance = maintenanceText(usePlatformInfo());

  async function keepPlan() {
    setBusy(true);
    setError("");
    try {
      const { data: kept, error: rpcError } = await supabase.rpc("zella_owner_continue_plan", { p_business_id: workspace.id });
      if (rpcError) throw rpcError;
      // false: nothing was scheduled any more (continued elsewhere meanwhile); never say it continued when it didn't
      if (kept !== true) {
        setError("Nothing changed: your plan has no scheduled end any more.");
        await onReload();
        return;
      }
      setNotice("Your plan will continue. Thanks for staying with Zella Voice.");
      await onReload();
    } catch (err) {
      setError(friendly(err));
    } finally {
      setBusy(false);
    }
  }

  // Callers waiting for a person (B3-01). A failed check never reads as "nobody is waiting": the last known count is
  // kept and marked as possibly out of date, or, if no check has worked yet, no count is claimed. Only the newest
  // check for this business may change the state (crm/attention.js).
  const attentionSeq = useRef(0);
  const countAttention = useCallback(async () => {
    const seq = ++attentionSeq.current;
    const businessId = workspace.id;
    let event;
    try {
      const { count, error: countError } = await supabase
        .from("calls_view").select("id", { count: "exact", head: true })
        .eq("business_id", businessId).eq("needs_human", true).is("escalation_resolved_at", null);
      event = countError ? { type: "fail", businessId } : { type: "ok", count, businessId };
    } catch {
      event = { type: "fail", businessId };
    }
    if (seq === attentionSeq.current) setAttentionState((s) => attentionReduce(s, event));
  }, [workspace.id]);
  useEffect(() => {
    setAttentionState(attentionReduce(ATTENTION_START, { type: "reset", businessId: workspace.id }));
  }, [workspace.id]);
  useEffect(() => {
    countAttention();
    const timer = setInterval(countAttention, 60000);
    return () => clearInterval(timer);
  }, [countAttention, refreshKey]);

  // someone's page opens from anywhere, at its own address (D-371), and only through here. Answers whether it opened
  const openPerson = (id) => {
    if (!id) return false;
    if (!canGo("customers")) { setNotice("That page isn't available with your access. Ask an owner or admin if you need it."); return false; }
    navigate(personHref(base, id));
    return true;
  };

  function saved(message) {
    setModal(null);
    setNotice(message);
    setRefreshKey((k) => k + 1);
  }

  const allItems = flatten(groups);
  // Settings holds everyone's own profile and sign in (the account menu), so it opens for every role, in the menu or not
  const found = route.extra ? null : allItems.find((i) => i.page === page)
    ?? (page === "settings" && nav.status === "ready" ? { page, label: "Settings" } : undefined);
  // Shown in place of a page: the menu or record types still loading, the configuration failed to load, not allowed
  // for this role, plan or industry, or unknown.
  const missing = found ? null
    : nav.status === "loading" || (page.startsWith("rec:") && !records.loaded) ? "loading"
      : nav.status === "error" ? "config-error"
        : !route.extra && (KNOWN_PAGES.has(page) || page.startsWith("rec:")) ? "unavailable" : "not-found";
  const current = found ? { key: found.page, label: found.label } : { key: "", label: missing === "not-found" ? "Page not found" : "Not available" };
  const canGo = (key) => allItems.some((i) => i.page === key);
  // The page of the menu that is open. A Settings shortcut (Call handling rules, Notifications) is its own page, and then
  // Settings itself isn't the open one.
  const settingsAt = page === "settings" ? `${route.section}/${route.sub}` : null;
  const here = allItems.find((i) => settingsAt && i.settings === settingsAt) ?? found;
  const menuItem = itemOf(groups, here);
  const openItem = (item) => (item.settings ? navigate(`${base}/settings/${item.settings}`) : setPage(item.page));
  const hrefOf = (item) => (item.settings ? `${base}/settings/${item.settings}` : pageUrl(base, item.page));
  // links: an ordinary click opens the page in place; a new tab or window works as the browser does it
  const openLink = (event, item) => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button > 0) return;
    event.preventDefault();
    openItem(item);
  };
  const searchable = SEARCHABLE(current.key);
  const searchLabel = current.key === "leads" ? "leads"
    : current.key.startsWith("rec:") ? current.label.toLowerCase() : term("customers").toLowerCase();

  // ---------- Phone navigation (under 768 wide; P1 to P29, approved 25 Nov 2026) ----------
  // The bar, the live strip and the thumb zone button are for phones only: `phone` is false on tablets and desktops.
  const phone = usePhoneLayout();
  usePhoneRoot(phone, "crm");
  useKeyboardOpen(phone);
  useSheetEnhancer(phone);
  const toaster = useToast("crm");   // kept across a business switch, with its Undo
  const pendingStore = usePendingStore("crm");   // quick changes waiting for their Undo window, kept across pages
  // signing out sends the changes still waiting first (on purpose: a task marked done is never lost by signing out)
  const signOut = async () => { await sendWaitingChanges(pendingStore); return onSignOut(); };
  const [tabMemory] = useState(createTabMemory);
  // a task changed on Tasks: the bell, Needs attention and the Home page kept in the background read again (Tasks reads
  // itself; the other pages are left alone)
  const [todayBump, setTodayBump] = useState(0);
  const tasksChanged = () => { signals.refresh(); setTodayBump((n) => n + 1); };
  const tabs = phone && nav.status === "ready"
    ? crmTabs(groups) : [];
  const onTab = tabs.some((t) => t.key === current.key);
  useTabScroll(phone, current.key, tabMemory, onTab);
  // read on every screen size: the bell shows "Needs you now" too (owner, 25 Nov 2026)
  const signals = useCrmSignals(workspace, { enabled: !navPreview, attention, refreshKey });
  // the menu's counts beside the waiting callers: Home counts only what is urgent (owner, 22 Dec 2026)
  const counts = useMenuCounts(workspace, { enabled: !navPreview, refreshKey: `${refreshKey}:${messagesChanged}` });
  // who waits on Calls: its To do list and the number beside Calls are one answer (D-367)
  const callsTodo = useCallsTodo(workspace, { enabled: !navPreview && nav.status === "ready", refreshKey: `${refreshKey}|${attention}`, canCalls: canGo("calls") });
  const badges = { urgent: attention + (counts.callbacks ?? 0), attention, calls: callsTodo.rows?.length ?? 0, messages: counts.messages ?? 0 };
  const strip = phone && !CALL_PAGES.includes(current.key) ? crmStrip(attention, signals.oldest) : null;
  const canLead = workspace.role !== "viewer" && !stopped;
  const walkIn = canBook && todayConfig(nav.data?.industry?.slug).walkIn
    ? { key: "walkin", label: nav.data?.industry?.slug === "restaurant" ? "Seat a walk in" : "Add a walk in", icon: "directions_walk", onClick: () => openBooking({ walkIn: true }) } : null;
  // P10: one main action per page, in the thumb zone (Home has its own buttons beside its title)
  const action = !phone ? null
    : current.key === "calendar" && canBook ? { label: `New ${term("appointment").toLowerCase()}`, icon: "add", onClick: () => openBooking() }
      : current.key === "tables" && walkIn ? walkIn
        : current.key === "tasks" && canLead ? { label: "New task", icon: "add_task", onClick: () => setModal("task") }
          : current.key === "leads" && canLead ? { label: "Add lead", icon: "person_add", onClick: () => setModal("lead") } : null;
  // what this person may add or do from anywhere: Home's More menu and the search
  const quick = [
    walkIn,
    canLead && { key: "lead", label: "Add lead", icon: "person_add", onClick: () => setModal("lead") },
    canLead && { key: "task", label: "New task", icon: "add_task", onClick: () => setModal("task") },
    ["owner", "admin", "manager"].includes(workspace.role) && !stopped && { key: "tell", label: "Tell callers", icon: "campaign", onClick: () => setModal("live-notice") },
  ].filter(Boolean);
  useRootFlag("pn-has-action", Boolean(action));
  useRootFlag("pn-has-strip", Boolean(strip));
  // P17: pull to refresh on the lists. Today reloads in place (its own Refresh); the others read again.
  const pullable = phone && ["today", "calendar", "inbox", "tasks", "customers", "leads"].includes(current.key);
  // every page, Today included, reads again through refreshKey (Today takes it as a prop, so its day and filter stay,
  // and its spam and usage cards refresh too); one read each, no button clicks
  const pull = usePullToRefresh({ enabled: pullable, onRefresh: () => {
    setRefreshKey((k) => k + 1);
    signals.refresh();   // the bell and "Needs attention" read again too
    return countAttention();
  } });
  // P15, P16: tap the open tab to go back to the top; each tab keeps its scroll and its search
  const selectTab = (key) => {
    if (key === current.key) { scrollToTop(); return; }
    if (onTab) tabMemory.save(current.key, { search });
    setSearch(tabMemory.read(key).search ?? "");
    setPage(key);
  };
  const goFromBell = (raw) => {
    const key = raw?.startsWith("settings/") ? raw : pageFor(raw);
    if (canGo(key) || key?.startsWith("settings/")) setPage(key);
    else if (key) setNotice("That page isn't available with your access. Ask an owner or admin if you need it.");
  };
  const phoneUi = { phone, toast: toaster.show, pending: pendingStore };

  // Every page, by key: drawn once on a desktop; on a phone the tab pages stay drawn (hidden) so they keep their state.
  const pageView = (key) => (
    <>
      {key === "today" && (
        <BusinessToday
          refresh={`${refreshKey}:${todayBump}`}
          onTaskDone={signals.refresh}
          workspace={workspace}
          userId={userId}
          fallbackName={myName || fallbackName}
          industry={nav.data?.industry?.slug}
          operations={records.types}
          capabilities={caps}
          canEdit={workspace.role !== "viewer" && !stopped}
          paymentStop={paymentStop}
          signals={signals}
          urgent={badges.urgent}
          actions={quick}
          phone={nav.data?.phone}
          can={canGo}
          onAddLead={() => setModal("lead")}
          onBook={(opts) => openBooking(opts)}
          onTestVoice={() => setModal("test-voice")}
          onGo={(key) => (key.startsWith("settings/") ? navigate(`${base}/${key}`) : setPage(key))}
          onNotice={setNotice}
          onOpenPerson={openPerson}
        />
      )}
      {CLIENT_PAGES.includes(key) && (
        <ClientsSection key={workspace.id} page={key} onOpenPerson={openPerson} workspace={workspace} industry={nav.data?.industry?.slug} base={base} can={canGo} types={records.types} search={search} onSearch={setSearch} refreshKey={refreshKey} onNotice={setNotice} onChanged={countAttention}
          onBook={canBook ? (customer) => openBooking({ customer }) : null} onAddLead={() => setModal("lead")} onTask={(about) => { setTaskAbout(about); setModal("task"); }} />
      )}
      {BILLING_PAGES.includes(key) && <BillingSection key={workspace.id} page={key} pages={BILLING_PAGES.filter((p) => canGo(p))} workspace={workspace} base={base} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson} />}
      {key === "calendar" && <CalendarSection key={workspace.id} workspace={workspace} industry={nav.data?.industry?.slug} base={base} can={canGo} stopped={stopped} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson} onChanged={countAttention} />}
      {CALL_PAGES.includes(key) && (
        <CallsSection page={key} workspace={workspace} base={base} can={canGo} todo={callsTodo} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson}
          onChanged={() => { countAttention(); callsTodo.reload(); }} onBook={canBook ? (customer) => openBooking({ customer }) : undefined} />
      )}
      {SIVA_PAGES.includes(key) && (
        <SivaSection key={workspace.id} page={key} workspace={workspace} base={base} can={canGo} paymentStop={paymentStop} phone={nav.data?.phone} refreshKey={refreshKey} onNotice={setNotice} onReload={onReload}
          onGo={(path) => navigate(`${base}/${path}`)} onTest={stopped ? undefined : () => setModal("test-voice")} />
      )}
      {key === "automations" && <AutomationsPage workspace={workspace} refreshKey={refreshKey} onNotice={setNotice} />}
      {TASK_PAGES.includes(key) && (
        <TasksSection page={key} workspace={workspace} base={base} can={canGo} types={records.types} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson} onChanged={tasksChanged} onGo={setPage} />
      )}
      {key === "dispatch" && <DispatchPage workspace={workspace} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson} />}
      {key === "resources" && <ResourcesPage workspace={workspace} refreshKey={refreshKey} onNotice={setNotice} />}
      {key === "recurring" && <RecurringPage workspace={workspace} refreshKey={refreshKey} onNotice={setNotice} />}
      {key === "tables" && <TablesPage workspace={workspace} stopped={stopped} refreshKey={refreshKey} onNotice={setNotice} onBook={canBook ? () => openBooking() : undefined} />}
      {key === "waitlist" && <WaitlistPage workspace={workspace} term={term} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson} />}
      {key === "spam" && <SpamPage workspace={workspace} onNotice={setNotice} onOpenPerson={openPerson} />}
      {key === "reviews" && <ReviewsPage workspace={workspace} onNotice={setNotice} />}
      {key === "scorecards" && <ScorecardsPage workspace={workspace} />}
      {key.startsWith("rec:") && records.types.find((t) => `rec:${t.key}` === key) && (
        <RecordsPage workspace={workspace} type={records.types.find((t) => `rec:${t.key}` === key)} query={search} refreshKey={refreshKey}
          canManage={["owner", "admin", "manager"].includes(workspace.role)} onNotice={setNotice} onOpenPerson={openPerson}
          onBook={canBook ? (record, customer) => openBooking({ record, customer }) : undefined} />
      )}
      {key === "record-settings" && (
        <RecordSettingsPage workspace={workspace} types={records.types} loaded={records.loaded} canManage={["owner", "admin", "manager"].includes(workspace.role)} onNotice={setNotice} onChanged={records.reload} loadError={records.error} />
      )}
      {STAFF_PAGES.includes(key) && <StaffSection key={workspace.id} workspace={workspace} base={base} can={canGo} refreshKey={refreshKey} onNotice={setNotice} />}
      {key === "checkins" && <CheckInsPage workspace={workspace} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson} onChanged={countAttention} />}
      {["inbox", "messages", "drafts", "failed"].includes(key) && (
        <MessagesPage key={workspace.id} workspace={workspace} userId={userId} page={key} list={messageList} onChanged={() => setMessagesChanged((n) => n + 1)} refreshKey={refreshKey} onNotice={setNotice} onOpenPerson={openPerson}
          callHref={canGo("calls") ? (id) => `${base}/calls?call=${id}` : undefined} onOpenCall={navigate} onBook={canBook ? (customer) => openBooking({ customer }) : undefined}
          onPlans={["owner", "admin"].includes(workspace.role) ? () => navigate(`${base}/settings/billing`) : undefined}
          onTab={(tab) => { if (LIST_TABS.includes(tab)) setMessageList(tab); if (tabPage(tab) !== current.key) setPage(tabPage(tab)); }} />
      )}
      {key === "lead-sources" && <LeadSourcesPage workspace={workspace} refreshKey={refreshKey} />}
      {key === "reports" && <ReportsPage workspace={workspace} refreshKey={refreshKey} />}
      {key === "settings" && route.pay && (
        <Suspense fallback={<Loading text="Loading…" />}><BillingPayRoute workspace={workspace} kind={route.pay.kind} id={route.pay.id} base={base} /></Suspense>
      )}
      {key === "settings" && route.renew && (
        <Suspense fallback={<Loading text="Loading…" />}><RenewPlanPage workspace={workspace} onGo={setPage} /></Suspense>
      )}
      {(IN_SETTINGS[key] || (key === "settings" && !route.pay && !route.renew)) && <BusinessSettingsPage workspace={workspace} email={email} userId={userId} records={records} onSignOut={signOut} signOutError={signOutError} section={IN_SETTINGS[key] ?? route.section} sub={IN_SETTINGS[key] ? null : route.sub} base={base} onTest={stopped ? undefined : () => setModal("test-voice")} onGo={setPage} onReload={onReload} onOpenPerson={openPerson} onNotice={setNotice} />}
    </>
  );

  const listTools = searchable ? (
    <div className="crm-list-tools">
      <label className="ba-search">
        <Icon name="search" size="sm" />
        <input type="search" value={search} onChange={(e) => setSearch(e.target.value)} enterKeyHint="search" placeholder={`Search ${searchLabel}`} aria-label={`Search ${searchLabel}`} />
      </label>
      {!phone && canLead && current.key === "leads" && <button type="button" className="ba-btn primary" onClick={() => setModal("lead")}><Icon name="person_add" /><span>Add lead</span></button>}
    </div>
  ) : null;
  // only the open page draws them: on a phone the other tabs stay drawn, hidden
  const drawPage = (key) => <ListTools.Provider value={key === current.key ? listTools : null}>{pageView(key)}</ListTools.Provider>;

  return (
    <PaymentStopped.Provider value={stopped}>
    <ContactChoices businessId={workspace.id} refreshKey={refreshKey}>
    <PhoneUi.Provider value={phoneUi}>
    <div className="ba-root" data-pn-action={action ? "" : undefined} data-pn-pull={pullable ? "" : undefined}>
      <AppShell
        nav={groups.map((g) => ({ label: g.label, notice: g.notice, items: g.items.map((i) => ({
          id: i.id, label: i.label, icon: i.icon, href: hrefOf(i), onSelect: (e) => openLink(e, i), badge: badgeText(badges[i.badge]), badgeLabel: i.badge === "urgent" ? "urgent" : "waiting",
        })) }))}
        menu={nav.status === "ready" ? undefined : <SidebarState status={nav.status} error={nav.error} onRetry={nav.retry} />}
        current={menuItem?.id}
        collapsible={look.collapse} variant={look.variant}
        open={sidebarMode(appearance) === "full"} onOpenChange={(open) => updateAppearance({ sidebar: open ? "full" : "compact" })}
        
        contentClassName={["ba-content", "tw:lg:px-10! tw:lg:pt-8!", look.layout === "centered" ? "tw:mx-auto tw:max-w-[1320px]!" : "tw:max-w-none!"].join(" ")}
        brand={<CrmBrand onSearch={() => setSearchOpen(true)} />}
        header={(
          <CrmHeader
            switcher={{ workspace, workspaces, config: nav.data, onSwitch, onGo: (to) => navigate(`${base}/${to}`), canManage: ["owner", "admin"].includes(workspace.role) }}
            bell={<NotificationsBell workspace={workspace} onGo={goFromBell} needsNow={signals} />}
            account={{ email, name: myName, role: workspace.role, onGo: (to) => navigate(`${base}/${to}`), onSignOut: signOut }} />
        )}>
          {pullable && <PullIndicator distance={pull.distance} refreshing={pull.refreshing} />}
          <AppearanceSaveNotice />
          {signOutError && <p className="ba-error" role="alert">{signOutError}</p>}
          <ErrorBoundary resetKey={`${workspace.id}:${path}`}>
          {maintenance && <div className="ba-banner" role="status"><span>{maintenance}</span></div>}
          {checkFailing && (
            <div className="ba-banner" role="status" data-sign-in-check>
              <span>We couldn&apos;t check your access just now. We&apos;ll keep trying, and what you typed stays here.</span>
              <button type="button" className="ba-btn sm" onClick={onCheckAgain}>Try again</button>
            </div>
          )}
          <PaymentStopBanner role={workspace.role} stop={paymentStop} onGo={setPage} onRetry={retryPaymentStop} />
          {workspace.cancel_at && !workspace.cancelled_at && (
            <div className="ba-banner">
              <span>
                Your Zella Voice plan ends on <strong>{formatLongDate(workspace.cancel_at, workspace.timezone)}</strong>.
                After that your AI receptionist stops answering calls.
              </span>
              {isOwner && (
                <button type="button" className="ba-btn primary sm" onClick={keepPlan} disabled={busy}>
                  {busy ? "Saving…" : "Keep my plan"}
                </button>
              )}
            </div>
          )}
          <LiveNoticeBanner workspace={workspace} tick={refreshKey} canManage={["owner", "admin", "manager"].includes(workspace.role)} onNotice={setNotice} />
          {current.key !== "integrations" && <ReconnectBanner workspace={workspace} tick={refreshKey} onGo={setPage} />}
          {attentionWarning(attentionState) && current.key !== "attention" && (
            <div className="ba-banner" role="status" data-attention={attentionState.status}>
              <span>
                {attentionState.status === "stale"
                  ? <>Couldn&apos;t refresh the callers waiting for a person. Showing the last count{attentionState.checkedAt ? ` from ${formatInstant(attentionState.checkedAt, workspace.timezone, { style: "time", label: true })}` : ""}.</>
                  : <>Couldn&apos;t check whether any callers are waiting for a person.</>}
              </span>
              <button type="button" className="ba-btn sm" onClick={countAttention}>Try again</button>
            </div>
          )}
          {/* the Calls page lists them itself */}
          {attention > 0 && ![...CALL_PAGES, "today"].includes(current.key) && !phone && (
            <div className="ba-banner alert" role="alert">
              <span><strong>{attention === 1 ? "1 caller needs" : `${attention} callers need`} a person.</strong> Your AI receptionist handed them over.</span>
              <button type="button" className="ba-btn primary sm" onClick={() => setPage("attention")}>Open</button>
            </div>
          )}
          {notice && !phone && (
            <div className="ba-banner success" role="status">
              <span>{notice}</span>
              <button type="button" className="ba-btn ghost sm" onClick={() => setNotice("")} aria-label="Dismiss">
                <Icon name="close" size="sm" />
              </button>
            </div>
          )}
          {error && <div className="ba-banner error" role="alert">{error}</div>}
          <InviteBanner status={invites} email={email} onRetry={onReload} />
          {workspace.role === "owner" && (
            // if the banner's code can't load, say so without blocking the CRM (a new page load fetches it again)
            <ErrorBoundary resetKey={workspace.id} fallback={() => (
              <div className="ba-banner" role="status">
                <span>We couldn't check whether your setup is finished.</span>
                <button type="button" className="ba-btn sm" onClick={() => window.location.reload()}>Try again</button>
              </div>
            )}>
              <Suspense fallback={null}><OnboardingResumeBanner businessId={workspace.id} /></Suspense>
            </ErrorBoundary>
          )}

          {missing === "loading" && (phone ? <Skeleton label="Loading the page" /> : <p className="ba-muted">Loading…</p>)}
          {missing === "config-error" && (
            <section className="ba-panel">
              <div className="ba-panel-body">
                <h2>This business's settings didn't load</h2>
                <p className="ba-muted">Pages stay hidden until they do, so nothing from another business or a wrong industry is shown.</p>
                <button type="button" className="ba-btn primary" onClick={nav.retry}>Try again</button>
              </div>
            </section>
          )}
          {missing && missing !== "loading" && missing !== "config-error" && (
            <section className="ba-panel">
              <div className="ba-panel-body">
                <h2>{missing === "not-found" ? "Page not found" : "This page isn't available"}</h2>
                <p className="ba-muted">
                  {missing === "not-found"
                    ? "There's no page at this address. It may have moved, or the link may be incomplete."
                    : "Your role or this workspace's plan doesn't include this page. Ask an owner or admin if you need it."}
                </p>
                <button type="button" className="ba-btn primary" onClick={() => setPage("today")}>Go to Home</button>
              </div>
            </section>
          )}
          {found && !route.pay && !route.renew && <PageFamily item={menuItem} isActive={(p) => p === here} hrefOf={hrefOf} onOpen={openLink} />}
          {phone
            ? <>
              <TabStack tabs={tabs} active={onTab ? current.key : null} render={drawPage} />
              {!onTab && drawPage(current.key)}
            </>
            : drawPage(current.key)}
          </ErrorBoundary>
      </AppShell>

      <CommandSearch open={searchOpen} onOpenChange={setSearchOpen} customers={term("customers").toLowerCase()}
        onFind={(words) => { setSearch(words); setPage("customers"); }} pages={["owner", "admin"].includes(workspace.role) ? [...allItems, ...SETTINGS_FOUND] : allItems} onPage={openItem}
        actions={[...(canBook ? [{ key: "book", label: `New ${term("appointment").toLowerCase()}`, icon: "event", onClick: () => openBooking() }] : []), ...quick,
          ...(stopped ? [] : [{ key: "test", label: "Test your AI receptionist", icon: "call", onClick: () => setModal("test-voice") }])]} />

      {modal === "lead" && <AddLeadModal workspace={workspace} term={term} onClose={() => setModal(null)} onSaved={saved} />}
      {modal === "live-notice" && <LiveNoticeModal workspace={workspace} onClose={() => setModal(null)} onSaved={(m) => { setModal(null); setNotice(m); setRefreshKey((k) => k + 1); }} />}
      {modal === "book" && <NewBooking workspace={workspace} industry={nav.data?.industry?.slug} can={canGo} initial={bookInitial ?? undefined} onClose={() => setModal(null)} onSaved={saved} />}
      {modal === "test-voice" && !stopped && <TestVoiceModal workspace={workspace} phone={nav.data?.phone} agent={agent} onClose={() => setModal(null)} onGo={(path) => navigate(`${base}/${path}`)} />}
      {modal === "task" && <NewTaskModal workspace={workspace} about={taskAbout} onClose={() => { setModal(null); setTaskAbout(null); }} onSaved={(m) => { setTaskAbout(null); saved(m); }} />}

      {phone && (
        <PhoneBottom
          action={action && <button type="button" className="ba-btn primary" onClick={action.onClick}><Icon name={action.icon} />{action.label}</button>}
          strip={strip && <LiveStrip {...strip} onAction={() => setPage("attention")} />}
          bar={(
            <BottomBar label="Main" more={false} tabs={tabs.map((t) => ({ ...t, count: badges[t.badge], countNoun: t.badge === "urgent" ? "urgent" : "waiting" }))}
              selected={onTab ? current.key : tabs.find((t) => t.key === menuItem?.page)?.key} onSelect={selectTab} />
          )} />
      )}
      {/* the same toast store in every layout: an Undo still in its time stays reachable when the screen is resized past
          the phone width (its deadline unchanged) */}
      {(phone || toaster.toast) && <Toast toast={toaster.toast} onDismiss={toaster.dismiss} />}
    </div>
    </PhoneUi.Provider>
    </ContactChoices>
    </PaymentStopped.Provider>
  );
}

function Loading({ text }) {
  return (
    <main className="ba-auth">
      <ZellaLoader size="page" label={text} />
    </main>
  );
}

// What happened to this person's invitations at sign-in. Never blocks the workspaces they already have.
function InviteBanner({ status, email, onRetry }) {
  const [sent, setSent] = useState("");
  const [busy, setBusy] = useState(false);
  if (!status || (!status.failed && !status.needsEmailLink && !status.problems.length)) return null;
  async function sendLink() {
    setBusy(true); setSent("");
    try { await emailMeSignInLink(email); setSent(`We sent a sign in link to ${email}. Open it on this device to join.`); }
    catch (err) { setSent(err.message); }
    finally { setBusy(false); }
  }
  return (
    <div className="ba-banner" role="status">
      <span>
        {status.failed && "We couldn't finish adding you to a team you were invited to. "}
        {status.needsEmailLink > 0 && `${status.needsEmailLink === 1 ? "A team invitation is" : `${status.needsEmailLink} team invitations are`} waiting for you. To accept, sign in from the link in your invitation email, or get a new sign in link. `}
        {status.problems.map((p, i) => <span key={i}>An invitation couldn't be accepted: {p}. </span>)}
        {sent && <strong>{sent}</strong>}
      </span>
      <span style={{ display: "inline-flex", gap: 8 }}>
        {status.needsEmailLink > 0 && <button type="button" className="ba-btn primary sm" disabled={busy} onClick={sendLink}>{busy ? "Sending…" : "Email me a sign in link"}</button>}
        {status.failed && <button type="button" className="ba-btn sm" onClick={onRetry}>Try again</button>}
      </span>
    </div>
  );
}

function BusinessHome() {
  const [session, setSession] = useState(undefined);
  const [workspacesRaw, setWorkspaces] = useState(null);
  // The business last opened on this device, so a refresh stays in it. Only a convenience: the list of businesses
  // comes from the server, and an id that isn't in it is ignored.
  // A link from an email names its business (?business=<id>): that one opens, if this person belongs to it (the list
  // below decides; any other id is ignored). The parameter is then taken out of the address. The id is also kept on
  // this device for 30 minutes, so it survives signing in first (Google and SSO come back to /app without it, and a
  // sign in link may open in a new tab); it is cleared once the person's businesses have loaded.
  // This tab's own link always wins over the device hint, which another tab may have written since.
  const [linkedHere] = useState(() => {
    const fromLink = new URLSearchParams(window.location.search).get("business");
    if (!fromLink || !/^[0-9a-f-]{36}$/i.test(fromLink)) return null;
    const url = new URL(window.location.href); url.searchParams.delete("business");
    window.history.replaceState(window.history.state, "", url.pathname + url.search + url.hash);
    rememberLinkBusiness(fromLink.toLowerCase());
    return fromLink.toLowerCase();
  });
  const [selectedId, setSelectedIdRaw] = useState(() => {
    if (linkedHere) return linkedHere;
    const pending = linkBusiness();
    if (pending) return pending;
    try { return localStorage.getItem(LAST_BUSINESS); } catch { return null; }
  });
  // Read once at the start: the business this tab was opened for (its own link, or the hint from before signing in).
  // Used by the first load of the businesses only; after that the person's own choice stands.
  const [initialOpenedFor] = useState(() => linkedHere ?? linkBusiness());
  const openedFor = useRef(initialOpenedFor);
  const setSelectedId = (next) => setSelectedIdRaw((current) => {
    const id = typeof next === "function" ? next(current) : next;
    try { if (id) localStorage.setItem(LAST_BUSINESS, id); } catch { /* private mode */ }
    return id;
  });
  const [error, setError] = useState("");
  const [signOutError, setSignOutError] = useState("");
  const [isAdminRaw, setIsAdmin] = useState(false);
  const [invitesRaw, setInvites] = useState(null);
  // Whose list, invitations and admin answer are held: shown only while that person is the one signed in, so when
  // another account signs in over this one (no signed out session in between), not even one render shows the
  // previous person's businesses.
  const userId = session?.user?.id ?? null;
  const userRef = useRef(userId);
  userRef.current = userId;
  const [heldFor, setHeldFor] = useState(null);
  const heldRef = useRef(null);
  const mine = heldFor === userId;
  const workspaces = mine ? workspacesRaw : null;
  const isAdmin = mine ? isAdminRaw : false;
  const invites = mine ? invitesRaw : null;

  // Only the latest read writes: a read that a newer one replaced never sets the error, the list or the invitations.
  const [reads] = useState(latestOnly);
  // Reads in a row that couldn't be made while a list is on screen: the list stays, and it is tried again by itself.
  const [listFails, setListFails] = useState(0);
  const [planFails, setPlanFails] = useState(0);
  const [round, setRound] = useState(0);
  const listRef = useRef(null);
  listRef.current = workspaces;
  const loadWorkspaces = useCallback(async () => {
    const read = reads.start();
    const forUser = userRef.current;
    const stillLatest = () => reads.isCurrent(read) && userRef.current === forUser;
    if (heldRef.current !== forUser) {   // a different person: start empty
      heldRef.current = forUser;
      setWorkspaces(null); setInvites(null); setIsAdmin(false); setHeldFor(forUser); setListFails(0); setPlanFails(0);
    }
    // a first read or a retry shows Loading until it ends, never the empty state; a reload inside the app keeps it
    setError("");
    setWorkspaces((list) => (list?.length ? list : null));
    // Activates any invitation this person hasn't accepted yet (safe to repeat); problems are shown, not hidden.
    let invited;
    try { invited = await acceptInvitations(); }
    catch (err) { console.error("Accepting invitations failed:", err); invited = { accepted: 0, needsEmailLink: 0, problems: [], failed: true }; }
    if (!stillLatest()) return;
    if (!(invited.failed && listRef.current?.length)) setInvites(invited);   // behind an open workspace a lost request changes nothing

    const { data: answer, error: loadError, status } = await supabase.rpc("zella_my_workspaces");
    if (!stillLatest()) return;
    const data = workspaceList(answer)?.map((w) => ({ ...w, user_id: forUser }));   // whose work is whose (D-231)
    if (loadError || !data) {
      // the technical detail stays in the console; the screen says what happened and offers Try again
      console.error("Loading workspaces failed:", loadError ?? "no list in the answer");
      // couldn't be read while the workspace is open: it stays, with what was typed in it. A refusal closes it.
      if (listRef.current?.length && (loadError ? couldNotLoad(loadError, status) : true)) { setListFails((n) => n + 1); return; }
      setListFails(0);
      setError(loadError?.message || "no list");
      setWorkspaces([]);
      return;
    }
    if (!data.length) {
      // A Zella Voice admin without a business of their own belongs in the admin dashboard.
      const { data: admin } = await supabase.rpc("is_platform_admin");
      if (!stillLatest()) return;
      setIsAdmin(admin === true);
    }
    setError("");
    setListFails(0);
    setRound((n) => n + 1);
    setWorkspaces((held) => (JSON.stringify(held) === JSON.stringify(data) ? held : data));
    const linked = openedFor.current;
    openedFor.current = null;
    if (linked && linkBusiness() === linked) forgetLinkBusiness();   // leave another tab's newer hint alone
    setSelectedId((current) => {
      const want = linked ?? current;
      if ((data ?? []).some((w) => w.id === want)) return want;
      return (data ?? []).some((w) => w.id === current) ? current : data?.[0]?.id ?? null;
    });
  }, [reads]);

  useEffect(() => {
    let active = true;
    supabase.auth.getSession().then(({ data }) => active && setSession(data.session));
    const { data: listener } = supabase.auth.onAuthStateChange((_event, next) => setSession(next));
    return () => {
      active = false;
      listener.subscription.unsubscribe();
    };
  }, []);

  const mfa = useMfaGate(session);

  useEffect(() => {
    if (session && mfa.state === "ok") loadWorkspaces();
    else if (session && !gateIsOpen(mfa.state)) reads.invalidate();   // a new person still being checked: no older read may write
    else if (!session) {
      // signed out: a read still in flight for the old session must not write its list or error afterwards
      reads.invalidate();
      setError("");
      setWorkspaces(null);
    }
  }, [session, userId, mfa.state, loadWorkspaces, reads]);

  // The businesses, or the plan, couldn't be read behind the open workspace: try again by itself, less often as it goes on.
  const signedInOk = Boolean(session) && mfa.state === "ok";
  const readFails = Math.max(listFails, planFails);
  useEffect(() => {
    if (!readFails || !signedInOk) return undefined;
    const timer = setTimeout(loadWorkspaces, retryDelay(readFails));
    return () => clearTimeout(timer);
  }, [readFails, signedInOk, loadWorkspaces]);
  const planRead = useCallback((failed) => setPlanFails((n) => (failed ? n + 1 : 0)), []);

  // Signs out. If the server can't be reached, the session is still cleared on this device; if even that fails, the
  // person is told, and the screen does not claim they are signed out.
  async function signOut() {
    setSignOutError("");
    let failed = false;
    try { const { error: e } = await supabase.auth.signOut(); if (e) failed = true; } catch { failed = true; }
    if (failed) {
      try { const { error: e } = await supabase.auth.signOut({ scope: "local" }); if (e) throw e; }
      catch {
        setSignOutError("We couldn't sign you out. Your session may still be active on this device. Check your connection and try again.");
        return false;
      }
    }
    reads.invalidate();
    setError("");
    setWorkspaces(null);
  }

  if (session === undefined) return <Loading text="Loading…" />;
  if (!session) return <BusinessSignIn />;
  if (mfa.state === "checking") return <Loading text="Loading…" />;
  if (mfa.state === "needs_code") return <MfaCodeCard email={session.user.email} onDone={mfa.recheck} />;
  if (mfa.state === "error") return (
    <main className="ba-auth">
      <section className="ba-auth-card" role="alert">
        <h1>Couldn't verify sign in</h1>
        <p className="ba-auth-description">Your sign in security check failed. Try again to open your workspace.</p>
        <button type="button" className="ba-btn primary block" onClick={mfa.recheck}>Try again</button>
        <button type="button" className="ba-btn block" onClick={signOut}>Sign out</button>
        {signOutError && <p className="ba-error" role="alert">{signOutError}</p>}
      </section>
    </main>
  );
  const screen = workspaceScreen({ workspaces, failed: Boolean(error) });
  if (screen === "loading") return <Loading text="Loading your workspace…" />;

  if (screen !== "app") {
    return (
      <main className="ba-auth">
        <section className="ba-auth-card">
          <div className="ba-brand">
            <div className="ba-logo">Z</div>
            <div className="ba-brand-name">Zella Voice</div>
          </div>
          <h1>{error ? "Your workspace didn't load" : isAdmin ? "You're a Zella Voice admin" : "No workspace yet"}</h1>
          <p className="ba-auth-description">
            {error
              ? "We couldn't load your workspace. Check your connection and try again."
              : isAdmin
                ? `${session.user.email} manages Zella Voice from the admin dashboard and isn't linked to a business here.`
                : `${session.user.email} isn't linked to a Zella Voice business yet. If you were invited, open the link in your invitation email first, or ask the Zella Voice team to resend it.`}
          </p>
          <InviteBanner status={invites} email={session.user.email} onRetry={loadWorkspaces} />
          {error && <button type="button" className="ba-btn primary block" onClick={loadWorkspaces}>Try again</button>}
          {isAdmin && <a className="ba-btn primary block" href="/">Open the admin dashboard</a>}
          <button type="button" className="ba-btn block" onClick={signOut}>Sign out</button>
          {signOutError && <p className="ba-error" role="alert">{signOutError}</p>}
        </section>
      </main>
    );
  }

  const workspace = workspaces.find((w) => w.id === selectedId) ?? workspaces[0];
  if (workspace.cancelled_at || workspace.suspended_at) return <Blocked workspace={workspace} onSignOut={signOut} signOutError={signOutError} />;

  return (
    <WebCrmGate workspace={workspace} workspaces={workspaces} onSwitch={setSelectedId} onSignOut={signOut} signOutError={signOutError} round={round} onFail={planRead}>
    <Workspace
      key={workspace.id}
      workspace={workspace}
      workspaces={workspaces}
      onSwitch={setSelectedId}
      email={session.user.email}
      userId={session.user.id}
      fallbackName={session.user.user_metadata?.full_name ?? session.user.user_metadata?.name ?? ""}
      onSignOut={signOut}
      signOutError={signOutError}
      onReload={loadWorkspaces}
      invites={invites}
      checkFailing={mfa.fails >= AFTER || readFails >= AFTER}
      onCheckAgain={() => { if (mfa.state === "ok") loadWorkspaces(); else mfa.recheck(); }}
    />
    </WebCrmGate>
  );
}

// Look-only preview of the workspace without signing in. It exists only
// while running locally (npm run dev) and is removed from production builds.
// It has no data and cannot save anything, because there is no signed-in user.
const LAST_BUSINESS = "zella.lastBusiness";
// The business named by an email link, kept across signing in (BusinessHome). Only a hint: the server's list decides.
const LINK_BUSINESS = "zella.linkBusiness";
const LINK_BUSINESS_MS = 30 * 60 * 1000;
function rememberLinkBusiness(id) {
  try { localStorage.setItem(LINK_BUSINESS, JSON.stringify({ id, at: Date.now() })); } catch { /* private mode: the link still opens it now */ }
}
function linkBusiness() {
  try {
    const v = JSON.parse(localStorage.getItem(LINK_BUSINESS) ?? "null");
    return v && typeof v.id === "string" && /^[0-9a-f-]{36}$/.test(v.id) && Date.now() - Number(v.at) < LINK_BUSINESS_MS ? v.id : null;
  } catch { return null; }
}
function forgetLinkBusiness() {
  try { localStorage.removeItem(LINK_BUSINESS); } catch { /* nothing to clear */ }
}

const PREVIEW_WORKSPACE = {
  // A real-shaped UUID that matches no business. Queries return nothing instead
  // of failing with: invalid input syntax for type uuid: "preview".
  id: "00000000-0000-0000-0000-000000000000",
  name: "Bright Smile Dental",
  timezone: "America/New_York",
  industry: "Dental clinic",
  role: "owner",
  is_active: true,
  onboarding_status: "active",
  suspended_at: null,
  cancel_at: null,
  cancelled_at: null,
  terminology: {
    customer: "Patient", customers: "Patients", appointment: "Appointment",
    appointments: "Appointments", staff: "Dentist", staff_plural: "Dentists",
  },
  modules: ["ai-receptionist", "automations", "calendar", "calls", "sms", "email"],
  receptionist: { name: RECEPTIONIST, status: "active" },
  phone_connected: true,
  voice_connected: true,
};

// Development preview only (never in a production build): the menu comes from this sample instead of the database.
const PREVIEW_NAV = {
  role: "owner", configured: true, industry: { slug: "dental", name: "Dental clinic" }, operations_label: "Clinic operations",
  modules: PREVIEW_WORKSPACE.modules.map((slug) => ({ slug, enabled: true, available: true })), location: "New York, US", logo_url: null, phone: null,
};

function Preview() {
  return (
    <Workspace
      workspace={PREVIEW_WORKSPACE}
      workspaces={[PREVIEW_WORKSPACE]}
      onSwitch={() => {}}
      email="preview@zellavoice.com"
      base="/app/preview"
      onSignOut={() => { window.location.href = "/app"; }}
      onReload={() => {}}
      navPreview={PREVIEW_NAV}
    />
  );
}

// The owner onboarding journey, loaded only when it is opened (web/src/onboarding/).
const OwnerOnboarding = lazy(() => import("./onboarding/OwnerOnboarding"));
// /pay and the emailed Pay now link /pay/invoice/<id>: redirects into the CRM's own payment pages (web/src/billing/PayPage.jsx).
const PayPage = lazy(() => import("./billing/PayPage"));
// Paying an invoice or buying a pack: its own page inside the CRM shell (owner, 27 Nov 2026), loaded when opened.
const BillingPayRoute = lazy(() => import("./billing/BillingPayRoute"));
const RenewPlanPage = lazy(() => import("./billing/RenewPlanPage.jsx"));
// For an owner who left the journey part way: a way back to the same step. Shows nothing until the server says so.
const OnboardingResumeBanner = lazy(() => import("./onboarding/ResumeBanner"));

export default function BusinessApp() {
  const path = window.location.pathname;
  if (/^\/welcome\/setup\/?$/.test(path)) return <Suspense fallback={<Loading text="Loading…" />}><OwnerOnboarding /></Suspense>;
  if (/^\/pay(\/|$)/.test(path)) return <Suspense fallback={<Loading text="Loading…" />}><PayPage /></Suspense>;
  if (path.startsWith("/welcome")) return <Welcome />;
  if (import.meta.env.DEV && path.startsWith("/app/preview")) return <Preview />;
  return <BusinessHome />;
}
