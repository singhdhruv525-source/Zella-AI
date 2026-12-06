return {
  json: {
    ...ids,
    live: b.live === true,
    from: b.from || null,
    to: b.to,
    text: b.body,
    finish: null,
    log: {
      p_business_id: plan.business_id,
      p_customer_id: plan.customer_id,
      p_to: b.to,
      p_from: b.from || '',
      p_body: b.body,
      p_dedupe_key: dedupeKey,
      p_status: b.live === true ? 'queued' : 'dry_run',
      p_meta: { ...ids, template_id: b.template_id, template_version: b.template_version, dry_run: b.live !== true },
    },
  },
};
