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
      // the work envelope's claim token (F-06, TEN-13) rides in this call only: the database checks it to hold or skip
      // this claimed item at the dispatch boundary and removes it before anything is stored (owner ruling on #736)
      p_meta: { ...ids, template_id: b.template_id, template_version: b.template_version, dry_run: b.live !== true,
        ...(plan.envelope && plan.envelope.p_claim_token ? { claim_token: plan.envelope.p_claim_token } : {}) },
    },
  },
};
