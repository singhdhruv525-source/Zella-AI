// Who sends (sql/zella_business_email_send.sql): the business's verified domain or the fallback, both through Resend,
// or its connected mailbox through Gmail or Microsoft Graph. Anything else is Resend.
const transport = b.transport === 'gmail' || b.transport === 'outlook' ? b.transport : 'resend';
const route = typeof b.sender_route === 'string' && /^[a-z_]{1,20}$/.test(b.sender_route) ? b.sender_route : 'fallback';

return {
  json: {
    ...ids,
    live: b.live === true,
    transport,
    from: b.from || null,
    from_name: b.from_name || '',
    reply_to: b.reply_to || null,
    ...extra,
    to: b.to,
    subject: b.subject,
    text: b.body_text,
    html: b.body_html,
    finish: null,
    log: {
      p_business_id: plan.business_id,
      p_customer_id: plan.customer_id,
      p_to: b.to,
      p_from: b.from || '',
      p_subject: b.subject,
      p_body_text: b.body_text,
      p_body_html: b.body_html,
      p_dedupe_key: dedupeKey,
      p_status: b.live === true ? 'queued' : 'dry_run',
      p_meta: { ...ids, template_id: b.template_id, template_version: b.template_version, dry_run: b.live !== true, transport, sender_route: route,
        // the claim token rides in this call only, as for texts: the database finishes a refused item with it and never stores it
        ...(plan.envelope && plan.envelope.p_claim_token ? { claim_token: plan.envelope.p_claim_token } : {}) },
    },
  },
};
