// Zella Voice - Email Sender: turn one claimed reminder into a "prepare this email" request.
// Only email reminders are handled here. Anything else is skipped with a visible reason, never dropped silently.
const r = $json;
// The work envelope from zella_claim_reminders_enveloped (F-06, TEN-13): every finish carries the business and the
// claim token, added by the Finish reminder node. No envelope: an empty one, so the database refuses the finish.
const env = r.envelope && typeof r.envelope === 'object' ? { p_business_id: r.envelope.business_id ?? null, p_claim_token: r.envelope.claim_token ?? null } : {};
const skip = (reason) => ({ json: { reminder_id: r.reminder_id, envelope: env, finish: { rpc: 'zella_skip_reminder', body: { p_reminder_id: r.reminder_id, p_reason: reason } } } });

const templates = { reminder: 'appointment_reminder', confirmation_request: 'appointment_reminder', confirmation: 'appointment_confirmation' };
const key = templates[r.kind];
if (r.channel !== 'email') return skip('channel_not_email:' + r.channel);
if (!key) return skip('unknown_reminder_kind:' + r.kind);

const tz = (r.business && r.business.timezone) || 'America/New_York';
const start = new Date(r.appointment && r.appointment.start_time);
if (isNaN(start.getTime())) return skip('invalid_appointment_time');
const date = start.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric', timeZone: tz });
// The business's zone is named when the customer's own zone is known and different (audit row 37, COM-3).
const zoned = !!(r.customer && r.customer.timezone) && r.customer.timezone !== tz;
const time = start.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: tz, ...(zoned ? { timeZoneName: 'short' } : {}) });
const label = (r.appointment.title || 'appointment').toString().trim().slice(0, 80) || 'appointment';

return {
  json: {
    reminder_id: r.reminder_id,
    envelope: env,
    business_id: r.business.id,
    customer_id: r.customer.id,
    template_key: key,
    prepare: {
      p_business_id: r.business.id,
      p_customer_id: r.customer.id,
      p_template_key: key,
      // action_buttons: the database adds Confirm, Reschedule and Cancel buttons on this message's own link
      // (sql/zella_email_action_buttons.sql); without a link it adds none
      p_vars: { appointment: label, date, time, reschedule_line: typeof r.reschedule_line === 'string' ? r.reschedule_line : '', action_buttons: 'true' },
      p_purpose: 'transactional',
    },
    finish: null,
  },
};
