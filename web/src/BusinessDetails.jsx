import { useCallback, useEffect, useRef, useState } from "react";
import { ZellaLoader } from "./ui/ZellaLoader";
import "./OwnerPages.css";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Icon } from "./BusinessUI";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";
import { displayIdentity, industryIcon } from "./admin/spaces/identity.js";
import { checksOf } from "./business/journey.js";
import { billingHint, sectionHints } from "./business/sections.js";
import { headerView, tabRow } from "./business/header.js";
import BusinessHeader from "./business/BusinessHeader.jsx";
import { formatDate, formatDateTime, setupDone as isSetupDone } from "./ownerFormat";
import { friendlyError, rpc, useLoad } from "./admin/adminOps";
import { DAYS } from "./business/shared";
import { DEFAULT_TAB, DETAIL_TABS, tabOf } from "./business/tabs";
import OverviewTab from "./business/OverviewTab";
import ConfigurationTab from "./business/ConfigurationTab";
import PeopleTab from "./business/PeopleTab";
import ReceptionistTab from "./business/ReceptionistTab";
import PhoneTab from "./business/PhoneTab";
import AutomationsTab from "./business/AutomationsTab";
import CallsTab from "./business/CallsTab";
import ActivityTab from "./business/ActivityTab";
import BillingTab from "./business/BillingTab";
import LocationsTab from "./business/LocationsTab";
import LocationClose from "./business/LocationClose";
import { useLocations } from "./business/locationsApi";
import { railHint, showLocations } from "./business/locations.js";
import "./business/businessDetail.css";
import { CloseButton, Popup, Saving } from "./ui/Popup";
import { Alert, BeforeAfter, Field, Tag, What } from "./ui/PopupParts";
import { inviteEmailsLive as switchOf, ownerResendBody, ownerResendNext } from "./copy/inviteOutcome";

const TAB_COMPONENTS = {
  overview: OverviewTab, billing: BillingTab, configuration: ConfigurationTab, people: PeopleTab, receptionist: ReceptionistTab,
  phone: PhoneTab, automations: AutomationsTab, calls: CallsTab, activity: ActivityTab, locations: LocationsTab,
};

// The page's notices under the header card, kit styled: what happened (role status) or what went wrong (role alert),
// always in words; the tone only supports them (UX-14).
const BANNER_TONES = {
  success: "tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)]",
  warning: "tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]",
  danger: "tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]",
  info: "tw:border-border tw:bg-[var(--zella-alt)]",
};
const BANNER_ICONS = { success: "check_circle", warning: "warning", danger: "error", info: "info" };
function Banner({ tone = "info", alert = false, children, action }) {
  return (
    <div role={alert ? "alert" : "status"} className={cn("zv tw:flex tw:flex-wrap tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-4 tw:py-3 tw:text-sm tw:text-foreground", BANNER_TONES[tone])}>
      <Icon name={BANNER_ICONS[tone]} size="sm" />
      <div className="tw:min-w-0 tw:flex-[1_1_240px]">{children}</div>
      {action}
    </div>
  );
}


// can(permission): what the signed in admin may do (hasPermission in adminPermissions.js). Write buttons show only with
// businesses.manage (setup, documents, invitations, size, modules, record types) or businesses.lifecycle (suspend,
// reactivate, cancel); the server checks the same permission again. Without it, nothing is offered (fails closed).
// tab: the tab slug from the address (business/tabs.js); onTab(slug) changes the address. Without them (an older
// shell) the page keeps its own tab.
// locationId and locationAction: one location or its close flow from the address (/businesses/<id>/locations/<id>[/close]);
// onLocation(id, action) changes it. Locations shows only when the server says this business can have more than one.
export default function BusinessDetails({ businessId, onBack, onOpenSetup, can = () => false, tab: routeTab, onTab, locationId = null, locationAction = null, onLocation }) {
  const canManage = can("businesses.manage");
  const canLifecycle = can("businesses.lifecycle");
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [ownTab, setOwnTab] = useState(DEFAULT_TAB);
  // an old address (/businesses/<id>/support) opens the tab that has it now (Activity and support, owner, 20 Dec 2026)
  const tab = tabOf(routeTab ?? ownTab);
  const setTab = onTab ?? setOwnTab;
  // the old address is put right too, so a copied link shows where the tab is now
  useEffect(() => { if (routeTab && onTab && tabOf(routeTab) !== routeTab) onTab(tabOf(routeTab)); }, [routeTab, onTab]);
  const [pending, setPending] = useState(null);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  // a failed business action shows inside its open pop-up, where the admin can correct the reason and try again
  const [actionError, setActionError] = useState("");
  const [notice, setNotice] = useState("");
  const [setupStep, setSetupStep] = useState(null);   // the step an Edit button asked for, kept while a live business confirms
  // the business's locations and allowance (database functions; read only, the server decides, NN-6)
  const locs = useLocations(businessId);
  // the Billing tab's badge reads what the Billing tab reads (zella_admin_business_billing), only for billing.view
  const canBilling = can("billing.view");
  const billRead = useLoad(() => (canBilling ? rpc("zella_admin_business_billing", { p_business_id: businessId, p_limit: 20, p_offset: 0 }) : Promise.resolve(null)), [businessId, canBilling]);
  // the last answer stays behind the badge while a refresh loads (useLoad clears it), so a warning doesn't blink away
  // kept with the business it was read for: another business's answer is never shown here
  const [lastRead, setLastRead] = useState({ id: null, data: null });
  if (billRead.data && (billRead.data !== lastRead.data || lastRead.id !== businessId)) setLastRead({ id: businessId, data: billRead.data });
  const lastBill = lastRead.id === businessId ? lastRead.data : null;
  // R6 (D-145): the invitation emails switch, so the People tab and its Send again pop-up say what will happen; a read
  // that fails leaves it unknown (null) and the words cover both cases
  const switchRead = useLoad(() => callOwnerFunction("live_switches"), [businessId]);
  const inviteEmailsLive = switchRead.error ? null : switchOf(switchRead.data);
  const [emailsOffOpen, setEmailsOffOpen] = useState(false);   // the "Invitation emails are off" pop-up (D-187)
  const [ownLocation, setOwnLocation] = useState({ id: null, action: null });
  const [locNotice, setLocNotice] = useState("");   // the Locations list's confirmation, kept across the close flow
  const locId = onLocation ? locationId : ownLocation.id;
  const locAction = onLocation ? locationAction : ownLocation.action;
  const goLocation = onLocation ?? ((id, action = null) => setOwnLocation({ id, action }));

  // only the newest read lands: a Refresh started before a save can't finish after it and put back the old answer
  // (CodeAnt on #804: a stale size would then make the next size save fail its expectedSize check)
  const loadSeq = useRef(0);
  const load = useCallback(async () => {
    const mine = ++loadSeq.current;
    setLoading(true);
    setError("");
    try {
      const answer = await callOwnerFunction("business_detail", { businessId });
      if (mine === loadSeq.current) setData(answer);
    } catch (err) {
      // the page keeps its last answer under the error; a fresh copy of it still makes the cards with their own
      // reads (Recent calls, staff notes: reloadWith) read again, as a Refresh asks (CodeAnt on #804)
      if (mine === loadSeq.current) { setError(friendlyError(err)); setData((d) => (d ? { ...d } : d)); }
    } finally {
      if (mine === loadSeq.current) setLoading(false);
    }
  }, [businessId]);

  useEffect(() => {
    load();
  }, [load]);


  async function runAction(action, success) {
    setBusy(true);
    setError("");
    setActionError("");
    setNotice("");
    try {
      const result = await callOwnerFunction(action, { businessId, reason });
      // BIZ-17: the change happened, but its audit row didn't save; the team was alerted
      setNotice(success(result) + (result?.auditWarning ? ` ${result.auditWarning}` : ""));
      setPending(null);
      setReason("");
      await load();
    } catch (err) {
      setActionError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }

  if (loading && !data) {
    return <section className="owner-page"><ZellaLoader size="page" label="Loading business" /></section>;
  }

  if (error && !data) {
    return (
      <section className="owner-page">
        <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Businesses</button>
        <div className="owner-form-error">This business didn't load. {error}</div>
        <button type="button" className="owner-secondary-button op-gap-top" onClick={load}>Try again</button>
      </section>
    );
  }

  const b = data.business;
  const setupData = b.setup_data || {};
  const r = data.receptionist;
  const kb = r.knowledgeBase || {};
  const esc = r.escalationRules || {};
  const voice = r.voiceConfig || {};
  const terms = data.terminology;
  const invitation = data.invitation;
  const phone = setupData.integrations?.phone;
  const enabledModules = data.modules.filter((m) => m.enabled);
  const enabledAutomations = data.automations.filter((a) => a.status !== "disabled");
  const setupDone = isSetupDone(b.onboarding_status);   // the same rule as the Businesses list (BIZ-24)
  const isCancelled = Boolean(b.cancelled_at);
  const isSuspended = Boolean(b.suspended_at);
  const isLive = b.onboarding_status === "active" && !isSuspended && !isCancelled;
  const stateNow = isCancelled ? "Canceled" : isSuspended ? "Suspended" : isLive ? "Live" : "Not live";

  const ACTIONS = {
    suspend: {
      title: "Suspend this business now?",
      body: "The workspace, AI receptionist and running automations stop immediately. Reactivating starts again what was running before.",
      what: [["call", "The AI receptionist stops answering at once"], ["bolt", "Running automations stop"], ["desktop_access_disabled", "The workspace stops"], ["play_circle", "Reactivating starts again what was running before"]],
      before: ["Business", stateNow, "Suspended"],
      button: "Suspend now",
      danger: true,
      reason: true,
      run: () => runAction("business_suspend", () => `${b.name} is suspended.`),
    },
    reactivate: {
      title: "Reactivate this business?",
      body: "Everything that was running before the suspension starts again.",
      button: "Reactivate",
      run: () => runAction("business_reactivate", () => `${b.name} is active again.`),
    },
    cancel: {
      title: "Cancel this business's membership?",
      body: "Nothing changes until the end of their current month. Zella Voice emails the owner a link to keep their plan, and this page shows whether the email was sent. If they don't, on that date the workspace is deactivated, the AI receptionist is turned off, automations stop and any subscription is canceled. You can undo this until then.",
      button: "Cancel at end of month",
      what: [["event", "Nothing changes until the end of their current month"], ["mail", "Zella Voice emails the owner a link to keep their plan; this page shows whether the email was sent"],
        ["power_settings_new", "If they don't, on that date the workspace, the AI receptionist, automations and any subscription stop"], ["undo", "You can undo this until then"]],
      danger: true,
      reason: true,
      run: () => runAction("business_cancel", (r) =>
        `${b.name} will be canceled on ${formatDate(r.cancelAt)}. ` +
        // emailSent: the email workflow accepted the request (the send itself happens there)
        (r.emailSent
          ? `The "continue my plan" email was handed to the email service for ${invitation?.email ?? "the owner"}.`
          : `The owner wasn't emailed. ${r.emailError ? `${r.emailError} ` : ""}Tell them yourself before that date.`)
      ),
    },
    undo: {
      title: "Keep this business?",
      body: "The scheduled cancellation is removed and nothing will stop.",
      button: "Undo cancellation",
      run: () => runAction("business_undo_cancel", () => `Cancellation removed. ${b.name} will keep running.`),
    },
    editLive: {
      title: "Edit a live business?",
      body: "This business is live. What you save in setup, including the AI receptionist, applies from its next call.",
      button: "Open setup",
      run: () => { setPending(null); onOpenSetup(b.id, setupStep); },
    },
    resend: {
      // D-168: Send again. D-145: says what will happen when the page knows the invitation emails switch
      title: "Send the owner invitation again?",
      body: ownerResendBody(invitation?.email, inviteEmailsLive),
      button: "Send again",
      // the chip says what is live (designer on #704): the switch, not the business
      chip: inviteEmailsLive === true ? <Tag tone="on">Invitation emails on</Tag> : null,
      // a held answer (the switch read was unknown or stale) opens the off pop-up, as pressing Send again would (D-187)
      run: () => runAction("invitation_resend", (r) => {
        const next = ownerResendNext(r);
        if (next.popup) { setEmailsOffOpen(true); switchRead.reload?.(); return ""; }
        return next.notice;
      }),
    },
  };
  const action = pending ? ACTIONS[pending] : null;
  const telnyx = data.integrations.find(
    (i) => i.provider?.toLowerCase() === "telnyx" && i.status === "active"
  );
  const hoursSet = DAYS.some(([day]) => kb.hours?.[day]?.closed || kb.hours?.[day]?.open);
  const address = [b.address_line_1, b.address_line_2, b.city, b.state, b.postal_code, b.country]
    .filter(Boolean).join(", ");

  const term = (key) => terms.overrides?.[key] || terms.industry?.[key] || key;
  // BIZ-04: Activity only when this admin has audit.view now AND the server said so for this response (fails closed;
  // the server checks again on its own).
  // open on Locations while it is not known whether it applies (loading, or a first read that failed: shown with Try
  // again); only a read that answers removes it
  const locationsShown = showLocations(locs.allowance, locs.list) || (tab === "locations" && ["loading", "error"].includes(locs.status));
  // Activity and support shows for every admin: its support tickets are for anyone who may see the business; its
  // changes and support access only when activityAllowed (below)
  const tabs = DETAIL_TABS.filter((t) => t.slug !== "locations" || locationsShown);
  const activityAllowed = can("audit.view") && data.activityAllowed === true;
  // what each section is missing (shown beside its tab)
  const hints = sectionHints(data);
  const locHint = railHint(locs.allowance, locs.list?.items);
  if (locHint) hints.locations = locHint.text;
  const billHint = billingHint(billRead.data ?? (billRead.loading ? lastBill : null), billRead);
  if (billHint) hints.billing = billHint.text;
  const shown = tabs.some((t) => t.slug === tab) ? tab : DEFAULT_TAB;
  const Panel = TAB_COMPONENTS[shown] ?? OverviewTab;
  // the server's go live checks (journey.js, the same as the Businesses list and preview) and the header card's words:
  // one honest status (statusOf: Live only when every check is done and the AI receptionist answers), the line, the
  // facts and Edit setup (business/header.js)
  const checks = checksOf(data);
  const view = headerView(data, { canManage, canLifecycle });
  // the industry's picture and icon, in the Zella Voice palette (D-283)
  const identity = displayIdentity({ identity: data.industryIdentity });
  // the section tabs in one row; a hint is in the tab's name ("People, No owner") and shows as a dot
  const tabItems = tabRow(tabs, hints, { locations: locHint?.tone, billing: billHint?.tone });
  // every way into setup from this page asks first for a live business (the header, the tabs and the Edit buttons alike);
  // step: the wizard step to open (wizardProgress.js), or none for where setup resumes
  const openSetup = (id = b.id, step = null) => {
    setSetupStep(step);
    if (isLive) setPending("editLive"); else onOpenSetup(id, step);
  };
  // An Edit button for a card: it opens that card's setup step. Only once setup is finished (before that, Continue setup
  // in the header walks through the steps in order), never on a canceled business, and only with businesses.manage.
  // kit: the kit's small outline button, for the Overview's kit cards; the other tabs keep theirs.
  const edit = (step, text = "Edit", kit = false) => (canManage && !isCancelled && setupDone
    ? (kit
      ? <Button type="button" variant="outline" size="sm" onClick={() => openSetup(b.id, step)}>{text}</Button>
      : <button type="button" className="owner-secondary-button op-small" onClick={() => openSetup(b.id, step)}>{text}</button>)
    : null);
  // The header's Manage menu (businesses.lifecycle): the same confirm dialogs as before, now at the top of the page.
  const manageItems = !isCancelled && canLifecycle ? [
    isSuspended
      ? { key: "reactivate", label: "Reactivate", detail: "Start everything that was running before the suspension.", run: () => setPending("reactivate") }
      : { key: "suspend", label: "Suspend now", detail: "Stops the workspace, AI receptionist and automations at once, for example after a payment problem.", danger: true, run: () => setPending("suspend") },
    b.cancel_at
      ? { key: "undo", label: "Undo cancellation", detail: `Currently cancels on ${formatDate(b.cancel_at)}.`, run: () => setPending("undo") }
      : { key: "cancel", label: "Cancel at end of month", detail: "Keeps working until the end of their current month, then stops.", danger: true, run: () => setPending("cancel") },
  ] : [];
  const panelProps = {
    data, b, setupData, r, kb, esc, voice, terms, term, invitation, phone, enabledModules, enabledAutomations, isCancelled,
    isSuspended, canManage, canLifecycle, busy, setPending, onOpenSetup: openSetup, businessId, load, telnyx, hoursSet, address, setupDone, can, edit,
    locations: locs, locationId: locId, onLocation: (id) => goLocation(id), setTab, onCloseFlow: (id) => goLocation(id, "close"),
    locNotice, setLocNotice, inviteEmailsLive, switchOwner: switchRead.data?.approver === true,
    emailsOffOpen, setEmailsOffOpen, checks, phase: view.phase,
    // Latest activity on the Overview, and the changes and support access on Activity and support, show only with
    // audit.view and when the server said so for this response (BIZ-04; fails closed)
    activityShown: activityAllowed, activityAllowed,
  };
  const refresh = () => { load(); locs.reload(); billRead.reload(); switchRead.reload?.(); };
  // the header's "more" menu: Refresh, then the Manage items (businesses.lifecycle), each through its confirm dialog
  const menu = [{ key: "refresh", label: loading ? "Loading…" : "Refresh", detail: "Loads this business again.", disabled: loading, run: refresh }, ...manageItems];
  // closing a location is a full page flow (SEC-18, UX-6), in place of the business page
  if (shown === "locations" && locId && locAction === "close") {
    // keyed by the location: a new location starts the flow afresh, so no preview, clash choice or step from another
    // location (L2 to L3 and back to L2 while a preview loads) ever comes back (UX-1)
    return <LocationClose key={locId} businessId={businessId} locs={locs} locationId={locId} term={term} canManage={canManage}
      onBack={() => goLocation(locId)} onClosed={(text) => { setLocNotice(text); goLocation(null); locs.reload(); }} />;
  }

  return (
    <section className="owner-page zv tw:flex tw:flex-col tw:gap-4 tw:[&>*]:min-w-0 bd-page">
      {/* The business page (owner-approved mock-up, the kit's User Profile page): a header card with the business, its
          honest status, its facts and actions, and the row of section tabs along its bottom edge; then the page's
          notices; then the open section. */}
      <BusinessHeader name={b.name} view={view} icon={industryIcon(identity.art)} identity={identity}
        onBack={onBack} onEdit={() => openSetup()} menu={menu} busy={busy}
        tabs={tabItems} current={shown} onSelect={(slug) => setTab(slug)} />

      {!isCancelled && canManage && isSuspended && !setupDone && (
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Continue setup is off while this business is suspended. Reactivate it first.</p>
      )}
      {notice && <Banner tone="success">{notice}</Banner>}
      {error && <Banner tone="danger" alert>{error}</Banner>}

      {isSuspended && !isCancelled && (
        <Banner tone="danger" action={canLifecycle && (
          // while suspended, reactivating is the page's one main action (Edit setup steps back, UX-7)
          <Button type="button" size="sm" onClick={() => setPending("reactivate")} disabled={busy}>Reactivate</Button>
        )}>
          Suspended {formatDateTime(b.suspended_at)}{b.suspension_reason ? `: ${b.suspension_reason}` : ""}.
          The workspace, AI receptionist and automations are stopped.
        </Banner>
      )}
      {b.cancel_at && !isCancelled && (
        <Banner tone="warning" action={canLifecycle && (
          <Button type="button" variant="outline" size="sm" onClick={() => setPending("undo")} disabled={busy}>Undo cancellation</Button>
        )}>
          Cancels on {formatDate(b.cancel_at)}{b.cancellation_reason ? `: ${b.cancellation_reason}` : ""}.
          Everything keeps working until then.
        </Banner>
      )}
      {isCancelled && (
        <Banner tone="info">
          Canceled on {formatDate(b.cancelled_at)}{b.cancellation_reason ? `: ${b.cancellation_reason}` : ""}.
          Its workspace, AI receptionist and automations are off. Under the retention policy, its data is deleted 30 days after cancellation.
        </Banner>
      )}

      {/* a business action in a side panel (the pop-up system, owner decision MA3): what happens, an optional reason, then the
          action. Escape, Close and the scrim go back unless it is saving. */}
      {action && (
        <Popup size="narrow" tint={action.danger ? "biz" : "calm"} icon={action.danger ? "pause_circle" : "task_alt"} title={action.title} busy={busy}
          dirty={Boolean(reason.trim())} onClose={() => { setPending(null); setReason(""); setActionError(""); }}
          eyebrow={<span>{b.name}</span>}
          sub={action.chip ?? <Tag tone={isLive ? "on" : isSuspended ? "w" : ""}>{isCancelled ? "Canceled" : isSuspended ? "Suspended" : isLive ? "Live now" : "Not live"}</Tag>}
          footer={<>
            <CloseButton disabled={busy}>Go back</CloseButton>
            <span className="zp-sp" />
            <button type="button" className={action.danger ? "zp-btn danger" : "zp-btn"} onClick={action.run} disabled={busy}>{busy ? <Saving>Working</Saving> : action.button}</button>
          </>}>
          <What danger={action.danger} items={action.what ?? [[action.danger ? "warning" : "info", action.body]]} />
          {action.before && <BeforeAfter label={action.before[0]} now={action.before[1]} after={action.before[2]} danger />}
          {action.reason && (
            <Field label="Reason (optional)" icon="chat" hint="Kept in the audit log.">
              <textarea rows={2} value={reason} disabled={busy} onChange={(e) => setReason(e.target.value)} maxLength={500} placeholder="Who asked, and why" />
            </Field>
          )}
          {actionError && <Alert tone="d" title="Not done">{actionError}</Alert>}
        </Popup>
      )}

      {/* a panel for every tab (each tab's aria-controls has a target); only the open one is shown and mounted, so the
          others start no reads. The panel is a tab stop, so a panel with no controls can still be reached. */}
      {tabs.map((t) => (
        <div key={t.slug} role="tabpanel" id={`bd-panel-${t.slug}`} aria-labelledby={`bd-tab-${t.slug}`} tabIndex={0} hidden={t.slug !== shown}>
          {t.slug === shown && <Panel {...panelProps} />}
        </div>
      ))}
    </section>
  );
}
