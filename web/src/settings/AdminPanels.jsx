import { supabase } from "../supabase";
import { navigate } from "../router";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { switchHint } from "../copy/liveSwitches";
import N8nStatus from "./panels/N8nStatus";
import { GO_LIVE_PATH } from "../admin/GoLiveChecklist";
import { Banner, Card, Facts, LoadState, Needs, Pill, SectionSaveBar, SettingRow, Table, useAsync, useForm, when, words } from "./SettingsKit";
import { settingLabel } from "../copy/settingLabels";
import { isPlatformOwner } from "../lib/platformOwner.js";

// Panels the old admin Settings had that other pages still show: texts and email (Messaging) and n8n and webhooks
// (Automations). Admin Settings itself is in settings/kit (owner, 20 Dec 2026). Every panel reads and writes through
// the owner-provision-business function, which checks the admin's role and permission first.

const call = (action, payload) => callOwnerFunction(action, payload);

const settingText = (value) => (typeof value === "string" ? value : Array.isArray(value) ? value.join(", ") : JSON.stringify(value));

function SettingText({ me, row, hint = "Checked by the provider on first use." }) {
  const form = useForm({ value: settingText(row.value) });
  const owner = isPlatformOwner(me);
  const label = row.label ?? settingLabel(row.key);
  return (
    <Card>
      <SettingRow label={label} help={owner ? hint : "Only a Zella Voice owner can change this."}
        technical={<>Setting key <code>{row.key}</code>, changed {when(row.updated_at)}</>}>
        <input className="zs-input" aria-label={label} value={form.values.value} onChange={form.set("value")} disabled={!owner} />
      </SettingRow>
      {owner && <SectionSaveBar form={form} onSave={() => form.save(async (v) => { await call("platform_setting_save", { key: row.key, value: v.value }); })} />}
    </Card>
  );
}


/* ---------------- 8. Communications ---------------- */

export function SmsConfig({ me }) {
  const state = useAsync(() => call("comms_overview"), []);
  return (
    <LoadState state={state}>{(c) => (
      <>
        <Card title="Text messages">
          <Facts rows={[["Provider", `${c.sms.provider}${c.sms.configured ? " (key configured)" : " (key not set)"}`], ["Sending", <span key="l" title={switchHint("sms_live")}>{c.sms.live ? "On" : "Off: test mode, nothing is sent"}</span>], ["Sender number", c.sms.from || "Not set"],
            ["Sent, last 7 days", c.sms.sent7d], ["Failed, last 7 days", c.sms.failed7d], ["People who opted out", c.optOuts],
            ["Message types", "Transactional only (marketing texts are off)"], ["Opt out", "STOP, START and HELP handled automatically"]]} />
        </Card>
        <SettingTextKey me={me} keyName="sms_from_number" label="Sender number" />
      </>
    )}</LoadState>
  );
}

function SettingTextKey({ me, keyName, label }) {
  const state = useAsync(() => call("platform_settings_list"), []);
  return <LoadState state={state}>{(s) => { const row = s.settings.find((x) => x.key === keyName); return row ? <SettingText me={me} row={{ ...row, label }} /> : null; }}</LoadState>;
}

export function EmailConfig({ me }) {
  const state = useAsync(() => call("comms_overview"), []);
  return (
    <LoadState state={state}>{(c) => (
      <>
        <Card title="Email">
          <Facts rows={[["Provider", c.email.provider], ["Sending", <span key="l" title={switchHint("email_live")}>{c.email.live ? "On" : "Off: test mode, nothing is sent"}</span>], ["Sender", c.email.from || "Not set"],
            ...Object.entries(c.email.events30d).map(([k, v]) => [`${words(k)} (30 days)`, v]), ["Reply to", "Replies go to the inbound address of each business"]]} />
        </Card>
        <SettingTextKey me={me} keyName="email_from_address" label="Sender address" />
      </>
    )}</LoadState>
  );
}


// The go live checklist moved to Platform operations (UI-23): one list for secrets, settings, scheduled jobs and live
// switches. Here it is a link; the scheduled jobs table stays where the page doesn't list the jobs already.
function GoLiveLink() {
  return (
    <Card title="Go live checklist" sub="Secrets, settings, scheduled jobs and live switches are in one list on Platform operations.">
      <button type="button" className="zs-link" onClick={() => navigate(GO_LIVE_PATH)}>Open the go live checklist</button>
    </Card>
  );
}

function Readiness({ showJobs = true }) {
  const state = useAsync(async () => {
    if (!showJobs) return { jobs: null };
    const { data, error } = await supabase.rpc("zella_automation_readiness");
    // a missing reader or a missing list is "not available", never "no jobs"
    if (error && (error.code === "PGRST202" || /could not find the function/i.test(error.message))) return { unavailable: true };
    if (error) throw error;
    return Array.isArray(data?.jobs) ? { jobs: data.jobs } : { unavailable: true };
  }, [showJobs]);
  return (
    <>
      <GoLiveLink />
      {showJobs && (
        <LoadState state={state}>{(r) => (
          <Card title="Scheduled database jobs" sub="They run inside Supabase and hand due work to n8n.">
            {r.unavailable ? <Banner tone="warn">Job status isn't available: the database update that reports it hasn't been applied, or it sent no list. Nothing here is confirmed.</Banner> :
            <Table rowKey={(j) => j.name} rows={r.jobs} empty="No Zella Voice jobs found. The dispatcher database update adds them, and is applied last." columns={[["Job", (j) => j.name], ["Schedule", (j) => j.schedule], ["State", (j) => <Pill tone={j.active ? "success" : "warning"}>{j.active ? "Running" : "Off"}</Pill>]]} />}
          </Card>
        )}</LoadState>
      )}
    </>
  );
}

// showJobs: false where the page already lists the scheduled jobs (Automations, Scheduler & n8n; UI-27).
export function N8nConfig({ showJobs = true } = {}) {
  const state = useAsync(() => call("automation_overview"), []);
  return (
    <LoadState state={state}>{(a) => (
      <>
        <Readiness showJobs={showJobs} />
        <Card title="n8n">
          <Facts rows={[["Webhook address", a.n8n.url ? "Set" : "Not set"], ["Dispatcher switch", a.n8n.dispatchEnabled ? "On (the job and secret are on the go live checklist)" : "Off"], ["n8n address in database", a.n8n.baseUrlSet ? "Set" : "Not set"],
            ["Dead letters", a.deadLetters]]} />
        </Card>
        <Card title="Dispatcher state" sub="What the database sent to each n8n workflow most recently.">
          <Table rowKey={(r) => r.workflow ?? r.key ?? JSON.stringify(r)} rows={a.dispatch} empty="Nothing dispatched yet." columns={Object.keys(a.dispatch[0] ?? { workflow: 1 }).slice(0, 6).map((k) => [words(k), (r) => (typeof r[k] === "string" && /T\d\d:/.test(r[k]) ? when(r[k]) : String(r[k] ?? "Not recorded"))])} />
        </Card>
        <N8nStatus />
      </>
    )}</LoadState>
  );
}

const WEBHOOKS = [
  ["/webhook/zella/events", "Event gateway (Telnyx texts and calls)", "Shared secret header"], ["/webhook/zella/vapi", "Vapi call results", "Shared secret header"],
  ["/webhook/zella/vapi-tools", "Vapi assistant tools", "Shared secret header"], ["/webhook/zella/vapi-booking", "Vapi booking", "Shared secret header"],
  ["/webhook/zella/vapi-voice", "Vapi call rules", "Shared secret header"], ["/webhook/zella/vapi-brain", "Vapi knowledge tools", "Shared secret header"],
  ["/webhook/zella/resend", "Resend email events", "Svix signature"], ["/webhook/zella/inbound-email", "Resend inbound email", "Svix signature + key"],
  ["/webhook/zella/meta", "Meta (Facebook, Instagram, WhatsApp)", "Verify token + X-Hub-Signature-256"], ["functions/v1/billing-webhook", "Payment provider", "Stripe signature, 5 minute window, one event once"],
  ["functions/v1/website-lead", "Website forms", "Per business form key, allowed websites, rate limits"],
];

export function Webhooks() {
  return (
    <>
      <Card title="Inbound webhooks" sub="From the n8n workflow files and edge functions in the repository. Each business's events are tied to that business on arrival.">
        <Table rowKey={(w) => w[0]} rows={WEBHOOKS} columns={[["Endpoint", (w) => <span className="zs-key">{w[0]}</span>], ["Used by", (w) => w[1]], ["How it's verified", (w) => w[2]]]} />
      </Card>
      <Needs title="Webhook delivery logs and outbound webhooks for businesses aren't built" have="Incoming events are stored once each, with failures and retries under Platform operations.">Outbound webhooks need endpoint registration, signing keys per business and a delivery log.</Needs>
    </>
  );
}

