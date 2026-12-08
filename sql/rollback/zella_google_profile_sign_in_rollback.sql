-- Undoes sql/zella_google_profile_sign_in.sql exactly. Run with sql/rollback/run.sh, with the owner's approval.
--   * Refuses (REVIEWS_LIVE) while reviews_live is on: the restored functions would read and post with Zella Voice's
--     old shared Google login. Turn it off first.
--   * Each changed function goes back to its archived original, byte for byte: zella_oauth_state_issue (production's or
--     the mailbox file's version, whichever it was), zella_review_claim_fetch, _claim_posts, _work_waiting,
--     zella_reviews_list, zella_review_decide, zella_review_ingest, zella_review_source_save (and its grant to signed-in
--     people), zella_run_scheduled_job and zella_run_schedule_group. Refuses (ROLLBACK_DRIFT) when one is neither this
--     file's version nor the original, for example when another migration changed it since: roll that one back first.
--   * oauth_states: Google profile sign-ins (short lived, never customer data) are deleted and the provider check is
--     put back exactly as it was.
--   * The new functions are dropped.
--   * Data: when nobody ever connected Google (no google_profile_connections row), every new table, column, constraint,
--     index and the google_reply_wait_days setting are removed, so the schema is production's again. Once anyone
--     connected, the connections (and their Vault secrets), the links' new columns and the reviews' locations are kept
--     (rollbacks never delete data); only the short-lived location lists are emptied. Audit rows and alerts stay.
-- Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md): read committed, then the project's schema change lock
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $rb$
declare r record; d text; v_orig text; v_md5 text; v_def jsonb; v_used boolean;
begin
  if coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) then
    raise exception 'REVIEWS_LIVE: turn reviews_live off before rolling back sql/zella_google_profile_sign_in.sql';
  end if;
  -- every changed function is this file's version or already the original, before anything changes
  for r in select * from (values
      ('public.zella_oauth_state_issue(text,uuid,uuid,text,integer)', array['7e97f7aa8692087f41a58189db1b1801', '9383a831f71d847afa51975aeebde197'], ''::text),
      ('public.zella_review_claim_fetch(integer)',          array['57ed826173edc95321207f0e865cf294'], ''),
      ('public.zella_review_claim_posts(integer)',          array['d89bd03a841877de6464d1c89116d806'], ''),
      ('public.zella_review_work_waiting()',                array['25117bfa52396f0ef0e3e67eebc2de77'], ''),
      ('public.zella_reviews_list(uuid,text)',              array['9ffb157a6e96d5fd06d5764af51ada1f'], ''),
      ('public.zella_review_decide(uuid,text,text)',        array['98977cad95f940dd14dac9499efbff34'], ''),
      ('public.zella_review_ingest(uuid,integer,jsonb)',    array['d6c326d6fd0e44cc4116cf9a2d3fdd59'], ''),
      ('public.zella_review_source_save(uuid,text,text,boolean)', array['8f8344fd3be999bef6fc47bcb45424bd'], ''),
      ('public.zella_run_scheduled_job(text)',              array['11f98c25c79c4358e48068d89bb5c64a'], ''),
      ('public.zella_run_schedule_group(text)',             array['76930df8564d05d7cbb59d45511629e9'], '')) t(sig, mine, x) loop
    if to_regprocedure(r.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', r.sig; end if;
    d := pg_get_functiondef(r.sig::regprocedure);
    if md5(d) = any (r.mine) then
      select definition, definition_md5 into v_orig, v_md5 from public.zella_function_archive
       where migration = 'zella_google_profile_sign_in' and signature = r.sig;
      if v_orig is null or md5(v_orig) <> v_md5 then raise exception 'ROLLBACK_DRIFT: the archived original of % is missing or does not match', r.sig; end if;
    elsif not exists (select 1 from public.zella_function_archive where migration = 'zella_google_profile_sign_in' and signature = r.sig)
          or md5(d) <> (select definition_md5 from public.zella_function_archive where migration = 'zella_google_profile_sign_in' and signature = r.sig) then
      -- neither this file's version nor its archived original: something else changed it
      if exists (select 1 from public.zella_function_archive where migration = 'zella_google_profile_sign_in' and signature = r.sig) then
        raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_google_profile_sign_in.sql left', r.sig;
      end if;
    end if;
  end loop;

  -- functions back to their originals
  for r in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_google_profile_sign_in' loop
    if md5(pg_get_functiondef(r.signature::regprocedure)) <> r.definition_md5 then
      execute r.definition;
      if md5(pg_get_functiondef(r.signature::regprocedure)) <> r.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: % did not come back exactly', r.signature;
      end if;
    end if;
  end loop;
  grant execute on function public.zella_review_source_save(uuid, text, text, boolean) to authenticated;

  -- sign-in states: the provider check exactly as it was
  select value into v_def from public.zella_migration_values where migration = 'zella_google_profile_sign_in' and key = 'oauth_states_provider_check';
  if v_def is not null then
    delete from public.oauth_states where provider = 'google_profile';
    alter table public.oauth_states drop constraint if exists oauth_states_provider_check;
    execute 'alter table public.oauth_states add constraint oauth_states_provider_check ' || (v_def #>> '{}');
  end if;
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.oauth_states'::regclass and conname = 'oauth_states_provider_check') like '%gmail%' then
    comment on table public.oauth_states is 'Calendar and mailbox sign ins started by calendar-connect and business-email: single use, short lived, server only';
  else
    comment on table public.oauth_states is 'Calendar sign ins started by calendar-connect: single use, short lived, server only';
  end if;

  -- the new functions
  drop function if exists public.zella_google_profile_can_connect(uuid), public.zella_google_profile_connection_save(uuid, uuid, text, text, text, text, text),
    public.zella_google_profile_candidates(uuid), public.zella_google_profile_candidates_save(uuid, uuid, jsonb, text), public.zella_google_profile_link(uuid),
    public.zella_google_profile_disconnect(uuid, uuid), public.zella_google_profile_revoke_result(uuid, boolean),
    public.zella_google_profile_credentials(uuid, timestamptz), public.zella_review_post_result_for(uuid, timestamptz, integer), public.zella_google_profile_refused(uuid, text, uuid), public.zella_google_profile_expire_waiting(),
    public.zella_google_profile_status(uuid), public.zella_admin_google_profile_unlink(uuid, text), public.zella_google_profile_usable(uuid),
    public.zella_google_profile_owner_ok(uuid, uuid), public.zella_google_profile_mask_email(text), public.zella_review_post_begin(uuid, timestamptz), public.zella_google_profile_connect_check(uuid), public.zella_review_post_release(uuid, timestamptz);

  -- data: removed only when nobody ever connected
  v_used := to_regclass('public.google_profile_connections') is not null and exists (select 1 from public.google_profile_connections);
  if to_regclass('public.google_profile_candidates') is not null then delete from public.google_profile_candidates; end if;
  if not v_used then
    drop index if exists public.review_sources_google_location_uq;
    drop index if exists public.review_sources_connection_idx;
    alter table public.review_sources drop constraint if exists review_sources_connection_fkey,
      drop constraint if exists review_sources_verification_check, drop constraint if exists review_sources_verified_connection_check,
      drop constraint if exists review_sources_location_title_check;
    alter table public.review_sources drop column if exists verification, drop column if exists connection_id, drop column if exists verified_at,
      drop column if exists location_title, drop column if exists waiting_since;
    alter table public.reviews drop constraint if exists reviews_google_location_id_check;
    alter table public.reviews drop column if exists google_location_id, drop column if exists post_sending_at;
    drop table if exists public.google_profile_candidates;
    drop table if exists public.google_profile_connections;
    delete from public.platform_settings where key = 'google_reply_wait_days' and value = '7'::jsonb;
  end if;

  delete from public.zella_function_archive where migration = 'zella_google_profile_sign_in';
  delete from public.zella_migration_values where migration = 'zella_google_profile_sign_in';
end $rb$;

commit;
