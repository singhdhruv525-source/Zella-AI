// Zella Voice - SMS Sender: turn one claimed reminder into a "prepare this text" request.
// Only texts are handled here. Other channels are skipped with a visible reason, never dropped silently.
const r = $json;
// The work envelope from zella_claim_reminders_enveloped (F-06, TEN-13): every finish carries the business and the
// claim token, added by the Finish reminder node. No envelope: an empty one, so the database refuses the finish.
const env = r.envelope && typeof r.envelope === 'object' ? { p_business_id: r.envelope.business_id ?? null, p_claim_token: r.envelope.claim_token ?? null } : {};
const skip = (reason) => ({ json: { reminder_id: r.reminder_id, envelope: env, finish: { rpc: 'zella_skip_reminder', body: { p_reminder_id: r.reminder_id, p_reason: reason } } } });

const templates = { reminder: 'appointment_reminder', confirmation_request: 'appointment_reminder', confirmation: 'appointment_confirmation' };
const key = templates[r.kind];
if (r.channel !== 'sms') return skip('channel_not_supported_yet:' + r.channel);
if (!key) return skip('unknown_reminder_kind:' + r.kind);

__APPOINTMENT_WHEN__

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
      p_vars: { appointment: label, date, time, reschedule_line: typeof r.reschedule_line === 'string' ? r.reschedule_line : '' },
      p_purpose: 'transactional',
    },
    finish: null,
  },
};
