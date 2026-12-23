import { useEffect, useRef, useState } from "react";
import { exportCsv } from "./csvExport";
import { zoneDay } from "./lib/time";
import { templatesForBusiness } from "./templatePrecedence.js";
import { supabase } from "./supabase";
import { Icon } from "./BusinessUI";
import { friendly, orThrow } from "./BusinessShared";
import { TimeZoneSelect } from "./formFields";
import { ReviewLinkPanel } from "./BusinessDrafts";
import { makeTerm } from "./businessWorkspace";
import { moduleName } from "./industryModules";
import { DATA_RIGHTS_ROLES, DataRightsList } from "./BusinessDataRights";
import { emergencyFact } from "./emergencyPolicy.js";
import { useEmergencyPolicy } from "./useEmergencyPolicy.js";
import { HoursSection } from "./BusinessHours";
import { AccessPage, ApprovalsPage, SecurityLogPage } from "./BusinessAccess";
import NumberMovesPanel from "./settings/NumberMovesPanel";
import TextingRegistrationCard from "./settings/TextingRegistrationCard";
import SupportAccessPanel from "./settings/SupportAccessPanel";
import { TeamPage } from "./BusinessTeam";
import DeleteAccount from "./settings/DeleteAccount";
import { KnowledgePage } from "./BusinessKnowledge";
import { RecordSettingsPage } from "./BusinessRecords";
import { IntegrationsPage, LeadSourcesPage, ReportsPage } from "./BusinessMore";
import { AutomationsPage } from "./BusinessControls";
import { TableSetup } from "./BusinessTables";
import { ReceptionistEditor } from "./BusinessReceptionist";
import { LanguagePanel } from "./settings/LanguagePanel";
import { VoicePanel } from "./settings/VoicePanel";
import { CrossSellPanel } from "./settings/CrossSellPanel";
import { MessagesPage } from "./messages/MessagesPage";
import { SendingFailed } from "./messages/SendingFailed";
import SettingsWorkspace from "./settings/SettingsWorkspace";
import { refusedFor, settingsFor } from "./settings/settingsAccess";
import { AccountSecurityPanel, MyProfilePanel, SignOutPanel, uploadImage } from "./settings/PersonalPanels";
import { AppearancePanel } from "./settings/AppearancePanel";
import { Banner, Card, Confirm, Empty, Facts, Field, LinkRows, LoadState, Needs, Pill, SaveBar, Table, useAsync, useForm, when, words } from "./settings/SettingsKit";
import { usePlatformInfo } from "./platformInfo";
import { REQUEST_KINDS, requestType } from "./supportLabels";
import { heldRequest, requestOnce } from "./settings/supportRequest";
import { BusinessModulesPanel } from "./settings/BusinessModulesPanel";
import { BusinessEmailPanel } from "./settings/BusinessEmailPanel";
import TicketThread from "./settings/panels/TicketThread";
import { CallContentAccess, CapabilitiesPanel } from "./settings/CapabilitiesPanel";
import { BusinessCallingUsage } from "./settings/CallingUsagePanels";
import { AutoReloadPanel, BillingBalancesPanel, BillingPlanPanel, PaymentsSettingsPanel, SpendCapPanel } from "./settings/BillingPanels";
import { AssignmentSettings, BusinessOffersSettings, LeadQuestions, LeadRules, WebsiteForms, WebsiteSources } from "./settings/BusinessLeadPanels";
import { formatTimeZone } from "./lib/format";
import PlanChangesPanel from "./settings/PlanChangesPanel";

// Business Settings: one Settings item in the CRM sidebar opens this workspace,
// with 16 categories at /app/settings/<category>/<page>. Everything saves
// through database functions or row-level-secured tables that check this
// person's membership and role; nothing here reaches another business.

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
const settingsOf = (w) => rpc("zella_business_settings", { p_business_id: w.id });
const entitlementsOf = (w) => rpc("zella_business_entitlements", { p_business_id: w.id });
const noRole = (who = "an owner or admin") => <Banner tone="warn">Only {who} can change this. You can see it.</Banner>;

/* ---------- Daily report schedule (sql/zella_report_schedules.sql) ---------- */

const HOURS_OF_DAY = Array.from({ length: 24 }, (_, h) => [h, `${h % 12 || 12} ${h < 12 ? "AM" : "PM"}`]);
const REPORT_STATUS = { sent: "Sent", nothing_to_report: "Nothing to report", failed: "Failed", missed: "Missed (Zella Voice was not running at that time)" };

function ReportSchedule({ w }) {
  // the server shows the schedule to owners, admins and managers (only owners and admins change it); staff and
  // viewers get the explanation, not a failed load
  const canSee = roleIn(w, LEAD);
  const state = useAsync(() => (canSee ? rpc("zella_report_schedules", { p_business_id: w.id }) : Promise.resolve([])), [w.id, canSee]);
  if (!canSee) return <Card title="Daily report" sub="Sent in the CRM once a day, in your business time zone."><Banner tone="warn">Only owners, admins and managers can see the daily report.</Banner></Card>;
  return (
    <LoadState state={state}>{(rows) => <ReportScheduleForm w={w} row={(rows ?? []).find((r) => r.kind === "daily_summary")} onSaved={state.reload} />}</LoadState>
  );
}

function ReportScheduleForm({ w, row, onSaved }) {
  const canEdit = roleIn(w, MANAGE);
  const form = useForm({
    enabled: row?.enabled === true,
    hour: Number.isInteger(row?.local_hour) ? String(row.local_hour) : "",
    roles: row?.recipient_roles ?? ["owner"],
    period: row?.period ?? "yesterday",
  });
  const v = form.values;
  const toggleRole = (role) => form.setValues((f) => ({ ...f, roles: f.roles.includes(role) ? f.roles.filter((r) => r !== role) : [...f.roles, role] }));
  const fmtWhen = (t) => t ? new Date(t).toLocaleString([], { timeZone: row?.timezone, dateStyle: "medium", timeStyle: "short" }) : "";
  return (
    <Card title="Daily report" sub={`Sent in the CRM once a day at the time you choose, in your business time zone${row?.timezone ? ` (${row.timezone})` : ""}.`}>
      {!canEdit && noRole()}
      <fieldset disabled={!canEdit} style={{ border: 0, padding: 0, margin: 0 }}>
        <div className="zs-grid">
          <Field label="Send the daily report"><label><input type="checkbox" checked={v.enabled} onChange={form.set("enabled")} /> On</label></Field>
          <Field label="Time" hint={v.enabled && v.hour === "" ? "Choose a time to switch it on." : "Business time."}>
            <select value={v.hour} onChange={form.set("hour")}>
              <option value="">Choose a time</option>
              {HOURS_OF_DAY.map(([h, label]) => <option key={h} value={String(h)}>{label}</option>)}
            </select>
          </Field>
          <Field label="Covers">
            <select value={v.period} onChange={form.set("period")}>
              <option value="yesterday">The previous day</option>
              <option value="last_24_hours">The last 24 hours</option>
            </select>
          </Field>
          <Field label="Who receives it" full>
            {[["owner", "Owners"], ["admin", "Admins"], ["manager", "Managers"]].map(([role, label]) => (
              <label key={role} style={{ marginRight: 14 }}><input type="checkbox" checked={v.roles.includes(role)} onChange={() => toggleRole(role)} /> {label}</label>
            ))}
          </Field>
        </div>
      </fieldset>
      <Facts rows={[
        ["Next report", row?.enabled && row?.next_run_at ? fmtWhen(row.next_run_at) : "Not scheduled"],
        ["Last report", row?.last_run ? `${REPORT_STATUS[row.last_run.status] ?? row.last_run.status}, ${row.last_run.date}${row.last_run.error ? ` (${row.last_run.error})` : ""}` : "None yet"],
      ]} />
      {canEdit && <SaveBar form={form} disabled={(v.enabled && v.hour === "") || !v.roles.length} onSave={() => form.save(async (x) => {
        const patch = { enabled: x.enabled, recipient_roles: x.roles, period: x.period };
        if (x.hour !== "") patch.local_hour = Number(x.hour);
        await rpc("zella_set_report_schedule", { p_business_id: w.id, p_kind: "daily_summary", p_patch: patch });
        onSaved();
      })} />}
    </Card>
  );
}

/* ---------- 1. Business profile ---------- */

function ProfileForm({ w, initial, fields, render, title, sub }) {
  const canEdit = roleIn(w, MANAGE);
  const form = useForm(Object.fromEntries(fields.map((k) => [k, initial[k] ?? ""])));
  return (
    <Card title={title} sub={sub}>
      {!canEdit && noRole()}
      <fieldset disabled={!canEdit} style={{ border: 0, padding: 0, margin: 0 }}>{render(form)}</fieldset>
      {canEdit && <SaveBar form={form} onSave={() => form.save(async (v) => {
        const all = { ...initial, ...v };
        await rpc("zella_save_business_profile", { p_business_id: w.id, p_fields: all });
      })} />}
    </Card>
  );
}

function BusinessInfo({ w, onReload }) {
  const state = useAsync(() => settingsOf(w), [w.id]);
  const [logo, setLogo] = useState({ busy: false, error: "", url: null });
  return (
    <LoadState state={state}>{(s) => (
      <>
        <ProfileForm w={w} initial={s.business} title="Business information" sub="Your AI receptionist and your messages use these details."
          fields={["name", "legal_name", "business_type", "description", "website", "email", "phone", "alternate_phone"]}
          render={(f) => (
            <div className="zs-grid">
              <Field label="Business name"><input value={f.values.name} onChange={f.set("name")} maxLength={200} /></Field>
              <Field label="Legal business name"><input value={f.values.legal_name} onChange={f.set("legal_name")} maxLength={200} /></Field>
              <Field label="Industry" hint="Set by the Zella Voice team when your workspace was created."><input value={s.business.industry ?? w.industry ?? ""} disabled readOnly /></Field>
              <Field label="Business type" hint="For example: family clinic, 24 hour plumbing."><input value={f.values.business_type} onChange={f.set("business_type")} maxLength={80} /></Field>
              <Field label="Description" full hint="One or two sentences about what you do."><textarea rows={3} value={f.values.description} onChange={f.set("description")} maxLength={1000} /></Field>
              <Field label="Website"><input value={f.values.website} onChange={f.set("website")} inputMode="url" placeholder="https://" /></Field>
              <Field label="Business email"><input type="email" value={f.values.email} onChange={f.set("email")} /></Field>
              <Field label="Primary phone" hint="With country code."><input value={f.values.phone} onChange={f.set("phone")} inputMode="tel" placeholder="+15551234567" /></Field>
              <Field label="Alternate phone"><input value={f.values.alternate_phone} onChange={f.set("alternate_phone")} inputMode="tel" placeholder="+15551234567" /></Field>
            </div>
          )} />
        <Card title="Business logo" sub="PNG, JPEG or WebP, up to 2 MB. Shown in your workspace.">
          {(() => { const url = logo.url ?? s.business.logo_url; return url ? <img src={url} alt="Business logo" style={{ maxHeight: 64 }} /> : <Empty>No logo yet.</Empty>; })()}
          {roleIn(w, MANAGE) && <p style={{ marginTop: 10 }}>
            <label className="zs-btn sm">{logo.busy ? "Uploading…" : "Upload logo"}
              <input type="file" hidden accept="image/png,image/jpeg,image/webp" disabled={logo.busy} onChange={async (e) => {
                const file = e.target.files?.[0]; if (!file) return;
                setLogo({ busy: true, error: "", url: null });
                try { const url = await uploadImage(`business/${w.id}/logo`, file); await rpc("zella_set_business_logo", { p_business_id: w.id, p_url: url }); setLogo({ busy: false, error: "", url }); onReload?.(); }
                catch (err) { setLogo({ busy: false, error: err.message, url: null }); }
              }} />
            </label>
          </p>}
          <Banner tone="error">{logo.error}</Banner>
        </Card>
      </>
    )}</LoadState>
  );
}

function BusinessAddress({ w }) {
  const state = useAsync(() => settingsOf(w), [w.id]);
  return (
    <LoadState state={state}>{(s) => (
      <>
        <ProfileForm w={w} initial={s.business} title="Business address" fields={["address_line_1", "address_line_2", "city", "state", "postal_code", "country"]}
          render={(f) => (
            <div className="zs-grid">
              <Field label="Street address" full><input value={f.values.address_line_1} onChange={f.set("address_line_1")} autoComplete="address-line1" /></Field>
              <Field label="Suite or unit" full><input value={f.values.address_line_2} onChange={f.set("address_line_2")} autoComplete="address-line2" /></Field>
              <Field label="City"><input value={f.values.city} onChange={f.set("city")} /></Field>
              <Field label="State"><input value={f.values.state} onChange={f.set("state")} /></Field>
              <Field label="ZIP code"><input value={f.values.postal_code} onChange={f.set("postal_code")} inputMode="numeric" /></Field>
              <Field label="Country" hint="Two letters, like US."><input value={f.values.country} maxLength={2} onChange={(e) => f.set("country")(e.target.value.toUpperCase())} /></Field>
            </div>
          )} />
        <Needs title="Service areas aren't available yet." have="Add the areas you cover to Knowledge so your AI receptionist can answer questions about them." />
      </>
    )}</LoadState>
  );
}

function BusinessHours({ w }) {
  const state = useAsync(() => settingsOf(w), [w.id]);
  return (
    <>
      <LoadState state={state}>{(s) => <HoursSection key={JSON.stringify(s.hours) + JSON.stringify(s.closures)} workspace={w} settings={s} onSaved={state.reload} />}</LoadState>
      <Card title="Breaks and emergencies">
        <Facts rows={[["Break periods", "Add a second time range on the same day, for example 9 to 12 and 1 to 5"], ["Emergency calls", "AI receptionist, Escalation and fallback decides who is alerted at once"]]} />
      </Card>
    </>
  );
}

/* ---------- Services the AI receptionist offers ---------- */
// Read and saved with zella_business_services_get / _save (sql/zella_voice_assistant.sql). The receptionist lists
// them on calls, asks which one the caller wants and books it with its length; a price is only quoted when given.
const blankService = () => ({ name: "", duration_minutes: "", price: "", description: "" });
const asRow = (s) => ({ name: s.name ?? "", duration_minutes: s.duration_minutes ? String(s.duration_minutes) : "", price: s.price ?? "", description: s.description ?? "" });

function ServicesPanel({ w }) {
  const state = useAsync(() => rpc("zella_business_services_get", { p_business_id: w.id }), [w.id]);
  return <LoadState state={state}>{(d) => <ServicesEditor key={JSON.stringify(d.services)} w={w} data={d} />}</LoadState>;
}

function ServicesEditor({ w, data }) {
  const form = useForm({ rows: (data.services ?? []).map(asRow) });
  const rows = form.values.rows;
  const edit = data.can_edit;
  const setRow = (i, key) => (e) => form.setValues((v) => ({ rows: v.rows.map((r, j) => (j === i ? { ...r, [key]: e.target.value } : r)) }));
  const badLength = (r) => r.duration_minutes !== "" && !(/^\d{1,3}$/.test(r.duration_minutes) && Number(r.duration_minutes) >= 5 && Number(r.duration_minutes) <= 480);
  const invalid = rows.some(badLength) || rows.some((r) => !r.name.trim() && (r.price || r.description || r.duration_minutes));
  async function save() {
    await form.save(async (v) => {
      const next = await rpc("zella_business_services_save", { p_business_id: w.id, p_services: v.rows.filter((r) => r.name.trim()).map((r) => ({
        name: r.name.trim(), duration_minutes: r.duration_minutes ? Number(r.duration_minutes) : null, price: r.price.trim(), description: r.description.trim(),
      })) });
      return { rows: (next.services ?? []).map(asRow) };
    }, "Saved. The AI receptionist uses these the next time its settings are sent to the phone line.");
  }
  return (
    <Card title="Services" sub="What callers can ask about and book. Your AI receptionist names these services, asks which one the caller wants, and books it for the right length. It quotes a price only when you enter one.">
      {!edit && <Banner tone="warn">Only an owner or admin can change services. You can see them.</Banner>}
      {rows.length === 0 && <Empty title="No services yet">Add the services callers can book, like "Haircut, 30 minutes".</Empty>}
      {rows.map((r, i) => (
        <div key={i} className="zs-grid" style={{ marginBottom: 12, paddingBottom: 12, borderBottom: "1px solid var(--zs-line, rgba(0,0,0,.08))" }}>
          <Field label="Service name"><input value={r.name} onChange={setRow(i, "name")} maxLength={120} disabled={!edit} placeholder={i === 0 ? "Haircut" : ""} /></Field>
          <Field label="Length (minutes)" error={badLength(r) ? "Between 5 and 480." : ""}><input value={r.duration_minutes} onChange={setRow(i, "duration_minutes")} inputMode="numeric" maxLength={3} disabled={!edit} placeholder={i === 0 ? "30" : ""} /></Field>
          <Field label="Price (optional)" hint="Leave empty if the AI receptionist shouldn't quote one."><input value={r.price} onChange={setRow(i, "price")} maxLength={60} disabled={!edit} placeholder={i === 0 ? "$25" : ""} /></Field>
          <Field full label="Description (optional)"><input value={r.description} onChange={setRow(i, "description")} maxLength={600} disabled={!edit} placeholder={i === 0 ? "Wash, cut and style" : ""} /></Field>
          {edit && <div className="zs-actions"><button type="button" className="zs-btn sm danger-outline" onClick={() => form.setValues((v) => ({ rows: v.rows.filter((_, j) => j !== i) }))}>Remove service</button></div>}
        </div>
      ))}
      {edit && rows.length < 100 && <div className="zs-actions" style={{ marginBottom: 10 }}><button type="button" className="zs-btn" onClick={() => form.setValues((v) => ({ rows: [...v.rows, blankService()] }))}>Add a service</button></div>}
      {edit && <SaveBar form={form} onSave={save} disabled={invalid} />}
    </Card>
  );
}

function TimezoneLocale({ w }) {
  const state = useAsync(() => settingsOf(w), [w.id]);
  return (
    <LoadState state={state}>{(s) => (
      <>
        <ProfileForm w={w} initial={s.business} title="Time zone" sub="Appointments, hours, reminders and reports all use this time zone." fields={["timezone"]}
          render={(f) => <div className="zs-field"><span>Business time zone</span><TimeZoneSelect label="Business time zone" value={f.values.timezone || w.timezone} onChange={f.set("timezone")} /></div>} />
        <Card title="Formats"><Facts rows={[["Date format", "Oct 26, 2026"], ["Time format", "3:04 PM"], ["Language", "English (US)"], ["Currency", "USD"]]} /></Card>
        <Needs title="Other languages, formats and currencies aren't available yet." have="Everything is in US English and US formats." />
      </>
    )}</LoadState>
  );
}

function Branding({ w, onGo }) {
  return (
    <>
      <Card title="How customers see you">
        <Facts rows={[["Brand name", w.name], ["Text messages", `Sent as ${w.name}`], ["Emails", `Sent with ${w.name} as the sender name`], ["Logo", "Business information"]]} />
      </Card>
      <LinkRows rows={[{ title: "Change the logo or name", detail: "Business information", onClick: () => onGo("settings/profile/info") }]} />
      <Needs title="Brand colors and branded emails aren't available yet." have="Your name and logo are used. Zella Voice's own branding never replaces yours." />
    </>
  );
}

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

function ReceptionistEdit({ w, onNotice }) {
  const state = useAgent(w);
  return (
    <LoadState state={state}>{(d) => (d.agent
      ? <><ReceptionistEditor workspace={w} agent={d.agent} onNotice={onNotice} stacked />
        <VoicePanel businessId={w.id} /></>
      : <Empty title="No AI receptionist yet" />)}</LoadState>
  );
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
          <LinkRows rows={[{ title: roleIn(w, MANAGE) ? "Change these" : "See all of them", detail: "Voice and personality: instructions, after hours, hand over and emergencies", onClick: () => onGo("settings/receptionist/voice") }]} />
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

function Booking({ w, onGo }) {
  const state = useAgent(w);
  return (
    <LoadState state={state}>{(d) => (
      <>
        <Card title="Booking by phone" sub="The AI receptionist only offers times the calendar shows as free and never says booked until the calendar confirms.">
          <Facts rows={[["Can book", (d.config?.capabilities ?? []).includes?.("book_appointments") ? "Yes" : "Set by your setup"],
            ["Rules", d.config?.appointment_rules ? JSON.stringify(d.config.appointment_rules).slice(0, 200) : "Your opening hours, team hours and blocked times"]]} />
        </Card>
        <LinkRows rows={[{ title: "Hours and holidays", detail: "Business profile", onClick: () => onGo("settings/profile/hours") }, { title: "Team availability", detail: "Team and access", onClick: () => onGo("settings/team/availability") }]} />
        <Needs title="Minimum notice, buffers and appointment types aren't editable yet." have="Booking uses your hours, each person's working hours and blocked times, and prevents double booking." />
      </>
    )}</LoadState>
  );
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

function Recording({ w }) {
  return (
    <>
      <Card title="Recordings and transcripts">
        <Facts rows={[["Who can listen and read", "Owners, admins and managers, and staff if you allow it below (Zella Voice checks this on every change)"], ["Kept", "With the call, until the customer is erased"], ["Your role", words(w.role)]]} />
      </Card>
      <CallContentAccess w={w} />
      <Needs title="Turning recording off and the spoken disclosure aren't settings yet." have="Recording follows the voice provider's setting for your number.">Laws on recording calls differ by state; some need everyone's consent. Check what applies to you.</Needs>
    </>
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

/* ---------- 8. Industry ---------- */

const TERM_KEYS = [["customer", "One customer"], ["customers", "Customers"], ["appointment", "One appointment"], ["appointments", "Appointments"], ["staff", "One team member"], ["staff_plural", "Team members"],
  ["service", "One service"], ["services", "Services"], ["job", "One job"], ["jobs", "Jobs"]];

function Terminology({ w, onReload }) {
  const term = makeTerm(w);
  const form = useForm(Object.fromEntries(TERM_KEYS.map(([k]) => [k, term(k)])));
  const canEdit = roleIn(w, MANAGE);
  return (
    <Card title="Words your workspace uses" sub={`Starting words come from ${w.industry ?? "your industry"}. Changes show everywhere after saving.`}>
      {!canEdit && noRole()}
      <div className="zs-grid">{TERM_KEYS.map(([k, label]) => <Field key={k} label={label}><input value={form.values[k]} onChange={form.set(k)} maxLength={40} disabled={!canEdit} /></Field>)}</div>
      {canEdit && <SaveBar form={form} onSave={() => form.save(async (v) => { await rpc("zella_save_terminology", { p_business_id: w.id, p_words: v }); onReload?.(); })} />}
    </Card>
  );
}

function IndustryProfile({ w }) {
  return (
    <Card title="Industry profile">
      <Facts rows={[["Industry", w.industry ?? "None"], ["Modules switched on", (w.modules ?? []).map(moduleName).filter(Boolean).join(", ") || "None"], ["Words", "Industry and workflows, Terminology"], ["Setup", words(w.onboarding_status ?? "")]]} />
    </Card>
  );
}

/* ---------- 12. Notifications ---------- */

function TeamNotificationRules({ onGo }) {
  return (
    <>
      <Card title="Who is told">
        <Facts rows={[["Business wide alerts", "Owners and admins"], ["Assigned work", "The person it's assigned to"], ["Escalations", "Owners and admins, urgent"], ["Each automation", "Its own 'Tell the owner by' choice (text, email or both)"]]} />
      </Card>
      <LinkRows rows={[{ title: "Per automation choices", detail: "Automations", onClick: () => onGo("settings/automations/library") }]} />
    </>
  );
}

function UsageNotifications({ w, onGo }) {
  const state = useAsync(() => rpc("zella_usage_preferences", { p_business_id: w.id }), [w.id]);
  return (
    <LoadState state={state}>{(p) => (
      <>
        <Card title="Usage notices"><Facts rows={[["AI minutes", `At ${p.notify_thresholds.join(", ")}% of your allowance`], ["Who", "Owners"], ["Failed payments", "Sent by the payment provider once billing is connected"]]} /></Card>
        <LinkRows rows={[{ title: "Change thresholds", detail: "Billing and subscription, AI usage protection", onClick: () => onGo("settings/billing/protection") }]} />
      </>
    )}</LoadState>
  );
}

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
      {roleIn(w, DATA_RIGHTS_ROLES) ? <DataRightsList workspace={w} onOpenPerson={onOpenPerson} onNotice={onNotice} /> : <p className="zs-muted">Owners and admins handle customer data requests.</p>}
      <LegalDocs w={w} />
      <DeleteAccount w={w} />
    </>
  );
}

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

const page = (key, label, render, keywords = "") => ({ key, label, render, keywords });
const lazyNeeds = (title, have, body) => () => <BillingNeeds title={title} have={have}>{body}</BillingNeeds>;

function registry(w) {
  const lead = roleIn(w, LEAD); const manage = roleIn(w, MANAGE);
  const only = (ok, el) => (ok ? el : <Banner tone="warn">Your role can't open this. Ask an owner or admin.</Banner>);
  return [
    { key: "profile", label: "Business profile", icon: "storefront", items: [
      page("info", "Business information", (c) => <BusinessInfo w={w} onReload={c.onReload} />, "name legal description industry type website email phone logo"),
      page("address", "Business address", () => <BusinessAddress w={w} />, "street suite city state zip country service area"),
      page("hours", "Business hours", () => <BusinessHours w={w} />, "open close holidays breaks special emergency"),
      page("locale", "Time zone and locale", () => <TimezoneLocale w={w} />, "timezone date time format language currency"),
      page("branding", "Branding", (c) => <Branding w={w} onGo={c.onGo} />, "logo colors brand email"),
    ] },
    { key: "team", label: "Team and access", icon: "badge", items: [
      page("members", "Team members", (c) => only(manage, <AccessPage workspace={w} userId={c.userId} refreshKey={0} onNotice={c.onNotice} />), "invite remove role status"),
      page("roles", "Roles and permissions", () => <RolesPermissions />, "owner admin manager staff viewer"),
      page("invitations", "Team invitations", (c) => only(manage, <AccessPage workspace={w} userId={c.userId} refreshKey={0} onNotice={c.onNotice} />), "resend revoke expired"),
      page("availability", "Staff availability", (c) => <TeamPage workspace={w} email={c.email} refreshKey={0} onNotice={c.onNotice} />, "working hours time off"),
      page("assignment", "Work assignment", () => <AssignmentSettings w={w} />, "round robin least busy share leads callbacks unassigned alert"),
      page("security", "Team security", (c) => only(manage, <><SecurityLogPage workspace={w} refreshKey={0} /><ApprovalsPage workspace={w} refreshKey={0} onNotice={c.onNotice} /></>), "access review role history"),
    ] },
    { key: "receptionist", label: "AI receptionist", icon: "record_voice_over", items: [
      page("overview", "AI receptionist overview", () => <ReceptionistOverview w={w} />, "status phone version"),
      page("voice", "Voice and personality", (c) => only(lead, <ReceptionistEdit w={w} onNotice={c.onNotice} />), "greeting tone personality instructions voice language"),
      page("languages", "Languages", (c) => <LanguagePanel w={w} onGo={c.onGo} />, "language spanish hindi french multilingual greeting support"),
      page("services", "Services", () => <ServicesPanel w={w} />, "services prices duration length menu treatments book"),
      page("knowledge", "Business knowledge", (c) => <KnowledgePage workspace={w} refreshKey={0} onNotice={c.onNotice} />, "faq policies questions answers"),
      page("website", "Website knowledge sources", () => <WebsiteSources w={w} />, "website crawl sitemap pages read approve"),
      page("calls", "Call handling", (c) => <ConfigFacts w={w} onGo={c.onGo} pick={(r) => callHandling(r)} />, "after hours transfer message callback missed"),
      page("escalation", "Escalation and fallback", (c) => <ConfigFacts w={w} onGo={c.onGo} pick={(r, _config, policy) => escalation(r, policy)} />, "emergency human handoff voicemail fallback"),
      page("booking", "Appointment booking", (c) => <Booking w={w} onGo={c.onGo} />, "book schedule notice duration"),
      page("testing", "AI testing", () => <AiTesting w={w} />, "test scenarios validation"),
      page("versions", "Version history", (c) => only(lead, <ReceptionistEdit w={w} onNotice={c.onNotice} />), "versions restore"),
    ] },
    { key: "phone", label: "Phone system", icon: "call", items: [
      page("numbers", "Phone numbers", () => <PhoneNumbers w={w} />, "number provider routing"),
      page("setup", "Phone setup", () => <PhoneSetup w={w} />, "forwarding test call"),
      page("routing", "Call routing", (c) => <ConfigFacts w={w} onGo={c.onGo} pick={(r, _config, policy) => [...callHandling(r).slice(0, 2), ...escalation(r, policy).slice(0, 2)]} />, "after hours emergency transfer"),
      page("usage", "Voice usage", () => <VoiceUsage w={w} />, "minutes charges"),
      page("recording", "Call recording and privacy", () => <Recording w={w} />, "recording transcript consent"),
      page("troubleshooting", "Troubleshooting", () => <PhoneTroubleshooting w={w} />, "status failed calls"),
    ] },
    { key: "billing", label: "Billing and subscription", icon: "credit_card", items: [
      page("plan", "Current plan", (c) => <CurrentPlan w={w} onReload={c.onReload} />, "plan renewal status"),
      page("usage", "Usage and charges", () => <VoiceUsage w={w} />, "usage sms voice charges"),
      page("calling", "Calling usage", () => <BusinessCallingUsage w={w} />, "calling minutes calls call time usage history corrections allowance"),
      page("protection", "AI usage protection", () => <UsageProtection w={w} />, "pay as you go spending limit 80 100 fallback"),
      page("invoices", "Invoices and payments", () => <PaymentsSettingsPanel w={w} />, "invoices pay now payment card update renewal auto charge buy pack receipt"),
      page("balances", "Balances and packs", () => <BillingBalancesPanel w={w} />, "rollover reset remaining packs top up minutes texts emails expiry"),
      page("spend-cap", "Spend cap", () => <SpendCapPanel w={w} />, "spend cap monthly spending limit raise lower charges above plan"),
      page("auto-reload", "Auto reload", () => <AutoReloadPanel w={w} />, "auto reload top up pack spending cap limit"),
      page("offers", "Offers and promo codes", () => <BusinessOffersSettings w={w} />, "offer promo code discount deal claim"),
      page("payment-methods", "Payment methods", lazyNeeds("Payment methods aren't managed in Zella Voice yet", "Nothing is charged from Zella Voice today.", "Adding a card needs the payment provider's secure page; Zella Voice never stores card numbers.")),
      page("changes", "Plan changes", (c) => <PlanChangesPanel w={w} onGo={c.onGo} />, "upgrade downgrade compare switch plan core nova apex"),
      page("cancellation", "Cancellation", (c) => <Cancellation w={w} userId={c.userId} />, "cancel"),
    ] },
    { key: "calendar", label: "Calendar and appointments", icon: "calendar_today", items: [
      page("connections", "Calendar connections", () => <CalendarConnections w={w} />, "google outlook sync"),
      page("settings", "Appointment settings", (c) => <AppointmentSettings onGo={c.onGo} />, "duration buffer notice"),
      page("types", "Appointment types", lazyNeeds("Appointment types aren't available yet.", "Each booking has its own title and length.")),
      page("rules", "Scheduling rules", () => <Card title="How scheduling works"><Facts rows={[["Double booking", "Prevented: overlapping appointments and blocked times are refused"], ["Staff", "Only during each person's working hours"], ["Time zone", formatTimeZone(w.timezone)], ["Holidays", "Closed days from Business hours"]]} /></Card>, "conflicts holidays"),
      page("notifications", "Appointment notifications", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />, "reminder confirmation"),
    ] },
    { key: "crm", label: "CRM and customers", icon: "group", items: [
      page("records", "Customer records", (c) => <CustomerRecords w={w} records={c.records} onNotice={c.onNotice} />, "fields duplicate status"),
      page("leads", "Lead management", () => only(manage, <LeadSourcesPage workspace={w} refreshKey={0} />), "sources"),
      page("forms", "Website forms", () => only(manage, <WebsiteForms w={w} />), "website form contact embed code key allowed websites"),
      page("assignment", "Lead assignment rules", () => <LeadRules w={w} />, "assign route priority urgent keyword source rule"),
      page("questions", "Qualifying questions", () => <LeadQuestions w={w} />, "qualify qualification questions required answer"),
      page("pipeline", "Pipeline", lazyNeeds("Pipeline stages aren't editable yet.", "Leads move through the fixed stages on the Leads page; changing stage never changes the customer's details.")),
      page("fields", "Custom fields", (c) => <RecordSettingsPage workspace={w} types={c.records.types} canManage={lead} onNotice={c.onNotice} onChanged={c.records.reload} loadError={c.records.error} />, "field type required"),
      page("export", "Import and export", () => <><DataExport w={w} /><BillingNeeds title="Importing isn't available yet." have="Add people one at a time, or ask the Zella Voice team to import a file for you." /></>, "csv import export"),
      page("communication", "Customer communication", () => <Communication w={w} />, "consent unsubscribe opt out"),
    ] },
    { key: "industry", label: "Industry and workflows", icon: "tune", items: [
      page("profile", "Industry profile", () => <IndustryProfile w={w} />, "industry modules"),
      page("tables", "Tables and seating", (c) => <TableSetup workspace={w} onNotice={c.onNotice} />, "tables seating floor plan sections combinations restaurant party"),
      page("capabilities", "What your business does", (c) => <CapabilitiesPanel w={w} onReload={c.onReload} />, "capabilities bookings scheduling check ins waitlist dispatch classes orders estimates invoices deposits access codes"),
      page("terminology", "Terminology", (c) => <Terminology w={w} onReload={c.onReload} />, "words patients customers jobs"),
      page("fields", "Industry fields", (c) => <RecordSettingsPage workspace={w} types={c.records.types} canManage={lead} onNotice={c.onNotice} onChanged={c.records.reload} loadError={c.records.error} />, "fields"),
      page("workflows", "Workflow rules", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />, "rules status follow up"),
      page("services", "Service catalog", () => <ServicesPanel w={w} />, "services prices duration"),
      page("modules", "Modules", (c) => <BusinessModulesPanel w={w} onGo={c.onGo} />, "modules industry enabled disabled available operations records"),
    ] },
    { key: "automations", label: "Automations", icon: "bolt", items: [
      page("library", "Automation library", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />, "templates active disabled"),
      page("events", "Event based automations", () => <Card title="What starts an automation"><Facts rows={[["New lead", "Fast callback, follow ups"], ["Missed call", "Callback and text when allowed"], ["Appointment booked or moved", "Confirmation and reminders"], ["Appointment canceled", "Waitlist offer"], ["Follow up due", "Quote and lead follow ups"], ["Status changes", "Industry rules"]]} /></Card>, "trigger event"),
      page("history", "Automation history", (c) => <AutomationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />, "runs executions"),
      page("suggestions", "You might also need", () => <CrossSellPanel w={w} />, "cross sell upsell suggest offer after service follow up"),
      page("recovery", "Failure recovery", (c) => only(lead, <Card title="Failure recovery"><SendingFailed workspace={w} refreshKey={0} onNotice={c.onNotice} /></Card>), "failed retry"),
    ] },
    // hidden below Admin (ARCHITECTURE §27): the server refuses their changes too
    manage && { key: "integrations", label: "Integrations", icon: "extension", items: [
      page("available", "Integrations", (c) => <IntegrationsPage workspace={w} refreshKey={0} onNotice={c.onNotice} />, "google outlook connected accounts health reconnect"),
      page("calendar", "Calendar accounts", () => <CalendarConnections w={w} />, "calendar"),
      page("health", "Integration health", () => <PhoneTroubleshooting w={w} />, "errors sync"),
    ] },
    { key: "messages", label: "SMS, email and messages", icon: "forum", items: [
      page("config", "Messaging setup", (c) => <MessagingSetup w={w} onGo={c.onGo} />, "provider sender texting registration carriers 10dlc send again"),
      page("business-email", "Business email address", () => <BusinessEmailPanel w={w} />, "email address sender gmail outlook domain dns verify mailbox from"),
      page("templates", "Message templates", () => <Templates w={w} />, "sms email templates"),
      page("rules", "Communication rules", () => <Card title="Rules every message follows"><Facts rows={[["Consent", "Checked before every text and email"], ["Opt out", "STOP, unsubscribe links"], ["Quiet hours", "No texts late at night, business time"], ["Duplicates", "The same message isn't sent twice"]]} /></Card>, "consent quiet hours"),
      page("reviews", "Review link", (c) => <><ReviewLinkPanel workspace={w} /><LinkRows rows={[{ title: "Offers and promo codes", detail: "Billing and subscription", onClick: () => c.onGo("settings/billing/offers") }]} /></>, "review link google offers"),
      page("history", "Delivery history", (c) => <MessagesPage embedded key={w.id} workspace={w} userId={c.userId} refreshKey={0} onNotice={c.onNotice} onOpenPerson={c.onOpenPerson} />, "delivered failed"),
    ] },
    { key: "notifications", label: "Notifications", icon: "notifications", items: [
      page("team", "Team notification rules", (c) => <TeamNotificationRules onGo={c.onGo} />, "roles escalation"),
      page("usage", "Usage notifications", (c) => <UsageNotifications w={w} onGo={c.onGo} />, "70 90 100"),
      page("history", "Notification history", () => <NotificationHistory w={w} />, "read delivered"),
    ] },
    { key: "security", label: "Security and privacy", icon: "shield", items: [
      page("account", "Account security", (c) => <AccountSecurityPanel email={c.email} />, "password mfa sessions"),
      page("team", "Team access", (c) => only(manage, <AccessPage workspace={w} userId={c.userId} refreshKey={0} onNotice={c.onNotice} />), "roles revoke"),
      page("privacy", "Privacy", (c) => <Privacy w={w} onOpenPerson={c.onOpenPerson} onNotice={c.onNotice} />, "recordings export delete policy"),
      page("audit", "Audit history", () => only(manage, <><SupportAccessPanel w={w} /><SecurityLogPage workspace={w} refreshKey={0} /></>), "changes log support access end"),
      page("data", "Data management", () => <DataExport w={w} />, "export retention deletion"),
    ] },
    { key: "reports", label: "Reports and preferences", icon: "monitoring", items: [
      page("dashboard", "Dashboard preferences", lazyNeeds("Dashboard preferences aren't available yet.", "Today opens first; each report remembers its period while you're on it.")),
      page("reporting", "Reporting preferences", () => <ReportSchedule key={`${w.id}:${roleIn(w, LEAD)}`} w={w} />, "daily report summary time recipients schedule"),
      page("performance", "Business performance", () => only(lead, <ReportsPage workspace={w} refreshKey={0} />), "calls leads appointments"),
      page("export", "Data export", () => <DataExport w={w} />, "csv"),
    ] },
    { key: "help", label: "Help and support", icon: "help", items: [
      page("center", "Help center", () => <HelpCenter />, "docs guides"),
      page("tickets", "Support requests", (c) => <SupportTickets w={w} userId={c.userId} />, "ticket"),
      page("status", "System status", () => <SystemStatus w={w} />, "status"),
      page("feedback", "Feedback", (c) => <SupportTickets w={w} userId={c.userId} kind="feedback" />, "feature issue"),
    ] },
    { key: "me", label: "Personal profile", icon: "person", items: [
      page("profile", "My profile", (c) => <MyProfilePanel email={c.email} />, "name picture"),
      page("security", "Personal security", (c) => <AccountSecurityPanel email={c.email} />, "password mfa"),
      page("appearance", "Appearance", () => <AppearancePanel />, "sidebar dock notification sound chime"),
      page("logout", "Sign out", (c) => <SignOutPanel who="you" onSignOut={c.onSignOut} signOutError={c.signOutError} />, "logout"),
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

export function BusinessSettingsPage({ workspace, email, userId, records, onSignOut, signOutError, section, sub, onGo, onReload, onOpenPerson, onNotice }) {
  const all = registry(workspace);
  return (
    <SettingsWorkspace
      description={`${workspace.name}, signed in as ${words(workspace.role).toLowerCase()}`}
      registry={settingsFor(workspace.role, all)} refused={refusedFor(workspace.role, all, section, sub)} category={section} item={sub} base={window.location.pathname.startsWith("/app/preview") ? "/app/preview/settings" : "/app/settings"}
      go={(path) => onGo(path.replace(/^\/app(\/preview)?\//, ""))}
      Icon={({ name }) => <Icon name={name} size="sm" />}
      context={{ email, userId, records, onSignOut, signOutError, onGo, onReload, onOpenPerson, onNotice }} />
  );
}
