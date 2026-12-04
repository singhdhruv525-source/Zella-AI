-- Run by tests/export_summary_privacy/run.sh on an ISOLATED copy of production's database. Synthetic rows, rolled back.
-- The finding (CodeRabbit PR #224): a whole business export leaves out calls.transcript and calls.summary in a
-- sensitive industry (zella_business_export.sql: "call transcripts and summaries"), but zella_export_rows kept
-- call_insights.summary and callbacks.summary, which summarise the same calls (PRV-2, PRV-3).
begin;
do $$
declare
  dental uuid; plain uuid; b_sens uuid; b_plain uuid; c_sens uuid; c_plain uuid;
  j_sens uuid := gen_random_uuid(); j_plain uuid := gen_random_uuid(); tok uuid := gen_random_uuid();
  r jsonb; t text;
begin
  select id into dental from public.industries where slug = 'dental';
  select id into plain from public.industries where not sensitive order by name limit 1;
  assert dental is not null and plain is not null, 'fixture: industries missing';
  insert into public.businesses (name, industry_id) values ('Export Dental', dental) returning id into b_sens;
  insert into public.businesses (name, industry_id) values ('Export Plain', plain) returning id into b_plain;
  insert into public.calls (business_id, direction, transcript, summary) values
    (b_sens, 'inbound', 'sens-transcript', 'sens-call-summary') returning id into c_sens;
  insert into public.calls (business_id, direction, transcript, summary) values
    (b_plain, 'inbound', 'plain-transcript', 'plain-call-summary') returning id into c_plain;
  insert into public.call_insights (business_id, call_id, summary) values
    (b_sens, c_sens, 'sens-insight-summary'), (b_plain, c_plain, 'plain-insight-summary');
  insert into public.callbacks (business_id, call_id, reason, summary) values
    (b_sens, c_sens, 'requested', 'sens-callback-summary'), (b_plain, c_plain, 'requested', 'plain-callback-summary');
  insert into public.business_export_jobs (id, business_id, business_name, status, requested_by, request_reason, claim_token, claimed_at, started_at)
  values (j_sens, b_sens, 'Export Dental', 'running', gen_random_uuid(), 'test export', tok, now(), now()),
         (j_plain, b_plain, 'Export Plain', 'running', gen_random_uuid(), 'test export', tok, now(), now());

  foreach t in array array['calls', 'call_insights', 'callbacks'] loop
    r := public.zella_export_rows(j_sens, tok, t, null, 100) -> 'rows';
    assert jsonb_array_length(r) = 1, format('sensitive %s: expected its 1 row, got %s', t, r);
    assert r::text not like '%sens-%summary%' and r::text not like '%sens-transcript%',
      format('sensitive %s: a call summary or transcript is in the export: %s', t, r);
    assert not (r -> 0 ? 'summary'), format('sensitive %s: the summary column is in the export', t);
    r := public.zella_export_rows(j_plain, tok, t, null, 100) -> 'rows';
    assert jsonb_array_length(r) = 1 and r -> 0 ->> 'summary' like 'plain-%summary', format('plain %s lost its summary: %s', t, r);
  end loop;
  assert (public.zella_export_rows(j_plain, tok, 'calls', null, 100) -> 'rows' -> 0 ->> 'transcript') = 'plain-transcript',
    'plain calls lost their transcript';
  -- the callback's other fields stay (only the summary is left out)
  assert (public.zella_export_rows(j_sens, tok, 'callbacks', null, 100) -> 'rows' -> 0 ->> 'reason') = 'requested',
    'the sensitive callback lost its other fields';
end $$;
rollback;
