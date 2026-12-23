-- Zella Voice: a bad stored merge link never breaks a website or Meta lead form (NN-8, SEC-13, REL-1).
-- WHY: zella_form_consent_confirm_trg and zella_form_lead_review (sql/zella_form_lead_match.sql, applied) turned a
--   customer's metadata.merged_into into an id themselves. A value that isn't an id made the cast fail, so a new lead
--   from a form, or the review of one, failed with it.
-- WHAT (one exact text edit in each): both read it through zella_evidence_uuid (sql/zella_consent_tie_opt_out.sql), which
--   gives no value for a bad one: the record then counts as not merged. Nothing else changes, and a good link reads the same.
-- NEEDS: sql/zella_consent_tie_opt_out.sql first; before it, VERSION_MISMATCH naming it. Order against
--   sql/zella_merge_keeps_opt_out.sql doesn't matter.
-- VERSION GUARD (DB-3): exact text, checked against its result. Originals in zella_function_archive.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (nobody but the database owner calls them).
-- VERIFY: tests/form_lead_merged_into/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_form_lead_merged_into_rollback.sql (exact). Run it before the tie file's rollback.
begin;
set local lock_timeout = '3s';
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  v constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_form_consent_confirm_trg()',
      'from', 'f548c944a80e63333b5d63f5079f0b8d', 'to', 'cceed4bb35a2eaf480837ae47790f869',
      'o', $o$(l.metadata ->> 'merged_into')::uuid$o$, 'n', $n$public.zella_evidence_uuid(l.metadata, 'merged_into')$n$),
    jsonb_build_object('sig', 'public.zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)',
      'from', 'c3b1e1507b49b7a25c7a68caab77aee7', 'to', 'e5bf0e9942696a39435b65e6a1363859',
      'o', $o$(c.metadata ->> 'merged_into')::uuid$o$, 'n', $n$public.zella_evidence_uuid(c.metadata, 'merged_into')$n$));
  e jsonb; s text; d text; v_new text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_uuid(jsonb,text)'))) <> '89a958a990a398060903a33883097f1d' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first';
  end if;
  for e in select * from jsonb_array_elements(v) loop
    s := e ->> 'sig';
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = e ->> 'to' then
      if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_form_lead_merged_into' and a.signature = s
                       and md5(a.definition) = a.definition_md5 and a.definition_md5 = e ->> 'from') then
        raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
      end if;
      continue;   -- already applied
    end if;
    if md5(d) <> e ->> 'from' or (length(d) - length(replace(d, e ->> 'o', ''))) / length(e ->> 'o') <> 1 then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s, md5(d);
    end if;
    v_new := replace(d, e ->> 'o', e ->> 'n');
    if md5(v_new) <> e ->> 'to' then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_form_lead_merged_into', s, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
commit;
