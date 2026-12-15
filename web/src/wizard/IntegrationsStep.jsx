// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { PhoneField } from "../formFields";
import { Badge, ConnectionRow, Field, Section, Toggle } from "./fields";
import BusinessEmailSetup from "../BusinessEmailSetup";
import NumberOrderPanel from "./NumberOrderPanel";
import { chipMove } from "../admin/plans.js";

const PHONE_MODES = [
  ["new_number", "New Zella Voice number", "Customers call a new number"],
  ["call_forwarding", "Call forwarding", "They keep their number and forward calls to a Zella Voice number"],
];

// The rows, their order and their words follow the owner-approved mock-ups create-phone-new and create-phone-forward
// (owner, 14 Dec 2026: "i like the second one"). The settings the mock-ups leave out stay, closed under More settings,
// so nothing that works today is lost. more: the Spam protection section, shown there too.
export function IntegrationsStep({ value, onChange, showErrors, businessId, more = null }) {
  const setPhone = (patch) => onChange({ ...value, phone: { ...value.phone, ...patch } });
  const setLead = (key, on) => onChange({ ...value, leadSources: { ...value.leadSources, [key]: on } });
  const forwarding = value.phone.mode === "call_forwarding";
  const chosen = PHONE_MODES.findIndex(([mode]) => mode === value.phone.mode);

  return (
    <>
      <div className="owner-form-grid">
        <Field label="Phone setup" hint="Every business gets its own Zella Voice number, never shared" bare>
          <div className="wiz-choice-row" role="radiogroup" aria-label="Phone setup">
            {/* a radio group from the keyboard too (WAI-ARIA; CodeAnt on #832): one tab stop, the chosen option (the first
                when none is); the arrow keys, Home and End move to an option and choose it, wrapping at the ends */}
            {PHONE_MODES.map(([mode, label, description], i) => (
              <button
                type="button"
                key={mode}
                role="radio"
                aria-checked={value.phone.mode === mode}
                tabIndex={value.phone.mode === mode || (chosen < 0 && i === 0) ? 0 : -1}
                className={`wiz-choice ${value.phone.mode === mode ? "selected" : ""}`}
                onClick={() => setPhone({ mode })}
                onKeyDown={(e) => {
                  const to = chipMove(i, PHONE_MODES.length, e.key);
                  if (to === null) return;
                  e.preventDefault();
                  setPhone({ mode: PHONE_MODES[to][0] });
                  e.currentTarget.parentElement.querySelectorAll("[role=radio]")[to]?.focus();
                }}
              >
                <strong>{label}</strong>
                <span>{description}</span>
              </button>
            ))}
          </div>
        </Field>
        {forwarding && (
          <Field label="Their number" hint="The number customers already call" required bare>
            <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2 tw:items-start">
              <PhoneField value={value.phone.existingNumber} onChange={(existingNumber) => setPhone({ existingNumber })} required showErrors={showErrors} label="Their number" usOnly />
              <select aria-label="Forward calls" value={value.phone.forwardWhen} onChange={(e) => setPhone({ forwardWhen: e.target.value })}>
                <option value="always">Always</option>
                <option value="no_answer">Only when nobody answers</option>
                <option value="busy_or_no_answer">When busy or nobody answers</option>
                <option value="after_hours">Only after business hours</option>
              </select>
            </div>
          </Field>
        )}
        <NumberOrderPanel businessId={businessId} areaCode={value.phone.areaCode} forwarding={forwarding} rows
          onArea={(areaCode) => setPhone({ areaCode })} forwardWhen={value.phone.forwardWhen} theirNumber={value.phone.existingNumber} />
        <Field label="Fallback number" hint="Where calls go when the AI receptionist can't take them. A line a person answers, not the number that forwards to Zella Voice." required bare>
          <PhoneField value={value.fallbackNumber} onChange={(fallbackNumber) => onChange({ ...value, fallbackNumber })} showErrors={showErrors} label="Fallback number" required usOnly />
        </Field>
        <Field label="Calendar" hint="Optional">
          <select value={value.calendar} onChange={(e) => onChange({ ...value, calendar: e.target.value })}>
            <option value="none">None yet</option>
            <option value="google">Google Calendar</option>
            <option value="outlook">Outlook Calendar</option>
          </select>
        </Field>
      </div>

      <details className="wiz-more">
        <summary>More settings</summary>
        <div className="wiz-note">
          These record what the business needs. Each service shows <strong>Not connected</strong> until
          it's connected and verified after setup.
        </div>
        <div className="owner-form-grid">
          <Field label="Call transfer number" hint="Where the AI receptionist sends calls it shouldn't handle" bare>
            <PhoneField value={value.transferNumber} onChange={(transferNumber) => onChange({ ...value, transferNumber })} showErrors={showErrors} label="Call transfer number" usOnly />
          </Field>
          <Field label="Mailbox the business uses" hint="Recorded for the team. The sending address is set up below.">
            <select value={value.email} onChange={(e) => onChange({ ...value, email: e.target.value })}>
              <option value="none">None yet</option>
              <option value="gmail">Gmail</option>
              <option value="outlook">Outlook</option>
            </select>
          </Field>
        </div>
        <Section title="AI receptionist">
          <div className="wiz-connection">
            <div>
              <strong>AI receptionist</strong>
              <span>Created from this business's AI receptionist settings when it goes live.</span>
            </div>
            <Badge>Not created</Badge>
          </div>
        </Section>
        <Section title="Business email address" description="Emails to the business's customers (reminders, confirmations, follow ups, marketing) come from its own name and address, on every plan. Set up one way. Until then they come from the business name at Zella Voice's address, with replies going to the business's email.">
          <BusinessEmailSetup businessId={businessId} Badge={Badge} />
        </Section>
        <Section title="Lead sources" description="New leads from these sources go into the CRM. If New lead callback is on, the AI receptionist calls each lead that passes the consent checks.">
          <ConnectionRow name="Meta lead ads" detail="Facebook and Instagram lead forms">
            <Toggle checked={value.leadSources.meta} label="Meta lead ads" onChange={(on) => setLead("meta", on)} />
          </ConnectionRow>
          <ConnectionRow name="Website form" detail="Inquiries from the business's website">
            <Toggle checked={value.leadSources.website} label="Website form" onChange={(on) => setLead("website", on)} />
          </ConnectionRow>
          <ConnectionRow name="Google" detail="Google Ads lead forms and Business Profile">
            <Toggle checked={value.leadSources.google} label="Google" onChange={(on) => setLead("google", on)} />
          </ConnectionRow>
        </Section>
        {more}
      </details>
    </>
  );
}

export function SpamSection({ value, onChange, modules, config, available }) {
  const on = (slug) => modules.some((m) => m.slug === slug && m.enabled);
  const has = { call: on("calls") || on("ai-receptionist"), sms: on("sms"), email: on("email"), booking: config.appointments && on("calendar") };
  const set = (k, v) => onChange({ ...value, [k]: v });
  const row = (k, label, hint) => (
    <div className="wiz-spam-row">
      <div><strong>{label}</strong><small>{hint}</small></div>
      <Toggle checked={Boolean(value[k])} label={label} disabled={!value.enabled} onChange={(v) => set(k, v)} />
    </div>
  );
  if (!available) {
    return (
      <Section title="Spam protection" description="Screens spam calls, texts, emails and fake bookings.">
        <div className="wiz-note" title="Needs sql/zella_spam_protection.sql">Spam protection isn't switched on for Zella Voice yet. Zella Voice's platform limits still apply.</div>
      </Section>
    );
  }
  return (
    <Section
      title="Spam protection"
      description="On by default with safe settings. Zella Voice's platform rules and limits always apply, whatever is chosen here."
      aside={<Toggle checked={value.enabled} label="Spam protection" onChange={(v) => set("enabled", v)} />}
    >
      {!value.enabled && <div className="wiz-note">Off: only Zella Voice's platform wide rules and limits will protect this business.</div>}
      {value.enabled && (
        <>
          {has.call && (
            <div className="wiz-spam-row">
              <div><strong>Suspicious callers</strong><small>Repeated calls, withheld numbers and blocked numbers are checked before the AI receptionist helps them.</small></div>
              <select value={value.call_screening} onChange={(e) => set("call_screening", e.target.value)} aria-label="Suspicious callers">
                <option value="flag">Answer and flag for review</option>
                <option value="screen">Screen: the AI receptionist doesn't help them</option>
              </select>
            </div>
          )}
          {has.call && value.call_screening === "screen" && (
            <div className="wiz-spam-row">
              <div><strong>When a call is screened, the AI receptionist</strong><small>Blocked numbers are always ended politely.</small></div>
              <select value={value.ai_spam_handling} onChange={(e) => set("ai_spam_handling", e.target.value)} aria-label="When screened">
                <option value="end_politely">Ends the call politely</option>
                <option value="take_message">Takes a short message only</option>
              </select>
            </div>
          )}
          {has.sms && row("sms_monitoring", "Watch incoming texts", "Floods, suspicious links and spam wording. No automatic replies to blocked senders.")}
          {has.email && row("email_monitoring", "Watch incoming email", "Floods, suspicious links and the email provider's own spam verdict.")}
          {has.booking && row("booking_protection", "Hold suspicious bookings", "Too many bookings from one contact, or a blocked contact: kept as a request for the team to confirm.")}
          {has.booking && value.booking_protection && (
            <div className="wiz-spam-row">
              <div><strong>Bookings allowed per contact per day</strong><small>Team bookings are never limited.</small></div>
              <input type="number" min={1} max={20} value={value.booking_daily_limit} aria-label="Bookings per contact per day"
                onChange={(e) => set("booking_daily_limit", Math.max(1, Math.min(20, Number(e.target.value) || 1)))} />
            </div>
          )}
          {row("notify_high_risk", "Alert the team about high risk activity", "A few alerts an hour at most, without message content.")}
          <details className="wiz-spam-more">
            <summary>More options</summary>
            {row("auto_restrict", "Temporarily restrict clear abuse", "Only with two or more signals at high risk, for 24 hours, on that channel. Never permanent.")}
            {has.call && (
              <div className="wiz-spam-row">
                <div><strong>Flag repeated calls after</strong><small>Calls from one number within an hour.</small></div>
                <input type="number" min={2} max={50} value={value.repeat_call_limit} aria-label="Repeated calls"
                  onChange={(e) => set("repeat_call_limit", Math.max(2, Math.min(50, Number(e.target.value) || 2)))} />
              </div>
            )}
          </details>
          {!has.sms && !has.email && <p className="wiz-hint">Text and email checks appear here once those modules are switched on.</p>}
        </>
      )}
    </Section>
  );
}
