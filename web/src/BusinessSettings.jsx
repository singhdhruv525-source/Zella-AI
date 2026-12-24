import { useEffect, useRef, useState } from "react";
import { exportCsv } from "./csvExport";
import { zoneDay } from "./lib/time";
import { templatesForBusiness } from "./templatePrecedence.js";
import { supabase } from "./supabase";
import { friendly, orThrow } from "./BusinessShared";
import { makeTerm } from "./businessWorkspace";
import { DATA_RIGHTS_ROLES, DataRightsList } from "./BusinessDataRights";
import { emergencyFact } from "./emergencyPolicy.js";
import { receptionistName } from "./receptionistName.js";
import { useEmergencyPolicy } from "./useEmergencyPolicy.js";
import { ApprovalsPage, SecurityLogPage } from "./BusinessAccess";
import NumberMovesPanel from "./settings/NumberMovesPanel";
import TextingRegistrationCard from "./settings/TextingRegistrationCard";
import SupportAccessPanel from "./settings/SupportAccessPanel";
import DeleteAccount from "./settings/DeleteAccount";
import { RecordSettingsPage } from "./BusinessRecords";
import { IntegrationsPage, LeadSourcesPage, ReportsPage } from "./BusinessMore";
import { AutomationsPage } from "./BusinessControls";
import { TableSetup } from "./BusinessTables";
import { BookingRules } from "./siva/BookingRules";
import { LanguagePanel } from "./settings/LanguagePanel";
import { CrossSellPanel } from "./settings/CrossSellPanel";
import { MessagesPage } from "./messages/MessagesPage";
import { SendingFailed } from "./messages/SendingFailed";
import { SettingsHub } from "./settings/crm/SettingsHub";
import { refusedFor, settingsFor } from "./settings/settingsAccess";
import { AccountSecurityPanel, MyProfilePanel, SignOutPanel } from "./settings/PersonalPanels";
import { AppearancePanel } from "./settings/AppearancePanel";
import { Banner, Card, Confirm, Empty, Facts, Field, LinkRows, LoadState, Needs, Pill, SaveBar, Table, useAsync, useForm, when, words } from "./settings/SettingsKit";
import { usePlatformInfo } from "./platformInfo";
import { REQUEST_KINDS, requestType } from "./supportLabels";
import { heldRequest, requestOnce } from "./settings/supportRequest";
import { BusinessModulesPanel } from "./settings/BusinessModulesPanel";
import { BusinessEmailPanel } from "./settings/BusinessEmailPanel";
import TicketThread from "./settings/panels/TicketThread";
import { CapabilitiesPanel } from "./settings/CapabilitiesPanel";
import { BusinessCallingUsage } from "./settings/CallingUsagePanels";
import { AutoReloadPanel, BillingBalancesPanel, BillingPlanPanel, PaymentsSettingsPanel, SpendCapPanel } from "./settings/BillingPanels";
import { AssignmentSettings, BusinessOffersSettings, WebsiteSources } from "./settings/BusinessLeadPanels";
import { formatTimeZone } from "./lib/format";
import PlanChangesPanel from "./settings/PlanChangesPanel";

// The pages behind Settings and their addresses, /app/settings/<category>/<page>. Settings itself is settings/crm/SettingsHub.jsx (D-385): a page here is either part of one of its tabs or opens
// from one, with Back. Everything saves through database functions or row-level-secured tables that check this person's membership and role; nothing here reaches another business.

const MANAGE = ["owner", "admin"];
const LEAD = ["owner", "admin", "manager"];
const roleIn = (w, roles) => roles.includes(w.role);
const SAY = {
  NOT_ALLOWED: "Your role can't change this. Ask an owner or admin.", OWNER_ONLY: "Only the business owner can do this.",
  NAME_REQUIRED: "Enter the business name.", BAD_EMAIL: "That email address doesn't look right.",
  BAD_PHONE: "Enter phone numbers with the country code, for example +1 555 123 4567.", BAD_WEBSITE: "The website must start with https:// (or http://).",
  BAD_COUNTRY: "Choose a country.", BAD_TIMEZONE: "Choose a time zone from the list.", SUBJECT_REQUIRED: "Write a short subject.",
  SPEND_LIMIT_REQUIRED: "Set a spending limit to allow paid usage.", BAD_LOGO_URL: "Upload the logo here so it's stored with your workspace.",
  BAD_INPUT: "Something in the form isn't valid.", HOUR_REQUIRED: "Choose the time the report is sent.",
  BAD_HOUR: "Choose a time between midnight and 11 pm.", BAD_RECIPIENTS: "Choose who receives the report.", BAD_PERIOD: "Choose the period the report covers.", NO_PHONE: "Add your mobile number under Personal profile first.",
  BAD_DURATION: "Service length must be between 5 and 480 minutes.", NO_RECEPTIONIST: "This business has no AI receptionist yet, so services can't be saved.",
};
const say = (e) => { const m = e?.message ?? String(e); const k = Object.keys(SAY).find((c) => m.includes(c)); return k ? SAY[k] : friendly(e); };
async function rpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(say(error));
  return data;
}
// how a request to Zella Voice is sent, and looked up by its reference when no answer comes back (supportRequest.js
// looks twice itself, so the client's own retries, 7 seconds more, are off)
const requestIo = (w, more) => ({ say, call: (name, args) => supabase.rpc(name, args),
  find: (ref) => supabase.from("support_tickets").select("id").eq("business_id", w.id).eq("metadata->details->>ref", ref).limit(1).retry(false), ...more });
const entitlementsOf = (w) => rpc("zella_business_entitlements", { p_business_id: w.id });
const noRole = (who = "an owner or admin") => <Banner tone="warn">Only {who} can change this. You can see it.</Banner>;

/* ---------- 2. Team ---------- */

const ROLE_ROWS = [
  ["See customers, calendar, calls", ["owner", "admin", "manager", "staff", "viewer"]],
  ["Add and edit customers and appointments", ["owner", "admin", "manager", "staff"]],
  ["Listen to recordings, read transcripts", ["owner", "admin", "manager"]], // staff too where the owner allows it (Call recording and privacy)
  ["Change automations, hours, services, AI receptionist", ["owner", "admin"]],
  ["Connect apps, website forms, lead sources", ["owner", "admin"]],
  ["See reports", ["owner", "admin", "manager"]],
  ["Business profile, logo, words", ["owner", "admin"]],
  ["Invite people and change roles", ["owner", "admin"]],
  ["Approve sensitive actions, security log", ["owner", "admin"]],
  ["Billing choices, plan changes, cancellation", ["owner"]],
];

function RolesPermissions() {
  const roles = ["owner", "admin", "manager", "staff", "viewer"];
  return (
    <>
      <Card title="What each role can do" sub="Zella Voice checks this on every change, not just by hiding buttons. These are business roles; Zella Voice's own admin roles are separate.">
        <div className="zs-table-wrap" tabIndex={0}><table className="zs-matrix">
          <thead><tr><th>Permission</th>{roles.map((r) => <th key={r}>{words(r)}</th>)}</tr></thead>
          <tbody>{ROLE_ROWS.map(([label, who]) => <tr key={label}><td>{label}</td>{roles.map((r) => <td key={r}>{who.includes(r) ? "✓" : "No"}</td>)}</tr>)}</tbody>
        </table></div>
      </Card>
      <Needs title="Custom roles (receptionist, sales, technician) aren't available yet." have="Use Staff for front desk, sales and field teams, Manager for leads, Viewer for read only access." />
    </>
  );
}

/* ---------- 3. AI receptionist ---------- */

function useAgent(w) {
  return useAsync(async () => {
    const agents = orThrow(await supabase.from("ai_agents").select("id, name, status, description, updated_at").eq("business_id", w.id).order("is_default", { ascending: false }));
    const agent = agents[0] ?? null;
    let config = null; let versions = [];
    if (agent && roleIn(w, LEAD)) {
      config = await rpc("zella_agent_config_current", { p_agent_id: agent.id }).catch(() => null);
      versions = orThrow(await supabase.from("agent_config_versions").select("id, version, status, sync_status, created_at, published_at").eq("agent_id", agent.id).order("version", { ascending: false }).limit(5));
    }
    const phones = orThrow(await supabase.from("business_phone_numbers").select("e164, label, status").eq("business_id", w.id));
    return { agent, config, versions, phones };
  }, [w.id]);
}

function ReceptionistOverview({ w }) {
  const state = useAgent(w);
  return (
    <LoadState state={state}>{(d) => d.agent ? (
      <Card title={d.agent.name}>
        <Facts rows={[["Status", words(d.agent.status)], ["Phone number", d.phones.filter((p) => p.status === "active").map((p) => p.e164).join(", ") || "Not connected yet"],
          ["Voice connection", w.voice_connected ? "Connected" : "Not connected yet"], ["Live version", d.versions.find((v) => v.status === "published") ? `Version ${d.versions.find((v) => v.status === "published").version}` : "Set up by Zella Voice"],
          ["Last change", when(d.versions[0]?.created_at ?? d.agent.updated_at)]]} />
      </Card>
    ) : <Empty title="No AI receptionist yet">The Zella Voice team creates it during setup.</Empty>}</LoadState>
  );
}

// people, their hours, time off and access are changed on the Staff page (D-383), so there is one place for them
function OnStaffPage({ w, onGo, title, detail, to = "team" }) {
  return <LinkRows rows={[{ title, detail, label: `Open ${makeTerm(w)("staff_plural")}`, onClick: () => onGo(to) }]} />;
}
// how the receptionist sounds and answers is changed on its own page (D-380), so there is one place for it
function OnItsPage({ w, onGo, title, detail, to = "receptionist" }) {
  return <LinkRows rows={[{ title, detail, label: `Open ${receptionistName(w)}`, onClick: () => onGo(to) }]} />;
}

function ConfigFacts({ w, onGo, pick }) {
  const state = useAgent(w);
  const [emergencyPolicy] = useEmergencyPolicy();   // the Emergencies line says what the server does (UX-1)
  return (
    <LoadState state={state}>{(d) => {
      if (!roleIn(w, LEAD)) return <Banner tone="warn">Only an owner, admin or manager can see how calls are handled.</Banner>;
      const rules = d.config?.escalation_rules ?? {};
      return (
        <>
          <Card title="Current settings" sub="What the AI receptionist does right now (the live version).">
            <Facts rows={pick(rules, d.config ?? {}, emergencyPolicy)} />
          </Card>
          <LinkRows rows={[{ title: roleIn(w, MANAGE) ? "Change these" : "See all of them", detail: "Transfers, after hours and what it must never say or do", onClick: () => onGo("receptionist?tab=rules") }]} />
        </>
      );
    }}</LoadState>
  );
}

const callHandling = (r) => [["After hours", { take_message: "Takes a message and creates a callback", book_only: "Only books appointments", info_only: "Only answers questions" }[r.after_hours_mode] ?? "Takes a message"],
  ["Passing calls to a person", r.transfer_enabled === false || !r.transfer_number ? "Off" : `To ${r.transfer_number}${r.transfer_open_hours_only ? " during opening hours" : ""}`],
  ["Questions it can't answer", "Says it doesn't know, offers a callback, and logs the question for Knowledge"], ["Missed calls", "Become callbacks automatically"]];
const escalation = (r, emergencyPolicy) => [["Emergencies", emergencyFact(r, emergencyPolicy)],
  ["Fallback number", r.fallback_number ?? "Not set"], ["Failed transfer", "Takes a message and creates a callback; never says it connected you"], ["Nobody available", "Creates a callback for the team"]];

function Booking({ w, onGo, onNotice }) {
  return (<>
    {roleIn(w, LEAD) ? <BookingRules businessId={w.id} onNotice={onNotice} /> : <Banner tone="warn">Only an owner, admin or manager can see the booking rules.</Banner>}
    <LinkRows rows={[{ title: "Hours and holidays", detail: "Business profile", onClick: () => onGo("settings/profile/hours") }, { title: "Team availability", detail: "Team and access", onClick: () => onGo("settings/team/availability") }]} />
  </>);
}

function AiTesting({ w }) {
  const state = useAsync(() => (roleIn(w, MANAGE) ? supabase.from("ai_eval_cases").select("id, question, expect_contains, expect_none, created_at").eq("business_id", w.id).then(orThrow) : Promise.resolve(null)), [w.id]);
  return (
    <>
      <Card title="Test it yourself" sub="Call your Zella Voice number and try: asking your opening hours, booking a time, asking for a person, and asking something it shouldn't know.">
        <LoadState state={state}>{(rows) => rows === null ? <p className="zs-muted">Saved test questions are visible to owners and admins.</p> : (
          <Table rows={rows} empty="No saved test questions yet." columns={[["Question", (r) => r.question], ["Should say", (r) => (r.expect_none ? "That it doesn't know" : (r.expect_contains ?? []).join(", "))], ["Added", (r) => when(r.created_at)]]} />
        )}</LoadState>
      </Card>
      <Needs title="You can't run the test questions from here yet." have="Publishing checks every version first (instructions present, no secrets, hand over rules set)." />
    </>
  );
}

/* ---------- 4. Phone ---------- */

function PhoneNumbers({ w }) {
  const state = useAgent(w);
  return (
    <>
    <NumberMovesPanel w={w} />
    <LoadState state={state}>{(d) => (
      <Card title="Your numbers">
        <Table rowKey={(p) => p.e164} rows={d.phones} empty="No number connected yet. The Zella Voice team connects it (it needs carrier registration)." columns={[["Number", (p) => p.e164], ["Label", (p) => p.label ?? "None"],
          ["Status", (p) => <Pill tone={p.status === "active" ? "success" : ""}>{words(p.status)}</Pill>], ["Answered by", () => d.agent?.name ?? "AI receptionist"], ["Provider", () => "Telnyx with Vapi"]]} />
      </Card>
    )}</LoadState>
    </>
  );
}

function PhoneSetup({ w }) {
  return (
    <>
      <Card title="Setting up your line">
        <Facts rows={[["Status", w.phone_connected ? "Connected" : "Waiting for Zella Voice to connect your number"], ["Keep your existing number", "Forward it to your Zella Voice number: on most carriers dial *72 then the Zella Voice number (check your carrier's instructions)"],
          ["Test", "Call your number after forwarding; the AI receptionist should answer"]]} />
      </Card>
      <Needs title="Ordering a new number from here isn't available yet." have="The Zella Voice team orders and connects numbers." />
    </>
  );
}

function VoiceUsage({ w }) {
  const state = useAsync(() => entitlementsOf(w), [w.id]);
  return <LoadState state={state}>{(e) => <UsageCard e={e} />}</LoadState>;
}

function UsageCard({ e }) {
  const u = e.usage ?? {}; const l = e.limits ?? {};
  const of = (k, unit) => `${u[k] ?? 0}${l[k] != null ? ` of ${l[k]}` : ""} ${unit}${l[k] != null && l[k] > 0 ? ` (${Math.round(((u[k] ?? 0) / l[k]) * 100)}%)` : ""}`;
  return (
    <Card title="This period" sub={`${e.period?.from || e.period?.to ? `${when(e.period?.from)} to ${when(e.period?.to)}${e.period?.calendar_month ? " (calendar month; no subscription yet)" : ""}` : "No billing period yet"}. Counted from your records.`}>
      <Facts rows={[["AI voice minutes", of("voice_minutes", "min")], ["Texts sent", of("sms_messages", "")], ["Phone numbers", of("phone_numbers", "")], ["Team seats", of("team_members", "")],
        ["Active automations", of("automations", "")], ["Estimated extra charges", "None: Zella Voice doesn't charge for extra usage yet"]]} />
    </Card>
  );
}

function PhoneTroubleshooting({ w }) {
  const state = useAsync(() => rpc("zella_integration_summary", { p_business_id: w.id }), [w.id]);
  return (
    <LoadState state={state}>{(s) => (
      <Card title="Connection check" sub="Live from your records.">
        <Table rowKey={(i) => i.key} rows={s.items} columns={[["Check", (i) => i.label], ["Result", (i) => <Pill tone={i.ok ? "success" : "warning"}>{i.ok ? "OK" : "Needs attention"}</Pill>], ["Detail", (i) => i.detail]]} />
        <p className="zs-muted" style={{ marginTop: 10 }}>Calls not arriving? Check forwarding on your carrier, then call your Zella Voice number directly. If that fails, contact Zella Voice support (Help and support).</p>
      </Card>
    )}</LoadState>
  );
}

/* ---------- 5. Billing ---------- */

function CurrentPlan({ w, onReload }) {
  const [busy, setBusy] = useState(false);
  const [keepError, setKeepError] = useState("");
  return (
    <>
      {w.cancel_at && !w.cancelled_at && (
        <Card title="Your plan is scheduled to end" sub={`It ends ${when(w.cancel_at)}.`}>
          {w.role === "owner" && <button type="button" className="zs-btn primary" disabled={busy}
            onClick={async () => { setBusy(true); setKeepError(""); try { const kept = await rpc("zella_owner_continue_plan", { p_business_id: w.id }); if (kept !== true) setKeepError("Nothing changed: your plan has no scheduled end any more."); onReload?.(); } catch (err) { setKeepError(say(err)); } finally { setBusy(false); } }}>Keep my plan</button>}
        </Card>
      )}
      <Banner tone="error">{keepError}</Banner>
      <BillingPlanPanel w={w} />
    </>
  );
}

function UsageProtection({ w }) {
  // the pay-as-you-go rate comes from the business's own plan (owners only; others see the choices without it)
  const state = useAsync(async () => {
    const p = await rpc("zella_usage_preferences", { p_business_id: w.id });
    let rate = null, rateError = "";
    if (w.role === "owner") {
      // owners only: a failure is shown (with Retry), never mistaken for "not on your plan"; others are refused quietly
      try { rate = (await rpc("zella_billing_overview", { p_business_id: w.id }))?.plan?.overage_cents_per_minute ?? null; }
      catch (err) { rateError = say(err); }
    }
    return { ...p, payg_cents: rate, payg_error: rateError };
  }, [w.id]);
  return <LoadState state={state}>{(p) => (
    <>
      {p.payg_error && <Banner tone="error">Your plan's pay as you go rate couldn't be loaded ({p.payg_error}). <button type="button" className="zs-link" onClick={state.reload}>Try again</button></Banner>}
      <ProtectionForm w={w} p={p} />
    </>
  )}</LoadState>;
}

function ProtectionForm({ w, p }) {
  const form = useForm({ mode: p.overage_mode, limit: p.spend_limit_cents != null ? String(p.spend_limit_cents / 100) : "", fallback: p.fallback, thresholds: p.notify_thresholds });
  const [confirm, setConfirm] = useState(false);
  const v = form.values;
  const save = () => form.save(async (x) => {
    await rpc("zella_save_usage_preferences", { p_business_id: w.id, p_thresholds: [80, 100], p_mode: x.mode,
      p_spend_limit_cents: x.mode === "stop" ? null : Math.round(Number(x.limit) * 100), p_fallback: x.fallback });
  }, "Saved. This is your authorization; Zella Voice never charges more than this.");
  return (
    <Card title="When included AI minutes run out" sub="You decide. Zella Voice never charges for extra usage without this choice from the owner.">
      {!p.can_edit && noRole("the owner")}
      <fieldset disabled={!p.can_edit} style={{ border: 0, padding: 0, margin: 0 }}>
        <div className="zs-grid">
          <Field label="Extra usage" full><select value={v.mode} onChange={form.set("mode")}>
            <option value="stop">Stop: no extra minutes</option>
            <option value="pay_as_you_go" disabled={p.payg_cents == null && v.mode !== "pay_as_you_go"}>{p.payg_cents != null ? `Pay as you go: $${(p.payg_cents / 100).toFixed(2)} per extra minute, up to my limit` : p.payg_error ? "Pay as you go (rate unavailable, try again)" : "Pay as you go (not on your plan)"}</option>
            <option value="auto_top_up">Auto reload a pack, up to my limit</option></select></Field>
          {v.mode !== "stop" && <Field label="Monthly spending limit (USD)" error={v.limit && !(Number(v.limit) > 0) ? "Enter an amount above 0" : ""}><input inputMode="decimal" value={v.limit} onChange={form.set("limit")} /></Field>}
          <Field label="If extra usage isn't allowed"><select value={v.fallback} onChange={form.set("fallback")}>
            <option value="take_message">AI takes a message</option><option value="forward_to_business">Forward calls to the business</option><option value="voicemail_only">Voicemail only</option></select></Field>
          <div className="zs-field full"><span>Usage notices</span><p className="zs-muted">You're told at 80% and 100% of your minutes, texts and emails.</p></div>
        </div>
      </fieldset>
      {p.authorized_at && <p className="zs-muted">Last authorized {when(p.authorized_at)}.</p>}
      {p.can_edit && <SaveBar form={form} disabled={v.mode !== "stop" && !(Number(v.limit) > 0)} onSave={() => (v.mode !== "stop" ? setConfirm(true) : save())} />}
      {confirm && <Confirm title="Allow paid extra usage?" confirmLabel="Authorize" onClose={() => setConfirm(false)} onConfirm={save}>
        You authorize charges for AI usage beyond your plan, up to ${Number(v.limit).toFixed(2)} a month. Zella Voice doesn't charge for extra usage yet; when it does, this limit applies.
      </Confirm>}
      <Banner>Stopping calls at the limit isn't enforced yet; you'll get the notices you choose above.</Banner>
    </Card>
  );
}


function BillingNeeds({ title, have, children }) {
  return <Needs title={title} have={have}>{children}</Needs>;
}

function Cancellation({ w, userId }) {
  const [open, setOpen] = useState(false);
  const [done, setDone] = useState("");
  const [failed, setFailed] = useState("");   // the words of the last one that wasn't sent
  // the last one that failed, by its reference (supportRequest.js), and whether it may have arrived: checked before another
  // is sent, and sent again with the same reference. Closing the dialog or leaving the page keeps it, and its reason
  const name = `${userId}:${w.id}:cancellation`;
  const [held] = useState(() => heldRequest(name));
  const [last, setLast] = useState(held?.last ?? null);
  const [unsure, setUnsure] = useState(Boolean(held));
  const [typed, setTyped] = useState(held?.typed ?? "");
  const send = async (reason) => {
    setTyped(reason);
    try {
      const { arrived } = await requestOnce(requestIo(w, { kept: "Your reason is still here." }), name, { typed: reason, last, unsure,
        args: { p_business_id: w.id, p_kind: "cancellation", p_subject: "Cancellation request", p_description: reason } });
      setLast(null); setUnsure(false); setFailed(""); setTyped("");
      setDone(`${arrived ? "The connection dropped, but your request arrived." : "Request sent."} The Zella Voice team confirms the end date with you; nothing stops until then.`);
    } catch (err) {
      setLast(err.last); setUnsure(err.unsure); setFailed(err.unsure ? "" : err.message);
      throw err;
    }
  };
  if (w.cancelled_at) return <Card title="Your plan has ended" sub="Contact Zella Voice support to start again." />;
  return (
    <>
      {/* 30 days: the owner's set period (D-291), the cancelled_business policy row and retention_days in
          sql/zella_retention_30_days.sql. Changing that period needs the owner and changes these words in the same pull
          request; web/tests/retentionPeriods.test.mjs holds the words, tests/retention_30_days the database. */}
      <Card title="Cancel your plan" sub="Your workspace and AI receptionist keep working until the end of the paid period. Your records are kept for 30 days afterwards so you can export them or come back.">
        <Banner tone="success">{done}</Banner>
        {w.cancel_at ? <Facts rows={[["Scheduled to end", when(w.cancel_at)]]} /> : w.role === "owner"
          ? <button type="button" className="zs-btn danger-outline" onClick={() => setOpen(true)}>Request cancellation</button>
          : <p className="zs-muted">Only the owner can request cancellation.</p>}
      </Card>
      {open && <Confirm title="Request cancellation?" danger reason reasonText={typed} reasonLocked={unsure} errorText={failed} onReason={setTyped}
        confirmLabel={unsure ? "Check again" : failed ? "Try again" : "Send request"} onClose={() => setOpen(false)} onConfirm={send}>
        The Zella Voice team will confirm the end date with you before anything stops.{unsure ? " Your last request may already have been sent, so we check that first." : ""}</Confirm>}
    </>
  );
}

/* ---------- 6. Calendar ---------- */

// Back from the provider: the code and state arrive in the address fragment (calendar-connect). The sign in is finished
// here, once, with this person's own sign in; calendar-connect checks they started it.
let finishing;
function startCalendarFinish() {
  const frag = new URLSearchParams(typeof window === "undefined" ? "" : window.location.hash.slice(1));
  const code = frag.get("calendar_code"), signed = frag.get("calendar_state");
  if (!code || !signed) return null;
  window.history.replaceState(null, "", window.location.pathname + window.location.search);   // the code is used once; keep it out of history
  return (async () => {
    const { data, error } = await supabase.functions.invoke("calendar-connect", { body: { action: "finish", code, state: signed } });
    if (!error) return data;
    try { return await error.context?.json?.(); } catch { return null; }
  })();
}

function CalendarConnections({ w }) {
  const [version, setVersion] = useState(0);
  const [busy, setBusy] = useState("");
  const [problem, setProblem] = useState("");
  const [asking, setAsking] = useState(false);
  const state = useAsync(() => supabase.from("calendar_connections").select("id, provider, status, account_email, connected_at, last_pushed_at, last_pulled_at, last_error").eq("business_id", w.id).neq("status", "disconnected").then(orThrow), [w.id, version]);
  const canManage = roleIn(w, ["owner", "admin"]);
  // back from the provider's sign-in (calendar-connect sends the person here)
  const back = new URLSearchParams(typeof window === "undefined" ? "" : window.location.search);
  // the sign in is finished here, with this person's own sign in: calendar-connect checks they started it
  const [finished, setFinished] = useState(null);
  useEffect(() => {
    // started once per page load (React may run this effect twice in development); every run waits for the same answer
    finishing ??= startCalendarFinish();
    if (!finishing) return;
    let live = true;
    setBusy("finish");
    finishing.then((answer) => {
      if (!live) return;
      finishing = undefined;   // delivered: a later visit to this page doesn't show it again
      setBusy("");
      setFinished(answer?.ok ? { outcome: "connected" } : { outcome: "error", reason: answer?.error ?? "try_again" });
      if (answer?.ok) setVersion((v) => v + 1);
    });
    return () => { live = false; };
  }, []);
  const outcome = finished?.outcome ?? back.get("calendar"), reason = finished?.reason ?? back.get("reason");
  const OUTCOME = { connected: ["success", "Calendar connected. Bookings will be copied to it and its busy times kept free once calendar sync is switched on."],
    cancelled: ["warning", "The calendar wasn't connected: the sign in was canceled."],
    error: ["error", reason === "not_your_sign_in" ? "The calendar wasn't connected: the sign in was started by someone else. Start it again from this page."
      : reason === "rate_limited" ? "The calendar wasn't connected: too many attempts. Wait a minute and start it again from this page."
      : `The calendar couldn't be connected (${(reason ?? "error").replace(/_/g, " ")}). Try again, or contact Zella Voice support.`] };
  async function connect(provider) {
    setProblem(""); setBusy(provider);
    const { data, error } = await supabase.functions.invoke("calendar-connect", { body: { action: "start", business_id: w.id, provider } });
    if (error || !data?.url) {
      let answer = null; try { answer = await error?.context?.json?.(); } catch { /* not JSON */ }
      setBusy("");
      // "provider_not_configured": Zella Voice's app with Google or Microsoft isn't registered; "not_configured": the
      // connection service itself isn't set up. Either way trying again won't help, so it says so.
      const notSetUp = answer?.error === "provider_not_configured" || answer?.error === "not_configured";
      return setProblem(notSetUp ? `${provider === "google" ? "Google" : "Outlook"} calendars can't be connected yet: Zella Voice's connection with ${provider === "google" ? "Google" : "Microsoft"} isn't set up. Contact Zella Voice support.`
        : answer?.error === "not_allowed" ? "Only owners and admins can connect a calendar."
        : answer?.error === "rate_limited" ? "Too many attempts. Wait a minute and try again." : "The calendar sign in couldn't be started. Try again.");
    }
    window.location.assign(data.url); // the provider's own sign-in page; Zella Voice never sees the password
  }
  async function disconnect() {
    const { error } = await supabase.rpc("zella_calendar_disconnect", { p_business_id: w.id });
    if (error) throw new Error(friendly(error));
    setAsking(false); setVersion((v) => v + 1);
  }
  return (
    <LoadState state={state}>{(rows) => (
      <>
        {outcome && OUTCOME[outcome] && <Banner tone={OUTCOME[outcome][0]}>{OUTCOME[outcome][1]}</Banner>}
        <Banner tone="error">{problem}</Banner>
        <Card title="Connected calendar" sub="One calendar per business: Google Calendar or Outlook (Microsoft 365). Only the status and account are shown; access keys stay on the server."
          actions={canManage && (
            <>
              <button type="button" className="zs-btn sm" disabled={!!busy} onClick={() => connect("google")}>{busy === "finish" ? "Connecting…" : busy === "google" ? "Opening Google…" : rows.some((c) => c.provider === "google") ? "Reconnect Google" : "Connect Google Calendar"}</button>
              <button type="button" className="zs-btn sm" disabled={!!busy} onClick={() => connect("outlook")}>{busy === "outlook" ? "Opening Microsoft…" : rows.some((c) => c.provider === "outlook") ? "Reconnect Outlook" : "Connect Outlook"}</button>
              {rows.length > 0 && <button type="button" className="zs-btn sm danger" disabled={!!busy} onClick={() => setAsking(true)}>Disconnect</button>}
            </>
          )}>
          <Table rows={rows} empty={canManage ? "No calendar connected." : "No calendar connected. An owner or admin can connect one."} columns={[["Calendar", (c) => (c.provider === "outlook" ? "Outlook" : "Google Calendar")], ["Account", (c) => c.account_email ?? "None"],
            ["Status", (c) => <Pill tone={c.status === "active" ? "success" : "warning"}>{words(c.status)}</Pill>], ["Last sync", (c) => when(c.last_pushed_at ?? c.last_pulled_at)], ["Problem", (c) => c.last_error ?? "None"]]} />
        </Card>
        {asking && (
          <Confirm title="Disconnect the calendar?" confirmLabel="Disconnect" danger onConfirm={disconnect} onClose={() => setAsking(false)}>
            Zella Voice stops copying bookings to it and stops reading its busy times. Bookings already copied stay in that calendar. Its access key is deleted.
          </Confirm>
        )}
      </>
    )}</LoadState>
  );
}

function AppointmentSettings({ onGo }) {
  return (
    <>
      <LinkRows rows={[{ title: "Opening hours and holidays", detail: "Business profile > Business hours", onClick: () => onGo("settings/profile/hours") },
        { title: "Who can be booked, and when", detail: "Team and access, Staff availability", onClick: () => onGo("settings/team/availability") },
        { title: "Reminders, confirmations, follow ups", detail: "Automations", onClick: () => onGo("settings/automations/library") }]} />
      <Needs title="Default length, buffers, minimum notice and booking horizon aren't settings yet." have="Each booking sets its own length; the calendar prevents overlaps with appointments and blocked times." />
    </>
  );
}

/* ---------- 7. CRM ---------- */

const EXPORTS = {
  customers: ["Customers", "id, first_name, last_name, company_name, phone, email, source, status, lead_stage, do_not_contact, created_at"],
  appointments: ["Appointments", "id, customer_id, title, status, start_time, end_time, created_at"],
  calls_view: ["Calls", "id, customer_id, direction, status, from_number, to_number, started_at, duration_seconds, ai_handled, outcome"],
};

function DataExport({ w }) {
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState({ text: "", error: "" });
  const allowed = roleIn(w, MANAGE);   // ARCHITECTURE §27: customers, export: owner and Admin
  async function run(table) {
    setBusy(table);
    setMsg({ text: "", error: "" });
    try {
      const cols = EXPORTS[table][1];
      const rows = [];
      let capped = false;
      for (let from = 0; ; from += 1000) {
        if (from >= 50000) { capped = true; break; }
        const page = orThrow(await supabase.from(table).select(cols).eq("business_id", w.id).order("created_at", { ascending: true }).range(from, from + 999));
        rows.push(...page);
        if (page.length < 1000) break;
      }
      // every time twice: as stored (UTC) and on the business's clock, the zone named in the header (F12)
      const blob = new Blob([exportCsv(rows, cols.split(", "), w.timezone)], { type: "text/csv" });
      const a = Object.assign(document.createElement("a"), { href: URL.createObjectURL(blob), download: `${w.name.replace(/[^a-z0-9]+/gi, "-").toLowerCase()}-${table.replace("_view", "")}-${zoneDay(new Date(), w.timezone)}.csv` });
      document.body.appendChild(a); a.click(); a.remove();
      setMsg({ text: `${rows.length} ${EXPORTS[table][0].toLowerCase()} exported${capped ? " (the first 50,000 only: this file is not complete; ask Zella Voice support for the rest)" : ""}. Keep the file safe; it has customers' contact details.`, error: "" });
    } catch (err) { setMsg({ text: "", error: say(err) }); } finally { setBusy(""); }
  }
  return (
    <Card title="Export your records" sub="CSV files with your business's records only, each time both in UTC and in your business's time zone. For owners and admins.">
      <Banner tone="success">{msg.text}</Banner><Banner tone="error">{msg.error}</Banner>
      {allowed ? <ul className="zs-rows">{Object.entries(EXPORTS).map(([t, [label]]) => <li key={t}><div><strong>{label}</strong><small>All of them, as CSV</small></div><button type="button" className="zs-btn sm" disabled={Boolean(busy)} onClick={() => run(t)}>{busy === t ? "Exporting…" : "Download"}</button></li>)}</ul>
        : <p className="zs-muted">Your role can't export records.</p>}
    </Card>
  );
}

function CustomerRecords({ w, records, onNotice }) {
  return (
    <>
      <Card title="Duplicate detection" sub="Built in, not a setting.">
        <Facts rows={[["Same phone or email", "Linked to the existing person"], ["Similar but not certain", "A check is added to Tasks for a person to decide"]]} />
      </Card>
      <RecordSettingsPage workspace={w} types={records.types} canManage={roleIn(w, LEAD)} onNotice={onNotice} onChanged={records.reload} loadError={records.error} />
    </>
  );
}

function Communication({ w }) {
  const state = useAsync(async () => {
    const rows = orThrow(await supabase.from("contact_consents").select("channel, purpose, status").eq("business_id", w.id).limit(5000));
    return rows.reduce((a, r) => { const k = `${r.channel} ${r.purpose} ${r.status}`; a[k] = (a[k] ?? 0) + 1; return a; }, {});
  }, [w.id]);
  return (
    <LoadState state={state}>{(counts) => (
      <Card title="Consent and opt outs" sub="Recorded automatically (STOP/START replies, unsubscribe links, staff changes). Checked before every message.">
        {Object.keys(counts).length ? <Facts rows={Object.entries(counts).map(([k, v]) => [words(k), v])} /> : <Empty>No consent changes recorded yet.</Empty>}
      </Card>
    )}</LoadState>
  );
}

/* ---------- 12. Notifications ---------- */

function NotificationHistory({ w }) {
  const state = useAsync(() => supabase.from("staff_notifications").select("id, kind, severity, title, delivery_status, created_at, read_at").eq("business_id", w.id).order("created_at", { ascending: false }).limit(50).then(orThrow), [w.id]);
  return (
    <LoadState state={state}>{(rows) => (
      <Card title="Recent notifications" sub="Yours and business wide ones.">
        <Table rows={rows} empty="No notifications yet." columns={[["When", (n) => when(n.created_at)], ["What", (n) => n.title], ["Type", (n) => words(n.kind)],
          ["Email", (n) => words(n.delivery_status ?? "None")], ["Read", (n) => (n.read_at ? "Yes" : "No")]]} />
      </Card>
    )}</LoadState>
  );
}

/* ---------- 15. Help ---------- */

function HelpCenter() {
  const p = usePlatformInfo();
  return (
    <>
      <Card title="Get help from Zella Voice">
        <Facts rows={[["Email", p.support_email ?? "Not published yet"], ["Phone", p.support_phone ?? "Not published yet"], ["Website", p.website ?? "None"]]} />
      </Card>
      <Needs title="Guides are coming soon." have="Contact Zella Voice support, or open a support request." />
    </>
  );
}

function SupportTickets({ w, userId, kind = "support" }) {
  const state = useAsync(() => supabase.from("support_tickets").select("id, subject, status, priority, category, kind:metadata->>kind, created_at, resolved_at").eq("business_id", w.id).order("created_at", { ascending: false }).limit(50).then(orThrow), [w.id]);
  // a request of this form that may have been sent, from an earlier visit to this page: shown again, locked.
  // By the page, not the Type chosen in it: the page has to find it before anyone has chosen one
  const name = `${userId}:${w.id}:${kind}`;
  const [held] = useState(() => heldRequest(name));
  const form = useForm({ kind, subject: "", description: "", urgent: false }, held && { values: held.typed, error: held.message });
  const v = form.values;
  const [open, setOpen] = useState(null);   // the request whose conversation is shown (OPS-25)
  // the last one that failed, by its reference (supportRequest.js): Try again sends it with the same one. While it may
  // have arrived (unsure), the form only checks again, and nothing in it can be changed or thrown away
  const [last, setLast] = useState(held?.last ?? null);
  const [unsure, setUnsure] = useState(Boolean(held));
  const locked = unsure || form.busy;   // what was sent is what is shown
  const sent = useRef("");   // how the last one went, for the words shown once it is saved
  const send = async (x) => {
    try {
      const { arrived } = await requestOnce(requestIo(w), name, { typed: x, last, unsure,
        args: { p_business_id: w.id, p_kind: x.kind, p_subject: x.subject, p_description: x.description, p_details: { urgent: x.urgent } } });
      sent.current = arrived ? "The connection dropped, but your request arrived." : "Sent.";
      setLast(null); setUnsure(false);
    } catch (err) {
      setLast(err.last); setUnsure(err.unsure);
      throw err;
    }
    state.reload();
    return { subject: "", description: "", urgent: false };
  };
  return (
    <>
      <Card title={kind === "feedback" ? "Send feedback" : "New support request"}>
        {roleIn(w, ["viewer"]) ? <p className="zs-muted">Viewers can't send requests.</p> : <>
          <div className="zs-grid">
            <Field label="Type"><select value={v.kind} onChange={form.set("kind")} disabled={locked}>
              {REQUEST_KINDS.map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select></Field>
            <Field label="Subject"><input value={v.subject} onChange={form.set("subject")} maxLength={200} readOnly={locked} /></Field>
            <Field label="Details" full><textarea rows={4} value={v.description} onChange={form.set("description")} maxLength={5000} readOnly={locked} /></Field>
            {v.kind === "issue" && <label className="zs-check full"><input type="checkbox" checked={v.urgent} onChange={form.set("urgent")} disabled={locked} /><span>Urgent: calls or bookings aren't working</span></label>}
          </div>
          <SaveBar form={form} locked={unsure} label={unsure ? "Check again" : form.status.error ? "Try again" : "Send"} disabled={v.subject.trim().length < 3}
            onSave={() => form.save(send, () => `${sent.current} Zella Voice support replies here, under Your requests.`)} />
        </>}
      </Card>
      <LoadState state={state}>{(rows) => (
        <Card title="Your requests">
          <Table rows={rows} empty="No requests yet." columns={[["Subject", (t) => t.subject], ["Type", requestType], ["Priority", (t) => words(t.priority)],
            ["Status", (t) => <Pill tone={["resolved", "closed"].includes(t.status) ? "success" : "warning"}>{words(t.status)}</Pill>], ["Opened", (t) => when(t.created_at)],
            ["", (t) => <button type="button" className="zs-btn sm" onClick={() => setOpen(t)}>Conversation</button>]]} />
        </Card>
      )}</LoadState>
      {/* one thread per request (keyed by its id), so a draft written for one request is never sent with another */}
      {open && <TicketThread key={open.id} ticket={open} businessName={w.name} canReply={roleIn(w, ["owner", "admin", "manager"])} onClose={() => setOpen(null)} onAnswered={() => state.reload()} />}
      <Needs title="Attachments aren't available yet." have="Describe the problem in words, or ask support for an email address to send files to." />
    </>
  );
}

function SystemStatus({ w }) {
  const state = useAsync(() => rpc("zella_integration_summary", { p_business_id: w.id }), [w.id]);
  const p = usePlatformInfo();
  return (
    <LoadState state={state}>{(s) => (
      <>
        {p.maintenance && <Banner tone="warn">{p.maintenance.message}</Banner>}
        <Card title="Your services" sub="Checked live from your records.">
          <Table rowKey={(i) => i.key} rows={[{ key: "ai", label: "AI receptionist", ok: w.receptionist?.status === "active", detail: words(w.receptionist?.status ?? "not set up") }, ...s.items]}
            columns={[["Service", (i) => i.label], ["Status", (i) => <Pill tone={i.ok ? "success" : "warning"}>{i.ok ? "Working" : "Needs attention"}</Pill>], ["Detail", (i) => i.detail]]} />
        </Card>
      </>
    )}</LoadState>
  );
}

/* ---------- 13. Privacy ---------- */

function Privacy({ w, onOpenPerson, onNotice }) {
  return (
    <>
      {/* Recordings 30 days (longer on a plan or add-on that keeps them: zella_recording_period_days in
          sql/zella_vapi_recording_30_days.sql), transcripts 90 days, a canceled business 30 days: the owner's set periods
          (D-291), the call_recordings, call_transcripts and cancelled_business policy rows in sql/zella_retention_30_days.sql. Changing
          one needs the owner and changes these words in the same pull request; web/tests/retentionPeriods.test.mjs holds
          the words, tests/retention_30_days the database. */}
      <Card title="Your data">
        <Facts rows={[["Recordings and transcripts", "Managers and above"], ["Customer data requests", "Logged and handled below, within 30 days"], ["Erasing a customer", "Needs a second owner or admin when you have two"],
          ["Call recordings", "Kept 30 days after the call, or longer if your plan or add-on keeps them (90 days on Apex, 1 year on Custom or with longer storage). After that you can no longer play them here, and they are deleted from Zella Voice and from our phone provider once Zella Voice switches automatic deletion on (after legal review)"],
          ["Call transcripts", "Kept 90 days after the call, then deleted automatically once Zella Voice switches automatic deletion on (after legal review)"],
          ["If you cancel", "Records kept 30 days after you cancel, then scheduled for deletion."],
          ["If you delete your account", "Frozen at once, then deleted 30 days after Zella Voice confirms, unless you cancel"]]} />
      </Card>
      <Requests w={w} onOpenPerson={onOpenPerson} onNotice={onNotice} />
      <LegalDocs w={w} />
      <DeleteAccount w={w} />
    </>
  );
}

const Requests = ({ w, onOpenPerson, onNotice }) => (roleIn(w, DATA_RIGHTS_ROLES) ? <DataRightsList workspace={w} onOpenPerson={onOpenPerson} onNotice={onNotice} /> : <p className="zs-muted">Owners and admins handle customer data requests.</p>);

function LegalDocs({ w }) {
  const state = useAsync(async () => {
    const docs = orThrow(await supabase.from("legal_documents").select("id, kind, version, title, body, effective_at, requires_acceptance").order("kind"));
    const accepted = orThrow(await supabase.from("legal_acceptances").select("document_id").eq("business_id", w.id));
    return { docs, accepted: new Set(accepted.map((a) => a.document_id)) };
  }, [w.id]);
  const [open, setOpen] = useState(null);
  const [error, setError] = useState("");
  return (
    <LoadState state={state}>{({ docs, accepted }) => (
      <Card title="Zella Voice's policies" sub="The versions in effect.">
        <Banner tone="error">{error}</Banner>
        <Table rows={docs} empty="No policies published yet." columns={[["Policy", (d) => d.title], ["Version", (d) => d.version], ["Effective", (d) => when(d.effective_at)],
          ["Accepted for this business", (d) => (d.requires_acceptance ? (accepted.has(d.id) ? <Pill tone="success">Accepted</Pill> : roleIn(w, MANAGE)
            ? <button type="button" className="zs-btn sm primary" onClick={async () => { try { await rpc("zella_accept_legal_document", { p_document_id: d.id, p_business_id: w.id }); state.reload(); } catch (err) { setError(friendly(err)); } }}>Read and accept</button>
            : <Pill tone="warning">Waiting for an owner</Pill>) : "Not required")],
          ["", (d) => <button type="button" className="zs-btn sm" onClick={() => setOpen(open === d.id ? null : d.id)}>{open === d.id ? "Hide" : "Read"}</button>]]} />
        {open && <div className="zs-card" style={{ padding: 14, marginTop: 10, whiteSpace: "pre-wrap", maxHeight: 360, overflow: "auto" }}>{docs.find((d) => d.id === open)?.body}</div>}
      </Card>
    )}</LoadState>
  );
}

/* ---------- Registry ---------- */

// render: the page itself, or the tab of Settings that has it now (settings/crm/settingsModel.js)
const page = (key, label, render) => ({ key, label, render });

function registry(w) {
  const lead = roleIn(w, LEAD); const manage = roleIn(w, MANAGE);
  const only = (ok, el) => (ok ? el : <Banner tone="warn">Your role can't open this. Ask an owner or admin.</Banner>);
  return [
    { key: "profile", label: "Business profile", icon: "storefront", items: [
      page("info", "Business information", "business"),
      page("address", "Business address", "business"),
      page("hours", "Business hours", "hours"),
      page("locale", "Time zone and locale", "business"),
      page("branding", "Branding", "business"),
    ] },
    { key: "team", label: "Team and access", icon: "badge", items: [
      page("members", "Team members", (c) => only(manage, <OnStaffPage w={w} onGo={c.onGo} title="Your team and their access" detail="Invite, change a role, reassign work or remove access" />)),
      page("roles", "Roles and permissions", () => <RolesPermissions />),
      page("invitations", "Team invitations", (c) => only(manage, <OnStaffPage w={w} onGo={c.onGo} title="Pending invitations" detail="Send an invitation again or cancel it" />)),
      page("availability", "Staff availability", (c) => <OnStaffPage w={w} onGo={c.onGo} to="team?tab=schedule" title="Working hours, time off and on call" detail="Who works when, and who can be booked" />),
      page("assignment", "Default lead routing", () => <AssignmentSettings w={w} />),
      page("security", "Team security", (c) => only(manage, <><SecurityLogPage workspace={w} refreshKey={0} /><ApprovalsPage workspace={w} refreshKey={0} onNotice={c.onNotice} /></>)),
    ] },
    { key: "receptionist", label: "AI receptionist", icon: "record_voice_over", items: [
      page("overview", "AI receptionist overview", () => <ReceptionistOverview w={w} />),
      page("voice", "Voice and personality", (c) => only(lead, <OnItsPage w={w} onGo={c.onGo} title="Voice, greeting and tone" detail="How your AI receptionist sounds to callers" />)),
      page("languages", "Languages", (c) => <LanguagePanel w={w} onGo={c.onGo} />),
      page("services", "Services", "services"),
      page("knowledge", "Business knowledge", (c) => <OnItsPage w={w} onGo={c.onGo} to="knowledge" title="Knowledge base" detail="Unanswered questions and approved answers" />),
      page("website", "Website sources", () => <WebsiteSources w={w} />),
      page("calls", "Call handling", (c) => <ConfigFacts w={w} onGo={c.onGo} pick={(r) => callHandling(r)} />),
      page("escalation", "Escalation and fallback", (c) => <ConfigFacts w={w} onGo={c.onGo} pick={(r, _config, policy) => escalation(r, policy)} />),
      page("booking", "Booking rules", (c) => <Booking w={w} onGo={c.onGo} onNotice={c.onNotice} />),
      page("testing", "AI receptionist testing", () => <AiTesting w={w} />),
      page("versions", "Version history", (c) => only(lead, <OnItsPage w={w} onGo={c.onGo} to="receptionist?tab=versions" title="Versions" detail="What was published, by whom, and Restore" />)),
    ] },
    { key: "phone", label: "Phone system", icon: "call", items: [
      page("numbers", "Phone numbers", () => <PhoneNumbers w={w} />),
      page("setup", "Phone setup", () => <PhoneSetup w={w} />),
      page("routing", "Call routing", (c) => <ConfigFacts w={w} onGo={c.onGo} pick={(r, _config, policy) => [...callHandling(r).slice(0, 2), ...escalation(r, policy).slice(0, 2)]} />),
      page("usage", "Voice usage", () => <VoiceUsage w={w} />),
      page("recording", "Call recording and privacy", "communication"),
      page("troubleshooting", "Connection status", () => <PhoneTroubleshooting w={w} />),
    ] },
    { key: "billing", label: "Billing and subscription", icon: "credit_card", items: [
      page("plan", "Current plan", (c) => <CurrentPlan w={w} onReload={c.onReload} />),
      page("usage", "Usage and charges", () => <VoiceUsage w={w} />),
      page("calling", "Calling usage", () => <BusinessCallingUsage w={w} />),
      page("protection", "AI usage protection", () => <UsageProtection w={w} />),
      page("invoices", "Invoices and payments", () => <PaymentsSettingsPanel w={w} />),
      page("balances", "Balances and packs", () => <BillingBalancesPanel w={w} />),
      page("spend-cap", "Spend cap", () => <SpendCapPanel w={w} />),
      page("auto-reload", "Auto reload", () => <AutoReloadPanel w={w} />),
      page("offers", "Offers and promo codes", () => <BusinessOffersSettings w={w} />),
      page("changes", "Plan changes", (c) => <PlanChangesPanel w={w} onGo={c.onGo} />),
      page("cancellation", "Cancellation", (c) => <Cancellation w={w} userId={c.userId} />),
    ] },
    { key: "calendar", label: "Calendar and appointments", icon: "calendar_today", items: [
      page("connections", "Calendar connections", () => <CalendarConnections w={w} />),
      page("settings", "Appointment settings", (c) => <AppointmentSettings onGo={c.onGo} />),
      page("rules", "Scheduling rules", () => <Card title="How scheduling works"><Facts rows={[["Double booking", "Prevented: overlapping appointments and blocked times are refused"], ["Staff", "Only during each person's working hours"], ["Time zone", formatTimeZone(w.timezone)], ["Holidays", "Closed days from Business hours"]]} /></Card>),
      page("notifications", "Appointment notifications", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />),
    ] },
    { key: "crm", label: "CRM and customers", icon: "group", items: [
      page("records", "Records and duplicates", (c) => <CustomerRecords w={w} records={c.records} onNotice={c.onNotice} />),
      page("leads", "Lead source report", () => only(manage, <LeadSourcesPage workspace={w} refreshKey={0} />)),
      page("forms", "Website forms", "leads"),
      page("assignment", "Lead assignment rules", "leads"),
      page("questions", "Qualifying questions", "leads"),
      page("fields", "Custom fields", (c) => <RecordSettingsPage workspace={w} types={c.records.types} canManage={lead} onNotice={c.onNotice} onChanged={c.records.reload} loadError={c.records.error} />),
      page("export", "Import and export", () => <><DataExport w={w} /><BillingNeeds title="Importing isn't available yet." have="Add people one at a time, or ask the Zella Voice team to import a file for you." /></>),
      page("communication", "Consent and opt outs", () => <Communication w={w} />),
    ] },
    { key: "industry", label: "Industry and workflows", icon: "tune", items: [
      page("profile", "Industry profile", "business"),
      page("tables", "Tables and seating", (c) => <TableSetup workspace={w} onNotice={c.onNotice} />),
      page("capabilities", "Business capabilities", (c) => <CapabilitiesPanel w={w} onReload={c.onReload} />),
      page("terminology", "Terminology", "business"),
      page("fields", "Industry fields", (c) => <RecordSettingsPage workspace={w} types={c.records.types} canManage={lead} onNotice={c.onNotice} onChanged={c.records.reload} loadError={c.records.error} />),
      page("workflows", "Workflow rules", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />),
      page("services", "Service catalog", "services"),
      page("modules", "Modules", (c) => <BusinessModulesPanel w={w} onGo={c.onGo} />),
    ] },
    { key: "automations", label: "Automations", icon: "bolt", items: [
      page("library", "Automation library", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />),
      page("events", "Event based automations", () => <Card title="What starts an automation"><Facts rows={[["New lead", "Fast callback, follow ups"], ["Missed call", "Callback and text when allowed"], ["Appointment booked or moved", "Confirmation and reminders"], ["Appointment canceled", "Waitlist offer"], ["Follow up due", "Quote and lead follow ups"], ["Status changes", "Industry rules"]]} /></Card>),
      page("history", "Automation history", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />),
      page("suggestions", "Service recommendations", () => <CrossSellPanel w={w} />),
      page("recovery", "Failure recovery", (c) => only(lead, <Card title="Failure recovery"><SendingFailed workspace={w} refreshKey={0} onNotice={c.onNotice} /></Card>)),
    ] },
    // hidden below Admin (ARCHITECTURE §27): the server refuses their changes too
    manage && { key: "integrations", label: "Integrations", icon: "extension", items: [
      page("available", "Integrations", (c) => <IntegrationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />),
      page("calendar", "Calendar accounts", () => <CalendarConnections w={w} />),
      page("health", "Connection status", () => <PhoneTroubleshooting w={w} />),
    ] },
    { key: "messages", label: "SMS, email and messages", icon: "forum", items: [
      page("config", "Text messaging", (c) => <MessagingSetup w={w} onGo={c.onGo} />),
      page("business-email", "Email address", () => <BusinessEmailPanel w={w} />),
      page("templates", "Message templates", () => <Templates w={w} />),
      page("rules", "Sending rules", () => <Card title="Rules every message follows"><Facts rows={[["Consent", "Checked before every text and email"], ["Opt out", "STOP, unsubscribe links"], ["Quiet hours", "No texts late at night, business time"], ["Duplicates", "The same message isn't sent twice"]]} /></Card>),
      page("reviews", "Review link", "communication"),
      page("history", "Delivery history", (c) => <MessagesPage embedded key={w.id} workspace={w} userId={c.userId} refreshKey={0} onNotice={c.onNotice} onOpenPerson={c.onOpenPerson} />),
    ] },
    { key: "notifications", label: "Notifications", icon: "notifications", items: [
      page("team", "Team notification rules", "notifications"),
      page("usage", "Usage notifications", "notifications"),
      page("history", "Notification history", () => <NotificationHistory w={w} />),
    ] },
    { key: "security", label: "Security and privacy", icon: "shield", items: [
      page("account", "Account security", (c) => <AccountSecurityPanel email={c.email} />),
      page("team", "Team access", (c) => only(manage, <OnStaffPage w={w} onGo={c.onGo} title="Your team and their access" detail="Invite, change a role or remove access" />)),
      page("privacy", "Data retention", (c) => <Privacy w={w} onOpenPerson={c.onOpenPerson} onNotice={c.onNotice} />),
      page("requests", "Data requests", (c) => <Requests w={w} onOpenPerson={c.onOpenPerson} onNotice={c.onNotice} />),
      page("legal", "Legal documents", () => <LegalDocs w={w} />),
      page("delete", "Delete business", () => <DeleteAccount w={w} />),
      page("audit", "Security log", () => only(manage, <><SupportAccessPanel w={w} /><SecurityLogPage workspace={w} refreshKey={0} /></>)),
      page("data", "Data management", () => <DataExport w={w} />),
    ] },
    { key: "reports", label: "Reports and preferences", icon: "monitoring", items: [
      page("reporting", "Reporting preferences", "notifications"),
      page("performance", "Business performance", () => only(lead, <ReportsPage workspace={w} refreshKey={0} />)),
      page("export", "Data export", () => <DataExport w={w} />),
    ] },
    { key: "help", label: "Help and support", icon: "help", items: [
      page("center", "Help center", () => <HelpCenter />),
      page("tickets", "Support requests", (c) => <SupportTickets w={w} userId={c.userId} />),
      page("status", "System status", () => <SystemStatus w={w} />),
      page("feedback", "Feedback", (c) => <SupportTickets w={w} userId={c.userId} kind="feedback" />),
    ] },
    { key: "me", label: "Personal profile", icon: "person", items: [
      page("profile", "My profile", (c) => <MyProfilePanel email={c.email} />),
      page("security", "Personal security", (c) => <AccountSecurityPanel email={c.email} />),
      page("appearance", "Appearance", () => <AppearancePanel />),
      page("logout", "Sign out", (c) => <SignOutPanel who="you" onSignOut={c.onSignOut} signOutError={c.signOutError} />),
    ] },
  ].filter(Boolean);
}

// What really happens to texts and emails for this business, from the server (zella_messaging_status), not a fixed
// description: until sending is switched on for Zella Voice, messages are recorded but not sent.
function MessagingSetup({ w, onGo }) {
  const state = useAsync(() => supabase.rpc("zella_messaging_status", { p_business_id: w.id }).then(orThrow), [w.id]);
  return (
    <>
    <TextingRegistrationCard w={w} onGo={onGo} />
    <LoadState state={state}>{(m) => (
      <Card title="Messaging">
        <Facts rows={[
          ["Texts", !w.phone_connected ? "Start once your number is connected"
            : m?.texts ? "Sent from your Zella Voice number" : "Not sent yet: Zella Voice hasn't switched text sending on. Each text is recorded so you can see what would go out."],
          ["Email", m?.emails ? "Sent with your business name" : "Not sent yet: Zella Voice hasn't switched email sending on. Each email is recorded."],
          ["Marketing texts", "Off"],
          ["Quiet hours", "Texts wait until morning"],
        ]} />
      </Card>
    )}</LoadState>
    </>
  );
}

function Templates({ w }) {
  const state = useAsync(async () => {
    const [business, rows] = await Promise.all([
      supabase.from("businesses").select("industry_id").eq("id", w.id).maybeSingle().then(orThrow),
      supabase.from("message_templates").select("id, business_id, industry_id, key, channel, locale, purpose, subject, body, version, status")
        .or(`business_id.eq.${w.id},business_id.is.null`).order("key").then(orThrow),
    ]);
    return templatesForBusiness(rows, w.id, business?.industry_id ?? null);
  }, [w.id]);
  const [open, setOpen] = useState(null);
  return (
    <>
      <LoadState state={state}>{(rows) => (
        <Card title="Templates" sub={`Templates for ${w.name}. Where you have your own version, it's the one in use.`}>
          <Table rows={rows} empty="No templates." columns={[["Message", (t) => words(t.key)], ["Channel", (t) => words(t.channel)], ["Source", (t) => t.source], ["In use", (t) => (t.inUse ? "Yes" : "No")],
            ["Status", (t) => words(t.status)], ["", (t) => <button type="button" className="zs-btn sm" onClick={() => setOpen(open === t.id ? null : t.id)}>{open === t.id ? "Hide" : "Preview"}</button>]]} />
          {open && (() => { const t = rows.find((x) => x.id === open); return <div className="zs-card" style={{ padding: 12, marginTop: 10 }}>{t.subject && <strong>{t.subject}</strong>}<p style={{ whiteSpace: "pre-wrap" }}>{t.body}</p></div>; })()}
        </Card>
      )}</LoadState>
      <BillingNeeds title="Editing templates here isn't available yet." have="Suggested messages (under Messages) can be reviewed before they send." />
    </>
  );
}

export function BusinessSettingsPage({ workspace, email, userId, records, onSignOut, signOutError, section, sub, base, onGo, onReload, onOpenPerson, onNotice, onTest }) {
  const all = registry(workspace);
  return <SettingsHub workspace={workspace} registry={settingsFor(workspace.role, all)} refused={refusedFor(workspace.role, all, section, sub)} section={section} sub={sub} base={base} onTest={onTest}
    context={{ email, userId, records, onSignOut, signOutError, onGo, onReload, onOpenPerson, onNotice }} />;
}
