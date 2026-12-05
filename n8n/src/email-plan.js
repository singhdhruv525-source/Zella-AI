// Zella Voice - Email Sender: turn one claimed reminder into a "prepare this email" request.
// Only email reminders are handled here. Anything else is skipped with a visible reason, never dropped silently.
const r = $json;
const skip = (reason) => ({ json: { reminder_id: r.reminder_id, finish: { rpc: 'zella_skip_reminder', body: { p_reminder_id: r.reminder_id, p_reason: reason } } } });

const templates = { reminder: 'appointment_reminder', confirmation_request: 'appointment_reminder', confirmation: 'appointment_confirmation' };
const key = templates[r.kind];
if (r.channel !== 'email') return skip('channel_not_email:' + r.channel);
if (!key) return skip('unknown_reminder_kind:' + r.kind);

__APPOINTMENT_WHEN__

return {
  json: {
    reminder_id: r.reminder_id,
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
