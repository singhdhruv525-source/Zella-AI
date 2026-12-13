import { useCallback, useEffect, useState } from "react";
import { ZellaLoader } from "./ui/ZellaLoader";
import "./OwnerPages.css";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Icon } from "./BusinessUI";
import { Pill } from "./OwnerOverview";
import { vitalTiles } from "./business/vitals";
import IndustryArt from "./admin/spaces/IndustryArt.jsx";
import LiveLight from "./admin/spaces/LiveLight.jsx";
import { displayIdentity } from "./admin/spaces/identity.js";
import { JourneyBar, NextStep } from "./admin/spaces/BusinessPreview.jsx";
import { checksOf, journeyOf, nextStepOf, statusOf } from "./business/journey.js";
import { billingHint, groupedTabs, sectionHints } from "./business/sections.js";
import { businessState, formatDate, formatDateTime, setupDone as isSetupDone } from "./ownerFormat";
import { friendlyError, rpc, useLoad } from "./admin/adminOps";
import { DAYS } from "./business/shared";
import { DEFAULT_TAB, DETAIL_TABS } from "./business/tabs";
import OverviewTab from "./business/OverviewTab";
import ConfigurationTab from "./business/ConfigurationTab";
import PeopleTab from "./business/PeopleTab";
import ReceptionistTab from "./business/ReceptionistTab";
import PhoneTab from "./business/PhoneTab";
import AutomationsTab from "./business/AutomationsTab";
import CallsTab from "./business/CallsTab";
import ActivityTab from "./business/ActivityTab";
import BillingTab from "./business/BillingTab";
import SupportTab from "./business/SupportTab";
import LocationsTab from "./business/LocationsTab";
import LocationClose from "./business/LocationClose";
import { useLocations } from "./business/locationsApi";
import { railHint, showLocations } from "./business/locations.js";
import "./business/businessDetail.css";
import { CloseButton, Popup, Saving } from "./ui/Popup";
import { Alert, BeforeAfter, Field, Tag, What } from "./ui/PopupParts";
import TopTabs from "./ui/TopTabs";
import { inviteEmailsLive as switchOf, ownerResendBody, ownerResendNext } from "./copy/inviteOutcome";

const TAB_COMPONENTS = {
  overview: OverviewTab, billing: BillingTab, support: SupportTab, configuration: ConfigurationTab, people: PeopleTab, receptionist: ReceptionistTab,
  phone: PhoneTab, automations: AutomationsTab, calls: CallsTab, activity: ActivityTab, locations: LocationsTab,
};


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
  const tab = routeTab ?? ownTab;
  const setTab = onTab ?? setOwnTab;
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

  const load = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      setData(await callOwnerFunction("business_detail", { businessId }));
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setLoading(false);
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
  const state = businessState(b);
  const heroId = displayIdentity({ identity: data.industryIdentity });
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
  const tabs = DETAIL_TABS.filter((t) => (t.slug !== "activity" || (can("audit.view") && data.activityAllowed === true))
    && (t.slug !== "locations" || locationsShown));
  // what each section is missing (shown beside its tab)
  const hints = sectionHints(data);
  const locHint = railHint(locs.allowance, locs.list?.items);
  if (locHint) hints.locations = locHint.text;
  const billHint = billingHint(billRead.data ?? (billRead.loading ? lastBill : null), billRead);
  if (billHint) hints.billing = billHint.text;
  const shown = tabs.some((t) => t.slug === tab) ? tab : DEFAULT_TAB;
  const Panel = TAB_COMPONENTS[shown] ?? OverviewTab;
  // every way into setup from this page asks first for a live business (the header, the tabs and the Edit buttons alike);
  // step: the wizard step to open (wizardProgress.js), or none for where setup resumes
  // the same journey and next step as the Businesses desk's preview (journey.js, from the server's checks)
  const checks = checksOf(data);
  const nextStep = nextStepOf(checks.rows, checks.live, checks);
  // one honest status: coral Live only when every check is done and the AI receptionist answers
  const status = statusOf(checks, r?.status);
  const openSetup = (id = b.id, step = null) => {
    setSetupStep(step);
    if (isLive) setPending("editLive"); else onOpenSetup(id, step);
  };
  // An Edit button for a card: it opens that card's setup step. Only once setup is finished (before that, Continue setup
  // in the header walks through the steps in order), never on a canceled business, and only with businesses.manage.
  const edit = (step, text = "Edit") => (canManage && !isCancelled && setupDone
    ? <button type="button" className="owner-secondary-button op-small" onClick={() => openSetup(b.id, step)}>{text}</button>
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
    emailsOffOpen, setEmailsOffOpen,
  };
  // closing a location is a full page flow (SEC-18, UX-6), in place of the business page
  if (shown === "locations" && locId && locAction === "close") {
    // keyed by the location: a new location starts the flow afresh, so no preview, clash choice or step from another
    // location (L2 to L3 and back to L2 while a preview loads) ever comes back (UX-1)
    return <LocationClose key={locId} businessId={businessId} locs={locs} locationId={locId} term={term} canManage={canManage}
      onBack={() => goLocation(locId)} onClosed={(text) => { setLocNotice(text); goLocation(null); locs.reload(); }} />;
  }

  return (
    <section className="owner-page bd-page">
      {/* The business page (owner decision MA6, the approved top tabs mock-up): a header band in the industry's colors
          with the business, its status and the page's actions, then one pinned row of the sections grouped as Run it,
          Set up, Money and support; the open section gets the full width. Compact on scroll or on a phone, Edit setup
          and Refresh move into Manage. */}
      <TopTabs
        tint="ind"
        tintStyle={{ "--zt-t": heroId.tint, "--zt-k": heroId.ink, "--zt-d": heroId.deep }}
        label={b.name}
        back={{ label: "Businesses", onClick: onBack }}
        mark={<IndustryArt identity={displayIdentity({ identity: data.industryIdentity })} className="zt-art" />}
        eyebrow={`${data.industryName ?? ""}${b.city ? `, ${b.city}` : ""}`}
        title={b.name}
        chips={[
          status?.tone === "live" ? <LiveLight key="status" live label={status.label} /> : status ? <Pill key="status" tone={status.tone}>{status.label}</Pill> : <Pill key="status" tone={state.tone}>{state.label}</Pill>,
          <Pill key="workspace" tone={b.is_active ? "success" : "neutral"}>Workspace {b.is_active ? "active" : "inactive"}</Pill>,
          <Pill key="receptionist" tone={r.status === "active" ? "success" : "neutral"}>AI receptionist {r.status === "active" ? "live" : "off"}</Pill>,
        ]}
        actions={[
          // BIZ-06: setup can't be finished while suspended (the server refuses too). COM-04 option B: on a live
          // business, changes reach the next call, so the admin confirms first.
          // secondary: the screen's one primary action is the next step card (design review, UX-7)
          !isCancelled && canManage && {
            key: "setup", fold: "compact",
            menu: isSuspended && !setupDone ? null : { label: setupDone ? "Edit setup" : "Continue setup", detail: "Opens this business's setup.", run: () => openSetup() },
            node: (
              <button type="button" className="owner-secondary-button" disabled={isSuspended && !setupDone}
                title={isSuspended && !setupDone ? "Reactivate the business before finishing setup" : undefined}
                onClick={() => openSetup()}>
                {setupDone ? "Edit setup" : "Continue setup"}
              </button>
            ),
          },
          {
            key: "refresh", fold: "phone",
            menu: loading ? null : { label: "Refresh", detail: "Loads this business again.", run: () => { load(); locs.reload(); billRead.reload(); } },
            node: (
              <button type="button" className="owner-secondary-button" onClick={() => { load(); locs.reload(); billRead.reload(); }} disabled={loading}>
                {loading ? "Loading…" : <><Icon name="refresh" size="sm" />Refresh</>}
              </button>
            ),
          },
        ].filter(Boolean)}
        menu={{ items: manageItems, disabled: busy }}
        // Sections (WAI-ARIA tabs): Left, Right, Home and End move between them, one tab stop, each panel labelled by
        // its tab. The group names are only visual; each tab's name carries what's missing ("People, No owner").
        tabs={{
          label: "Business sections", idPrefix: "bd", current: shown, onSelect: (slug) => setTab(slug), controls: (slug) => `bd-panel-${slug}`,
          groups: groupedTabs(tabs).map((g) => ({
            key: g.key, label: g.label,
            tabs: g.tabs.map((t) => ({ key: t.slug, label: t.label, hint: hints[t.slug], quiet: (t.slug === "locations" && locHint?.tone === "quiet") || (t.slug === "billing" && billHint?.tone === "quiet"),
              tone: t.slug === "billing" ? billHint?.tone : undefined })),
          })),
        }}
      />

      <div className="sp-bmain">
      {/* Locations starts with its own header card (approved mock-up) */}
      {shown !== "locations" && <div className="sp-bpage-head">
        <h2 className="sp-bpage-title">{tabs.find((t) => t.slug === shown)?.label}</h2>
        {/* the Billing tab is about money only; its setup progress moved to the business Overview (owner decision AA37) */}
        {shown !== "billing" && <JourneyBar steps={journeyOf(checks.rows, checks.live)} />}
      </div>}
      {shown === "overview" && (
        <>
          {!isCancelled && (
            <NextStep step={nextStep} canManage={canManage} noOpen
              onDo={() => (nextStep.action.tab ? setTab(nextStep.action.tab) : nextStep.action.setup ? openSetup() : null)} />
          )}
      <dl className="bd-vitals">
        {vitalTiles(data).map((t) => (
          <div key={t.label} className={`bd-vital${t.tone ? ` bd-vital--${t.tone}` : ""}`}>
            <dt>{t.label}</dt>
            <dd>
              <strong>{t.value}</strong>
              {typeof t.progress === "number" && (
                <span className="bd-vital-bar" role="progressbar" aria-label="Go live checks done" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(t.progress * 100)}>
                  <span style={{ width: `${Math.round(t.progress * 100)}%` }} />
                </span>
              )}
              {t.note && <span className="bd-vital-note">{t.note}</span>}
            </dd>
          </div>
        ))}
      </dl>
        </>
      )}
      {shown !== "overview" && shown !== "locations" && shown !== "billing" && !isCancelled && nextStep.action.tab !== shown && (
        <p className="sp-bpage-next">Next for this business: <b>{nextStep.title}</b>. {nextStep.note}.</p>
      )}
      {!isCancelled && canManage && isSuspended && !setupDone && (
        <p className="op-muted bd-hint">Continue setup is off while this business is suspended. Reactivate it first.</p>
      )}

      {notice && <div className="ic-notice" role="status">{notice}</div>}
      {error && <div className="owner-form-error op-gap">{error}</div>}

      {isSuspended && !isCancelled && (
        <div className="ic-warning op-gap">
          <span>
            Suspended {formatDateTime(b.suspended_at)}{b.suspension_reason ? `: ${b.suspension_reason}` : ""}.
            The workspace, AI receptionist and automations are stopped.
          </span>
          {canLifecycle && (
            <div>
              <button type="button" className="owner-primary-button op-small" onClick={() => setPending("reactivate")} disabled={busy}>
                Reactivate
              </button>
            </div>
          )}
        </div>
      )}
      {b.cancel_at && !isCancelled && (
        <div className="ic-warning op-gap">
          <span>
            Cancels on {formatDate(b.cancel_at)}{b.cancellation_reason ? `: ${b.cancellation_reason}` : ""}.
            Everything keeps working until then.
          </span>
          {canLifecycle && (
            <div>
              <button type="button" className="owner-secondary-button op-small" onClick={() => setPending("undo")} disabled={busy}>
                Undo cancellation
              </button>
            </div>
          )}
        </div>
      )}
      {isCancelled && (
        <div className="wiz-note op-gap">
          Canceled on {formatDate(b.cancelled_at)}{b.cancellation_reason ? `: ${b.cancellation_reason}` : ""}.
          Its workspace, AI receptionist and automations are off. Under the retention policy, its data is deleted 30 days after cancellation.
        </div>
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
      </div>
    </section>
  );
}
