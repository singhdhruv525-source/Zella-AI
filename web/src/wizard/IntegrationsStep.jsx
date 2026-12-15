// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { UsPhone } from "./UsPhone.jsx";
import { Badge, Section, Toggle } from "./fields";
import { KitField as Field } from "./kitField";
import BusinessEmailSetup from "../BusinessEmailSetup";
import NumberOrderPanel from "./NumberOrderPanel";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { chipMove } from "../admin/plans.js";

const PHONE_MODES = [
  ["new_number", "New Zella Voice number", "Customers call a new number"],
  ["call_forwarding", "Call forwarding", "They keep their number and forward calls to a Zella Voice number"],
];

// a radio group from the keyboard too (WAI-ARIA; CodeAnt on #832): the arrow keys, Home and End move to an option and
// choose it, wrapping at the ends; only the chosen option (the first when none is) is in the tab order
function radioKeys(e, at, count, choose) {
  const to = chipMove(at, count, e.key);
  if (to === null) return;
  e.preventDefault();
  choose(to);
  e.currentTarget.parentElement.querySelectorAll("[role=radio]")[to]?.focus();
}

// The rows, their order and their words follow the owner-approved mock-ups create-phone-new and create-phone-forward
// (owner, 14 Dec 2026: "i like the second one"). The settings the mock-ups leave out stay, closed under More settings,
// so nothing that works today is lost. more: the Spam protection section, shown there too.
export function IntegrationsStep({ value, onChange, showErrors, businessId }) {
  const setPhone = (patch) => onChange({ ...value, phone: { ...value.phone, ...patch } });
  const forwarding = value.phone.mode === "call_forwarding";
  const chosen = PHONE_MODES.findIndex(([mode]) => mode === value.phone.mode);
  const TEXTING = [[true, "Yes", "Reminders, replies and missed call texts"], [false, "No", "Calls only; no texts to customers"]];
  const texting = TEXTING.findIndex(([on]) => on === value.textsCustomers);

  return (
    <>
      <div className="owner-form-grid">
        <Field label="Phone setup" hint="Every business gets its own Zella Voice number, never shared" bare>
          <div className="wiz-choice-row" role="radiogroup" aria-label="Phone setup">
            {PHONE_MODES.map(([mode, label, description], i) => (
              <button
                type="button"
                key={mode}
                role="radio"
                aria-checked={value.phone.mode === mode}
                tabIndex={value.phone.mode === mode || (chosen < 0 && i === 0) ? 0 : -1}
                className={`wiz-choice ${value.phone.mode === mode ? "selected" : ""}`}
                onClick={() => setPhone({ mode })}
                onKeyDown={(e) => radioKeys(e, i, PHONE_MODES.length, (to) => setPhone({ mode: PHONE_MODES[to][0] }))}
              >
                <strong>{label}</strong>
                <span>{description}</span>
              </button>
            ))}
          </div>
        </Field>
        <Field label="Will this business text its customers?" hint="Answered from its industry. Yes opens Texting registration; no text is sent until it is approved" bare>
          <div className="wiz-choice-row" role="radiogroup" aria-label="Will this business text its customers?">
            {TEXTING.map(([on, label, description], i) => (
              <button type="button" key={label} role="radio" aria-checked={value.textsCustomers === on}
                tabIndex={value.textsCustomers === on || (texting < 0 && i === 0) ? 0 : -1}
                className={`wiz-choice ${value.textsCustomers === on ? "selected" : ""}`} onClick={() => onChange({ ...value, textsCustomers: on })}
                onKeyDown={(e) => radioKeys(e, i, TEXTING.length, (to) => onChange({ ...value, textsCustomers: TEXTING[to][0] }))}>
                <strong>{label}</strong>
                <span>{description}</span>
              </button>
            ))}
          </div>
        </Field>
        {forwarding && (
          <Field label="Their number" hint="The number customers already call" bare>
            <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2 tw:items-start">
              <UsPhone label="Their number" placeholder="(555) 555-0160" value={value.phone.existingNumber} onChange={(existingNumber) => setPhone({ existingNumber })} showErrors={showErrors} />
              <NativeSelect aria-label="Forward calls" value={value.phone.forwardWhen} onChange={(e) => setPhone({ forwardWhen: e.target.value })}>
                <NativeSelectOption value="always">Always</NativeSelectOption>
                <NativeSelectOption value="no_answer">Only when nobody answers</NativeSelectOption>
                <NativeSelectOption value="busy_or_no_answer">When busy or nobody answers</NativeSelectOption>
                <NativeSelectOption value="after_hours">Only after business hours</NativeSelectOption>
              </NativeSelect>
            </div>
          </Field>
        )}
        <NumberOrderPanel businessId={businessId} areaCode={value.phone.areaCode} forwarding={forwarding} rows
          onArea={(areaCode) => setPhone({ areaCode })} forwardWhen={value.phone.forwardWhen} theirNumber={value.phone.existingNumber} />
        <Field label="Fallback number" hint="Where calls go when the AI receptionist can't take them. A line a person answers, not the number that forwards to Zella Voice." bare>
          <UsPhone label="Fallback number" placeholder="(555) 555-0150" value={value.fallbackNumber} onChange={(fallbackNumber) => onChange({ ...value, fallbackNumber })} showErrors={showErrors} />
        </Field>
      </div>
    </>
  );
}

// Step 3's Connections part (owner, 14 Dec 2026: "Divide step three in parts ... Like 4"; approved mock-up
// create-connections): the calendar, mailbox, sending address, lead sources and spam protection, on their own page.
// These record what the business needs; each service shows Not connected until it is connected and verified after setup.
export function ConnectionsStep({ value, onChange, businessId, spam }) {
  const setLead = (key, on) => onChange({ ...value, leadSources: { ...value.leadSources, [key]: on } });
  return (
    <div className="owner-form-grid">
      <Field label="Calendar" hint="Where bookings go. Optional">
        <NativeSelect value={value.calendar} onChange={(e) => onChange({ ...value, calendar: e.target.value })}>
          <NativeSelectOption value="none">None yet</NativeSelectOption>
          <NativeSelectOption value="google">Google Calendar</NativeSelectOption>
          <NativeSelectOption value="outlook">Outlook Calendar</NativeSelectOption>
        </NativeSelect>
      </Field>
      {/* no second transfer number here (owner, 14 Dec 2026): calls transfer to step 4's number. One saved earlier is
          kept and stays the backup the transfer rule reads (zella_setup_transfer_patch) */}
      <Field label="Mailbox the business uses" hint="Recorded for the team. The sending address is set up below">
        <NativeSelect value={value.email} onChange={(e) => onChange({ ...value, email: e.target.value })}>
          <NativeSelectOption value="none">None yet</NativeSelectOption>
          <NativeSelectOption value="gmail">Gmail</NativeSelectOption>
          <NativeSelectOption value="outlook">Outlook</NativeSelectOption>
        </NativeSelect>
      </Field>
      <Field label="Business email address" hint="Customer emails are not sent until the business's own address is set up" bare>
        <BusinessEmailSetup businessId={businessId} Badge={Badge} />
      </Field>
      <Field label="Lead sources" hint="New leads go into the CRM. If New lead callback is on, the AI receptionist calls each lead that passes the consent checks" bare>
        <div className="wiz-ticks">
          {[["website", "Website form"], ["meta", "Meta lead ads"], ["google", "Google lead forms"]].map(([key, label]) => (
            <label key={key} className={`wiz-tick ${value.leadSources[key] ? "checked" : ""}`}>
              <input type="checkbox" checked={Boolean(value.leadSources[key])} onChange={(e) => setLead(key, e.target.checked)} />
              <span>{label}</span>
            </label>
          ))}
        </div>
      </Field>
      <Field label="Spam protection" hint="On by default with safe settings. Zella Voice's platform rules and limits always apply" bare>
        {spam}
      </Field>
    </div>
  );
}

// Spam protection inside a labelled row: the on and off switch first, with words that follow it, then its settings
function BareSpam({ aside, enabled, children }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-3">
      {aside && <div className="wiz-spam-row"><div><strong>{enabled ? "Spam protection on" : "Spam protection off"}</strong></div>{aside}</div>}
      {children}
    </div>
  );
}

export function SpamSection({ value, onChange, modules, config, available, bare = false }) {
  // bare: inside step 3's Connections row (its label is the row's); otherwise its own section, as on other pages
  const Wrap = bare ? BareSpam : Section;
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
      <Wrap title="Spam protection" description="Screens spam calls, texts, emails and fake bookings.">
        <div className="wiz-note" title="Needs sql/zella_spam_protection.sql">Spam protection isn't switched on for Zella Voice yet. Zella Voice's platform limits still apply.</div>
      </Wrap>
    );
  }
  return (
    <Wrap
      title="Spam protection"
      description="On by default with safe settings. Zella Voice's platform rules and limits always apply, whatever is chosen here."
      aside={<Toggle checked={value.enabled} label="Spam protection" onChange={(v) => set("enabled", v)} />}
      enabled={value.enabled}
    >
      {!value.enabled && <div className="wiz-note">Off: only Zella Voice's platform wide rules and limits will protect this business.</div>}
      {value.enabled && (
        <>
          {has.call && (
            <div className="wiz-spam-row">
              <div><strong>Suspicious callers</strong><small>Repeated calls, withheld numbers and blocked numbers are checked before the AI receptionist helps them.</small></div>
              <NativeSelect value={value.call_screening} onChange={(e) => set("call_screening", e.target.value)} aria-label="Suspicious callers">
                <NativeSelectOption value="flag">Answer and flag for review</NativeSelectOption>
                <NativeSelectOption value="screen">Screen: the AI receptionist doesn't help them</NativeSelectOption>
              </NativeSelect>
            </div>
          )}
          {has.call && value.call_screening === "screen" && (
            <div className="wiz-spam-row">
              <div><strong>When a call is screened, the AI receptionist</strong><small>Blocked numbers are always ended politely.</small></div>
              <NativeSelect value={value.ai_spam_handling} onChange={(e) => set("ai_spam_handling", e.target.value)} aria-label="When screened">
                <NativeSelectOption value="end_politely">Ends the call politely</NativeSelectOption>
                <NativeSelectOption value="take_message">Takes a short message only</NativeSelectOption>
              </NativeSelect>
            </div>
          )}
          {has.sms && row("sms_monitoring", "Watch incoming texts", "Floods, suspicious links and spam wording. No automatic replies to blocked senders.")}
          {has.email && row("email_monitoring", "Watch incoming email", "Floods, suspicious links and the email provider's own spam verdict.")}
          {has.booking && row("booking_protection", "Hold suspicious bookings", "Too many bookings from one contact, or a blocked contact: kept as a request for the team to confirm.")}
          {has.booking && value.booking_protection && (
            <div className="wiz-spam-row">
              <div><strong>Bookings allowed per contact per day</strong><small>Team bookings are never limited.</small></div>
              <Input type="number" min={1} max={20} value={value.booking_daily_limit} aria-label="Bookings per contact per day"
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
                <Input type="number" min={2} max={50} value={value.repeat_call_limit} aria-label="Repeated calls"
                  onChange={(e) => set("repeat_call_limit", Math.max(2, Math.min(50, Number(e.target.value) || 2)))} />
              </div>
            )}
          </details>
          {!has.sms && !has.email && <p className="wiz-hint">Text and email checks appear here once those modules are switched on.</p>}
        </>
      )}
    </Wrap>
  );
}
