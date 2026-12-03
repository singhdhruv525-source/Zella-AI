import { useCallback, useEffect, useRef, useState } from "react";
import "./OwnerPages.css";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Icon } from "./BusinessUI";
import { Pill } from "./OwnerOverview";
import { vitalTiles } from "./business/vitals";
import IndustryArt from "./admin/spaces/IndustryArt.jsx";
import LiveLight from "./admin/spaces/LiveLight.jsx";
import { identityOf } from "./admin/spaces/identity.js";
import { JourneyBar, NextStep } from "./admin/spaces/BusinessPreview.jsx";
import { checksOf, journeyOf, nextStepOf, statusOf } from "./business/journey.js";
import { sectionHints, tabRow } from "./business/sections.js";
import { verificationOf } from "./business/verification.js";
import VerificationPanel from "./business/VerificationPanel";
import { businessState, formatDate, formatDateTime, setupDone as isSetupDone } from "./ownerFormat";
import { friendlyError } from "./admin/adminOps";
import { DAYS, Empty } from "./business/shared";
import { DEFAULT_TAB, DETAIL_TABS, tabKeyTarget } from "./business/tabs";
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
import ManageMenu from "./business/ManageMenu";
import LocationsTab from "./business/LocationsTab";
import LocationClose from "./business/LocationClose";
import { useLocations } from "./business/locationsApi";
import { railHint, showLocations } from "./business/locations.js";
import "./business/businessDetail.css";
import { Popup, Saving } from "./ui/Popup";
import { BeforeAfter, Field, Tag, What } from "./ui/PopupParts";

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
  const tabRefs = useRef([]);
  // On a phone the tab row scrolls: keep the open tab in view (UI-34).
  useEffect(() => {
    document.getElementById(`bd-tab-${tab}`)?.scrollIntoView?.({ block: "nearest", inline: "nearest" });
  }, [tab, data]);
  const [pending, setPending] = useState(null);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [verifyOpen, setVerifyOpen] = useState(false);   // the Verification side panel (owner decision 3 Dec 2026)
  const [setupStep, setSetupStep] = useState(null);   // the step an Edit button asked for, kept while a live business confirms
  // the business's locations and allowance (database functions; read only, the server decides, NN-6)
  const locs = useLocations(businessId);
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
    setNotice("");
    try {
      const result = await callOwnerFunction(action, { businessId, reason });
      // BIZ-17: the change happened, but its audit row didn't save; the team was alerted
      setNotice(success(result) + (result?.auditWarning ? ` ${result.auditWarning}` : ""));
      setPending(null);
      setReason("");
      await load();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }

  if (loading && !data) {
    return <section className="owner-page"><Empty>Loading business…</Empty></section>;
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
  const heroId = identityOf({ identity: data.industryIdentity });
  const heroColors = { "--ind-tint": heroId.tint, "--ind-deep": heroId.deep, "--ind-ink": heroId.ink };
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
      title: "Resend the owner invitation?",
      body: `A new invitation email goes to ${invitation?.email ?? "the owner"}.`,
      button: "Resend invitation",
      run: () => runAction("invitation_resend", (r) =>
        r.invitationStatus === "sent"
          ? (r.existingAccount ? `${r.email} already has a Zella Voice account, so a sign in link was sent instead. Signing in through it adds this business.` : `Invitation resent to ${r.email}.`)
          : `The invitation wasn't sent. ${r.invitationError ?? "Try again."}`
      ),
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
  // while the server hasn't said (loading, or a first read that failed) the chosen Locations page stays, with its own
  // loading or error state and Try again; only a successful read that says no hides it (UX-1)
  const locationsShown = showLocations(locs.allowance, locs.list) || (tab === "locations" && (locs.status === "loading" || locs.status === "error"));
  const tabs = DETAIL_TABS.filter((t) => (t.slug !== "activity" || (can("audit.view") && data.activityAllowed === true))
    && (t.slug !== "locations" || locationsShown));
  // what each section is missing, then the tab row in its groups (keyboard moves through the tabs as shown)
  const hints = sectionHints(data);
  const locHint = railHint(locs.allowance, locs.list?.items);
  if (locHint) hints.locations = locHint.text;
  const row = tabRow(tabs, hints);
  const flat = row.flatMap((g) => g.tabs);
  // business and owner verification: one status word for the header's button (UX-14) and the panel's checklist
  const verification = verificationOf(data);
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
    locNotice, setLocNotice,
  };
  // closing a location is a full page flow (SEC-18, UX-6), in place of the business page
  if (shown === "locations" && locId && locAction === "close") {
    // keyed by the location: a new location starts the flow afresh, so no preview, clash choice or step from another
    // location (L2 to L3 and back to L2 while a preview loads) ever comes back (UX-1)
    return <LocationClose key={locId} businessId={businessId} locs={locs} locationId={locId} term={term} canManage={canManage}
      onBack={() => goLocation(locId)} onClosed={(text) => { setLocNotice(text); goLocation(null); locs.reload(); }} />;
  }

  return (
    <section className="owner-page">
      <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Businesses</button>

      {/* The business page (owner decision 3 Dec 2026, after the redesign of 1 Dec): no second sidebar. The header runs
          across the top with the business in its industry's colors, its status and actions and the Verification
          button at the top right; the sections are a row of tabs under it, grouped as Run it, Set up, Money and support;
          the open section's work uses the full width below. */}
      <header className="sp-bhead" style={heroColors}>
        <div className="sp-bhead-id">
          <IndustryArt identity={identityOf({ identity: data.industryIdentity })} className="sp-bhead-art" />
          <div className="owner-eyebrow">{data.industryName}{b.city ? `, ${b.city}` : ""}</div>
          <h1>{b.name}</h1>
        </div>
        {/* business and owner verification opens in the admin's side panel; the button says the status in words */}
        <button type="button" className="owner-secondary-button sp-bhead-verify" aria-haspopup="dialog"
          onClick={() => setVerifyOpen(true)}>
          <Icon name="verified_user" size="sm" /><span>Verification</span><Pill tone={verification.tone}>{verification.word}</Pill>
        </button>
        {/* the status sits on the page's surface, not the industry tint, so it reads in every theme (Glass) */}
        <div className="op-header-pills sp-bhead-status">
          {status?.tone === "live" ? <LiveLight live label={status.label} /> : status ? <Pill tone={status.tone}>{status.label}</Pill> : <Pill tone={state.tone}>{state.label}</Pill>}
          <Pill tone={b.is_active ? "success" : "neutral"}>Workspace {b.is_active ? "active" : "inactive"}</Pill>
          <Pill tone={r.status === "active" ? "success" : "neutral"}>AI receptionist {r.status === "active" ? "live" : "off"}</Pill>
        </div>
        <div className="sp-bhead-actions">
          {!isCancelled && canManage && (
            // BIZ-06: setup can't be finished while suspended (the server refuses too). COM-04 option B: on a live
            // business, changes reach the next call, so the admin confirms first.
            // secondary: the screen's one primary action is the next step card (design review, UX-7)
            <button type="button" className="owner-secondary-button" disabled={isSuspended && !setupDone}
              title={isSuspended && !setupDone ? "Reactivate the business before finishing setup" : undefined}
              onClick={() => openSetup()}>
              {setupDone ? "Edit setup" : "Continue setup"}
            </button>
          )}
          <button type="button" className="owner-secondary-button" onClick={() => { load(); locs.reload(); }} disabled={loading}>
            {loading ? "Loading…" : <><Icon name="refresh" size="sm" />Refresh</>}
          </button>
          <ManageMenu items={manageItems} disabled={busy} />
        </div>
      </header>

      {/* Sections (WAI-ARIA tabs): one row across, Left and Right, Home and End move between them, one tab stop, each
          panel labelled by its tab. The row scrolls sideways inside itself on a narrow screen. The group names are only
          visual; each tab's name carries what's missing ("People, No owner"), shown as a short badge. */}
      <div className="bd-tabs-wrap sp-btabs-wrap">
        <div className="sp-btabs bd-tabs" role="tablist" aria-label="Business sections" aria-orientation="horizontal">
          {row.map((g) => (
            <div key={g.key} className="sp-btabs-group" role="none">
              <span className="sp-btabs-group-name" aria-hidden="true">{g.label}</span>
              <div className="sp-btabs-list" role="none">
              {g.tabs.map((t) => (
                <button
                  key={t.slug}
                  ref={(el) => { tabRefs.current[t.index] = el; }}
                  id={`bd-tab-${t.slug}`}
                  type="button"
                  role="tab"
                  aria-selected={shown === t.slug}
                  aria-controls={`bd-panel-${t.slug}`}
                  aria-label={t.hint ? t.name : undefined}
                  tabIndex={shown === t.slug ? 0 : -1}
                  className={`sp-btab${shown === t.slug ? " is-on" : ""}`}
                  onClick={() => setTab(t.slug)}
                  onKeyDown={(event) => {
                    const next = tabKeyTarget(event.key, t.index, flat.length, "horizontal");
                    if (next === null) return;
                    event.preventDefault();
                    setTab(flat[next].slug);
                    tabRefs.current[next]?.focus();
                  }}
                >
                  <span>{t.label}</span>
                  {t.hint && <em className={`sp-btab-hint${t.slug === "locations" && locHint?.tone === "quiet" ? " is-quiet" : ""}`}>{t.hint}</em>}
                </button>
              ))}
              </div>
            </div>
          ))}
        </div>
      </div>

      {verifyOpen && <VerificationPanel name={b.name} businessId={businessId} verification={verification}
        hasDocuments={Boolean(data.documents?.length)} canAct={canManage && !isCancelled}
        onUpload={() => { setVerifyOpen(false); openSetup(businessId, "owner"); }} onClose={() => setVerifyOpen(false)} />}

      <div className="sp-bmain">
      {/* Locations starts with its own header card (approved mock-up) */}
      {shown !== "locations" && <div className="sp-bpage-head">
        <h2 className="sp-bpage-title">{tabs.find((t) => t.slug === shown)?.label}</h2>
        <JourneyBar steps={journeyOf(checks.rows, checks.live)} />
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
      {shown !== "overview" && shown !== "locations" && !isCancelled && nextStep.action.tab !== shown && (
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
          dirty={Boolean(reason.trim())} onClose={() => { setPending(null); setReason(""); }}
          eyebrow={<span>{b.name}</span>}
          sub={<Tag tone={isLive ? "on" : isSuspended ? "w" : ""}>{isCancelled ? "Canceled" : isSuspended ? "Suspended" : isLive ? "Live now" : "Not live"}</Tag>}
          footer={<>
            <button type="button" className="zp-btn ghost" data-safe onClick={() => { setPending(null); setReason(""); }} disabled={busy}>Go back</button>
            <span className="zp-sp" />
            <button type="button" className={action.danger ? "zp-btn danger" : "zp-btn"} onClick={action.run} disabled={busy}>{busy ? <Saving>Working</Saving> : action.button}</button>
          </>}>
          <What danger={action.danger} items={action.what ?? [[action.danger ? "warning" : "info", action.body]]} />
          {action.before && <BeforeAfter label={action.before[0]} now={action.before[1]} after={action.before[2]} danger />}
          {action.reason && (
            <Field label="Reason (optional)" icon="chat" hint="Kept in the audit log.">
              <textarea rows={2} value={reason} onChange={(e) => setReason(e.target.value)} maxLength={500} placeholder="Who asked, and why" />
            </Field>
          )}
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
