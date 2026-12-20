// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { NOTIFY_OPTIONS, isPreferred, orderTypes } from "../automationCatalog";
import { MAX_REMINDER_TIMES, REMINDER_LIMIT_HINT, hoursList, reminderChip, toggleReminderTime } from "../automationOptions";
import { AutoSelect, Badge, Section, Toggle } from "./fields";
import { SWITCHES } from "./options";
import { termFor } from "./setupData";

// Step 2: switch each automation on or off. The choices start from what's usual for the industry.
function AutomationSwitchesStep({ value, onChange, terminology, industryName, rules = [], onRules }) {
  const appt = termFor(terminology, "appointment").toLowerCase();
  const setAll = (enabled) => {
    onChange(Object.fromEntries(Object.entries(value).map(([type, item]) => [type, { ...item, enabled }])));
    onRules?.(rules.map((r) => ({ ...r, enabled })));
  };
  const setRule = (name, patch) => onRules?.(rules.map((r) => (r.name === name ? { ...r, ...patch } : r)));
  const madeFor = rules.filter((r) => r.preferred);
  const general = rules.filter((r) => !r.preferred);
  const setOne = (type, enabled) => onChange({ ...value, [type]: { ...value[type], enabled } });
  const setNotify = (type, notify_via) => onChange({ ...value, [type]: { ...value[type], settings: { ...value[type].settings, notify_via } } });
  const onCount = SWITCHES.filter(([type]) => value[type]?.enabled).length + rules.filter((r) => r.enabled).length;
  const total = SWITCHES.length + rules.length;
  const ruleCard = (r) => (
    <div key={r.name} className={`wiz-automation ${r.enabled ? "on" : ""}`}>
      <div className="wiz-module-top">
        <div>
          <strong>{r.name}{r.preferred && <> <Badge tone="success">Preferred for this business</Badge></>}</strong>
          <p>{r.description}</p>
        </div>
        <Toggle checked={Boolean(r.enabled)} label={r.name} onChange={(enabled) => setRule(r.name, { enabled })} />
      </div>
      {r.enabled && (
        <label className="wiz-notify">
          <span>Tell the owner by</span>
          <select value={r.notifyVia || "both"} onChange={(e) => setRule(r.name, { notifyVia: e.target.value })}>
            {NOTIFY_OPTIONS.map(([v, label]) => <option key={v} value={v}>{label}</option>)}
          </select>
        </label>
      )}
    </div>
  );
  return (
    <>
      <Section
        title="Automations"
        description={industryName
          ? `The usual ones for ${industryName} are switched on. Turn any on or off, and fine tune each one below.`
          : "Turn each automation on or off, and fine tune each one below."}
        aside={
          <div className="wiz-switch-all">
            <button type="button" className="wiz-link" onClick={() => setAll(true)}>Turn all on</button>
            <button type="button" className="wiz-link" onClick={() => setAll(false)}>Turn all off</button>
          </div>
        }
      >
        <p className="wiz-hint">{onCount} of {total} on. They start running when the business goes live.</p>
        <div className="wiz-automation-list">
          {orderTypes(SWITCHES.map(([type]) => type), industryName).map((type) => {
            const [, title, text] = SWITCHES.find(([k]) => k === type);
            const preferred = Boolean(industryName) && isPreferred(type, industryName);
            const name = title(termFor(terminology, "appointment"));
            return (
              <div key={type} className={`wiz-automation ${value[type]?.enabled ? "on" : ""}`}>
                <div className="wiz-module-top">
                  <div>
                    <strong>{name}{preferred && <> <Badge tone="success">Preferred for this business</Badge></>}</strong>
                    <p>{text(appt)}</p>
                  </div>
                  <Toggle checked={Boolean(value[type]?.enabled)} label={name} onChange={(enabled) => setOne(type, enabled)} />
                </div>
                {value[type]?.enabled && (
                  <label className="wiz-notify">
                    <span>Tell the owner by</span>
                    <select value={value[type]?.settings?.notify_via || "both"} onChange={(e) => setNotify(type, e.target.value)}>
                      {NOTIFY_OPTIONS.map(([v, label]) => <option key={v} value={v}>{label}</option>)}
                    </select>
                  </label>
                )}
              </div>
            );
          })}
        </div>
        {madeFor.length > 0 && (
          <>
            <h4 className="wiz-group-title">Made for {industryName || "this business"}</h4>
            <p className="wiz-hint">These follow this business's {industryName ? industryName.toLowerCase() : "industry"} records and customers, such as a status change or a service coming due.</p>
            <div className="wiz-automation-list">{madeFor.map(ruleCard)}</div>
          </>
        )}
        {general.length > 0 && (
          <>
            <h4 className="wiz-group-title">Also available</h4>
            <div className="wiz-automation-list">{general.map(ruleCard)}</div>
          </>
        )}
      </Section>
    </>
  );
}

export function AutomationsStep({ value, onChange, terminology, industryName }) {
  const appt = termFor(terminology, "appointment").toLowerCase();
  const appts = termFor(terminology, "appointments").toLowerCase();

  const set = (type, patch) =>
    onChange({ ...value, [type]: { ...value[type], ...patch } });
  const setSetting = (type, key, v) =>
    set(type, { settings: { ...value[type].settings, [key]: v } });


  const reminderHours = hoursList(value.appointment_reminder.settings.hours_before, []);

  const cards = [
    {
      type: "appointment_reminder",
      title: `${termFor(terminology, "appointment")} reminders`,
      description: `Remind customers before their ${appt}.`,
      body: (
        <>
          <div className="wiz-chip-row">
            {[[48, "2 days"], [24, "1 day"], [4, "4 hours"], [2, "2 hours"], [1, "1 hour"], [0.5, "30 min"], [0.25, "15 min"]].map(([h, label]) => {
              const chip = reminderChip(reminderHours, h);
              return (
                <label key={h} className={`wiz-chip ${chip.picked ? "on" : ""}`} title={chip.hint || undefined}>
                  <input
                    type="checkbox"
                    disabled={!value.appointment_reminder.enabled || chip.disabled}
                    checked={chip.picked}
                    aria-describedby="wiz-reminder-limit"
                    onChange={(e) =>
                      setSetting("appointment_reminder", "hours_before", toggleReminderTime(reminderHours, h, e.target.checked))
                    }
                  />
                  {label} before
                </label>
              );
            })}
          </div>
          <p id="wiz-reminder-limit" className="wiz-inline">{REMINDER_LIMIT_HINT}{reminderHours.length >= MAX_REMINDER_TIMES ? ". Clear one to choose another." : "."}</p>
          {/* by text (or email when the customer prefers it); AI reminder calls aren't built yet */}
          <p className="wiz-inline">Sent by text, or by email when the customer prefers email.</p>
        </>
      ),
    },
    {
      type: "appointment_confirmation",
      title: "Confirmation and check in",
      description: `Ask customers to confirm their ${appt}.`,
      body: (
        <label className="wiz-inline">
          Ask <AutoSelect label="Confirmation: how long before" item={value.appointment_confirmation} onSet={(k, v) => setSetting("appointment_confirmation", k, v)} setting="hours_before" options={[[24, "1 day"], [48, "2 days"], [72, "3 days"]]} /> before, by text
        </label>
      ),
    },
    {
      type: "no_show_follow_up",
      title: "No show follow up",
      description: `Contact customers who miss their ${appt} and offer to rebook.`,
      body: (
        <label className="wiz-inline">
          After <AutoSelect label="No show follow up: how long after" item={value.no_show_follow_up} onSet={(k, v) => setSetting("no_show_follow_up", k, v)} setting="minutes_after" options={[[10, "10 min"], [15, "15 min"], [30, "30 min"], [60, "1 hour"]]} /> by
          <AutoSelect label="No show follow up: by" item={value.no_show_follow_up} onSet={(k, v) => setSetting("no_show_follow_up", k, v)} setting="channel" numeric={false} options={[["call", "AI call"], ["sms", "text"]]} />
        </label>
      ),
    },
    {
      type: "missed_call_follow_up",
      title: "Missed call recovery",
      description: "Call back callers who didn't get through, unless the call was already handled or the business's contact rules say no.",
      body: (
        <>
          <label className="wiz-inline">
            Call back <AutoSelect label="Missed call recovery: call back when" item={value.missed_call_follow_up} onSet={(k, v) => setSetting("missed_call_follow_up", k, v)} setting="minutes_after" options={[[0, "immediately"], [5, "after 5 min"], [15, "after 15 min"], [30, "after 30 min"]]} />, up to
            <AutoSelect label="Missed call recovery: tries" item={value.missed_call_follow_up} onSet={(k, v) => setSetting("missed_call_follow_up", k, v)} setting="max_attempts" options={[[1, "1 try"], [2, "2 tries"]]} />
          </label>
          <label className="wiz-inline-check">
            <input type="checkbox" disabled={!value.missed_call_follow_up.enabled} checked={value.missed_call_follow_up.settings.fallback_sms} onChange={(e) => setSetting("missed_call_follow_up", "fallback_sms", e.target.checked)} />
            Send a text if they don't answer
          </label>
        </>
      ),
    },
    {
      type: "new_lead_callback",
      title: "New lead callback",
      description: "Call new leads from Meta, the website and other sources.",
      body: (
        <>
          <label className="wiz-inline">
            Call <AutoSelect label="New lead callback: call when" item={value.new_lead_callback} onSet={(k, v) => setSetting("new_lead_callback", k, v)} setting="minutes_after" options={[[0, "immediately"], [5, "after 5 min"], [15, "after 15 min"], [60, "after 1 hour"]]} />, up to
            <AutoSelect label="New lead callback: tries" item={value.new_lead_callback} onSet={(k, v) => setSetting("new_lead_callback", k, v)} setting="max_attempts" options={[[1, "1 try"], [2, "2 tries"]]} />, retry after
            <AutoSelect label="New lead callback: retry after" item={value.new_lead_callback} onSet={(k, v) => setSetting("new_lead_callback", k, v)} setting="retry_after_hours" options={[[1, "1 hour"], [4, "4 hours"], [24, "1 day"]]} />
          </label>
          <label className="wiz-inline-check">
            <input type="checkbox" disabled={!value.new_lead_callback.enabled} checked={value.new_lead_callback.settings.fallback_sms} onChange={(e) => setSetting("new_lead_callback", "fallback_sms", e.target.checked)} />
            Send a text if they don't answer
          </label>
          <label className="wiz-inline">
            Contact within <AutoSelect label="New lead callback: contact within" item={value.new_lead_callback} onSet={(k, v) => setSetting("new_lead_callback", k, v)} setting="contact_within_minutes" options={[[5, "5 min"], [15, "15 min"], [30, "30 min"], [60, "1 hour"]]} />, tell the team after <AutoSelect label="New lead callback: tell the team after" item={value.new_lead_callback} onSet={(k, v) => setSetting("new_lead_callback", k, v)} setting="escalate_after_minutes" options={[[30, "30 min"], [60, "1 hour"], [120, "2 hours"], [240, "4 hours"]]} />
          </label>
        </>
      ),
    },
    {
      type: "post_appointment_follow_up",
      title: `Follow up after ${appt}`,
      description: "Thank customers and ask for feedback.",
      body: (
        <label className="wiz-inline">
          <AutoSelect label="Follow up after appointment: how long after" item={value.post_appointment_follow_up} onSet={(k, v) => setSetting("post_appointment_follow_up", k, v)} setting="hours_after" options={[[2, "2 hours"], [24, "1 day"], [72, "3 days"]]} /> after, by
          <AutoSelect label="Follow up after appointment: by" item={value.post_appointment_follow_up} onSet={(k, v) => setSetting("post_appointment_follow_up", k, v)} setting="channel" numeric={false} options={[["sms", "text"], ["email", "email"]]} />
        </label>
      ),
    },
    {
      type: "quote_follow_up",
      title: "Quote follow up",
      description: "Check in with people who were sent a quote and haven't replied.",
      body: (
        <label className="wiz-inline">
          After <AutoSelect label="Quote follow up: after" item={value.quote_follow_up} onSet={(k, v) => setSetting("quote_follow_up", k, v)} setting="hours_after" options={[[24, "1 day"], [48, "2 days"], [72, "3 days"]]} />, up to <AutoSelect label="Quote follow up: tries" item={value.quote_follow_up} onSet={(k, v) => setSetting("quote_follow_up", k, v)} setting="max_attempts" options={[[1, "1 try"], [2, "2 tries"], [3, "3 tries"]]} />, by <AutoSelect label="Quote follow up: by" item={value.quote_follow_up} onSet={(k, v) => setSetting("quote_follow_up", k, v)} setting="channel" numeric={false} options={[["sms", "text"], ["email", "email"]]} />
        </label>
      ),
    },
    {
      type: "lead_reactivation",
      title: "Win back quiet customers",
      description: "Message customers you haven't heard from in a while. Only those who agreed to marketing messages get one.",
      body: (
        <label className="wiz-inline">
          After <AutoSelect label="Win back: after" item={value.lead_reactivation} onSet={(k, v) => setSetting("lead_reactivation", k, v)} setting="days_inactive" options={[[14, "2 weeks"], [30, "30 days"], [60, "60 days"], [90, "90 days"]]} /> without contact, by <AutoSelect label="Win back: by" item={value.lead_reactivation} onSet={(k, v) => setSetting("lead_reactivation", k, v)} setting="channel" numeric={false} options={[["sms", "text"], ["email", "email"]]} />
        </label>
      ),
    },
    {
      type: "waitlist_offer",
      title: "Waitlist offers",
      description: `When ${/^[aeiou]/i.test(appt) ? "an" : "a"} ${appt} opens up, offer it to people waiting.`,
      body: (
        <label className="wiz-inline">
          Offer to <AutoSelect label="Waitlist offers: people to offer to" item={value.waitlist_offer} onSet={(k, v) => setSetting("waitlist_offer", k, v)} setting="offers" options={[[1, "1"], [2, "2"], [3, "3"], [5, "5"]]} /> people, each gets <AutoSelect label="Waitlist offers: time each gets" item={value.waitlist_offer} onSet={(k, v) => setSetting("waitlist_offer", k, v)} setting="offer_minutes" options={[[15, "15 min"], [30, "30 min"], [60, "1 hour"]]} />, by text
        </label>
      ),
    },
    {
      type: "staff_unavailable",
      title: "Team member unavailable",
      description: `Tell customers and offer another time when their ${appt} can't go ahead.`,
      body: (
        <label className="wiz-inline">
          Notify by <AutoSelect label="Team member unavailable: notify by" item={value.staff_unavailable} onSet={(k, v) => setSetting("staff_unavailable", k, v)} setting="channel" numeric={false} options={[["sms", "text"], ["call", "AI call"]]} />
        </label>
      ),
    },
  ];

  return (
    <>
      {industryName && (
        <div className="wiz-note">
          These starting choices are the usual ones for <strong>{industryName}</strong>. Change anything you like.
        </div>
      )}
      <div className="wiz-note">
        Automations are saved as <strong>paused</strong> and start running only when this business
        goes live. Wording uses this business's terms ({appts}).
      </div>
      <div className="wiz-automation-list">
        {cards.map((card) => (
          <div key={card.type} className={`wiz-automation ${value[card.type].enabled ? "on" : ""}`}>
            <div className="wiz-module-top">
              <div>
                <strong>{card.title}</strong>
                <p>{card.description}</p>
              </div>
              <Toggle checked={value[card.type].enabled} label={card.title} onChange={(enabled) => set(card.type, { enabled })} />
            </div>
            <div className="wiz-automation-body">{card.body}</div>
          </div>
        ))}
      </div>
    </>
  );
}


// ---------------------------------------------------------------------------
// Owner and verification: documents
// ---------------------------------------------------------------------------

export function AutomationsCombinedStep(props) {
  return (
    <>
      <AutomationSwitchesStep {...props} />
      <details className="wiz-advanced">
        <summary><span>Fine tune timing and channels</span><small>Optional. The usual settings for the industry are already chosen.</small></summary>
        <AutomationsStep value={props.value} onChange={props.onChange} terminology={props.terminology} industryName={props.industryName} />
      </details>
    </>
  );
}
