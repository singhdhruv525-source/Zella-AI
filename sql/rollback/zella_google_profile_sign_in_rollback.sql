-- Undoes sql/zella_google_profile_sign_in.sql exactly. Run with sql/rollback/run.sh, with the owner's approval.
--   * Refuses (REVIEWS_LIVE) while reviews_live is on: the restored functions would read and post with Zella Voice's
--     old shared Google login. Turn it off first. The settings table (against writes) and the connections table are
--     locked to commit first, so the switch can't be turned on or inserted, nor a connection saved, while it runs.
--   * Each changed function goes back to its archived original, byte for byte: zella_oauth_state_issue,
--     zella_review_claim_fetch, _claim_posts, _work_waiting,
--     zella_reviews_list, zella_review_decide, zella_review_ingest (production's or
--     sql/zella_review_brand_name.sql's, whichever it was), zella_review_source_save (and its grant to signed-in
--     people), zella_run_scheduled_job, zella_run_schedule_group and
--     zella_export_left_out. Refuses (ROLLBACK_DRIFT) when one is neither this
--     file's version nor the original, for example when another migration changed it since: roll that one back first.
--   * oauth_states: Google profile sign-ins (short lived, never customer data) are deleted and the provider check is
--     put back exactly as it was.
--   * The new functions are dropped (zella_review_ingest_for among them). The trigger that removes a deleted
--     connection's Vault token, and its function, go with the connections table: kept connections keep them.
--   * Data: when nobody ever connected Google (no google_profile_connections row), every new table, column, constraint,
--     index and the google_reply_wait_days setting are removed, so the schema is production's again. Once anyone
--     connected, the connections (and their Vault secrets, still removed with a deleted connection), the links' new
--     columns and the reviews' locations are kept (rollbacks never delete data); only the short-lived location lists
--     are emptied. Audit rows and alerts stay.
-- Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md): read committed, then the project's schema change lock
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- then each lock it needs on production's tables is waited for at most 2 seconds: held elsewhere, the file stops with
-- nothing changed and is run again, never a queue of the app's reads behind its waiting lock (reviewer P3 on #267)
set local lock_timeout = '2s';

do $rb$
declare r record; d text; v_orig text; v_md5 text; v_def jsonb; v_used boolean := false; v_have boolean;
begin
  -- held to commit (CodeAnt on #267): the settings table against writes (a row lock would lock nothing while
  -- reviews_live has no row, and an insert of it on would then commit after this check), so reviews_live can't be
  -- turned on or inserted between this check and the commit (a write in progress finishes first, and is then seen;
  -- reads go on); and the connections table, so no sign-in saves a
  -- connection after "nobody connected" is decided below and has it dropped with its Vault token left behind (one
  -- saving now finishes first and is seen; a later one waits, then fails with the dropped table, its Vault secret undone)
  lock table public.platform_settings in share row exclusive mode;
  if to_regclass('public.google_profile_connections') is not null then
    execute 'lock table public.google_profile_connections in share row exclusive mode';
  end if;
  if coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) then
    raise exception 'REVIEWS_LIVE: turn reviews_live off before rolling back sql/zella_google_profile_sign_in.sql';
  end if;
  -- every changed function is this file's version or already the original, before anything changes. Each version this
  -- file makes is paired with the original it was made from: the archived text is run only when its stored md5 and the
  -- md5 of its text are both that paired original (ROLLBACK_ARCHIVE_MISSING or ROLLBACK_DRIFT otherwise), and a drifted
  -- archive row is refused whatever the function's current version. A function that is missing is never recreated. With
  -- no archive row (a second run, or a lost row) a function must already be one of its originals: anything else is
  -- refused, never taken for "already back" (CodeAnt on #267).
  for r in select sig, array_agg(mine) as mine, array_agg(orig) as orig from (values
      ('public.zella_oauth_state_issue(text,uuid,uuid,text,integer)', '9383a831f71d847afa51975aeebde197', '3c293bb1bf7ccf7dcd378e079467d1f0'),
      ('public.zella_review_claim_fetch(integer)',          '0c2bc4c3d33e269a256e59d559d0640c', 'dacc5e7c8b016b864e17ebbb33099704'),
      ('public.zella_review_claim_posts(integer)',          '5e45ee97ac2b0990b5be47a3f36a65e0', 'cf902679ce839cffc5ea888b39aa769f'),
      ('public.zella_review_work_waiting()',                '25117bfa52396f0ef0e3e67eebc2de77', '2324e46734388b42d264c2b15b7d6478'),
      ('public.zella_reviews_list(uuid,text)',              '9ffb157a6e96d5fd06d5764af51ada1f', 'e2786339cb0558569995b908ed0984e8'),
      ('public.zella_review_decide(uuid,text,text)',        '98977cad95f940dd14dac9499efbff34', '3abc7388988bc67c6cec125d4bee4d86'),
      ('public.zella_review_ingest(uuid,integer,jsonb)',    'df98a4bf8ecb5bd80561cdf696978667', '6a30e27a2bca2377eb3964298ae91109'),
      ('public.zella_review_ingest(uuid,integer,jsonb)',    'df98a4bf8ecb5bd80561cdf696978667', '68a20cbc260f8672091f7f826465579b'),
      ('public.zella_review_source_save(uuid,text,text,boolean)', '8f8344fd3be999bef6fc47bcb45424bd', '66f5340d37049e59141bd049b417f0c9'),
      ('public.zella_export_left_out()',                    'd9da95162b4eaafc473479e67ea216a1', '5ccd91c7ae5c29c98d1f3147a3a3729c'),
      ('public.zella_export_left_out()',                    '2eafec2a063e8797985d36dfe751f32b', '54d8b9985e8ab4a8df3bd9e401f1c05b'),
      ('public.zella_export_left_out()',                    '4e1474fad633b1a90b2790a0fc48496f', '99e1f67b5e74632b79600f036950ddb3'),
      ('public.zella_export_left_out()',                    '6f736a8eca7d1ac2428de9605f6f6222', '1f396ffce4e6d2db9559f41c7259276c'),
      ('public.zella_run_scheduled_job(text)',              '11f98c25c79c4358e48068d89bb5c64a', 'd18b6abe08cff38711d23510e9597434'),
      ('public.zella_run_schedule_group(text)',             '4e1f925fbc5a1cc791a06dc276b558ed', 'd8d204d694f2626f2ad393affcff3ac7')) t(sig, mine, orig)
      group by sig loop
    if to_regprocedure(r.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', r.sig; end if;
    d := pg_get_functiondef(r.sig::regprocedure);
    v_orig := null; v_md5 := null;
    select definition, definition_md5 into v_orig, v_md5 from public.zella_function_archive
     where migration = 'zella_google_profile_sign_in' and signature = r.sig;
    v_have := found;
    if v_have and (v_orig is null or v_md5 is null or md5(v_orig) is distinct from v_md5 or not coalesce(v_md5 = any (r.orig), false)) then
      raise exception 'ROLLBACK_DRIFT: the archived original of % does not match a version this file was made from', r.sig;
    end if;
    if md5(d) = any (r.mine) then
      if not v_have then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing', r.sig; end if;
      if not exists (select 1 from unnest(r.mine, r.orig) u(m, o) where u.m = md5(d) and u.o = v_md5) then
        raise exception 'ROLLBACK_DRIFT: the archived original of % is not the one its current version was made from', r.sig;
      end if;
    elsif not v_have then
      -- no archive row: only an original it was made from is "already back"; anything else changed it since
      if not (md5(d) = any (r.orig)) then
        raise exception 'ROLLBACK_DRIFT: % is neither the version sql/zella_google_profile_sign_in.sql left nor an original, and its archived original is missing', r.sig;
      end if;
    elsif md5(d) is distinct from v_md5 then
      -- neither this file's version nor its archived original: something else changed it
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_google_profile_sign_in.sql left', r.sig;
    end if;
  end loop;

  -- functions back to their originals
  for r in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_google_profile_sign_in' loop
    if md5(pg_get_functiondef(r.signature::regprocedure)) is distinct from r.definition_md5 then
      execute r.definition;
      if md5(pg_get_functiondef(r.signature::regprocedure)) is distinct from r.definition_md5 then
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
  comment on table public.oauth_states is 'Calendar and mailbox sign ins started by calendar-connect and business-email: single use, short lived, server only';

  -- the new functions. The trigger that removes a deleted connection's Vault token goes only with the connections
  -- table (below, when nobody connected): kept connections keep it, so a business deleted later never leaves a usable
  -- refresh token in Vault (CodeAnt on #267)
  drop function if exists public.zella_google_profile_can_connect(uuid), public.zella_google_profile_connection_save(uuid, uuid, text, text, text, text, text),
    public.zella_google_profile_candidates(uuid), public.zella_google_profile_candidates_save(uuid, uuid, jsonb, text), public.zella_google_profile_link(uuid),
    public.zella_google_profile_disconnect(uuid, uuid), public.zella_google_profile_revoke_result(uuid, boolean),
    public.zella_google_profile_credentials(uuid, uuid), public.zella_review_post_result_for(uuid, uuid, integer), public.zella_google_profile_refused(uuid, text, uuid), public.zella_google_profile_expire_waiting(),
    public.zella_google_profile_status(uuid), public.zella_admin_google_profile_unlink(uuid, text), public.zella_google_profile_usable(uuid),
    public.zella_google_profile_owner_ok(uuid, uuid), public.zella_google_profile_mask_email(text), public.zella_review_post_begin(uuid, uuid, uuid), public.zella_google_profile_connect_check(uuid), public.zella_review_post_release(uuid, uuid),
    public.zella_review_ingest_for(uuid, uuid, integer, jsonb, text),
    public.zella_review_post_not_sent(uuid, uuid, text, integer),
    public.zella_review_post_found_reply(uuid, uuid, text, text), public.zella_review_fetch_now(uuid);

  -- data: removed only when nobody ever connected. The tables are read only through dynamic SQL, after to_regclass: a
  -- second run, after an unused rollback dropped them, must not reference them (CodeAnt nitpick on #267)
  if to_regclass('public.google_profile_connections') is not null then
    execute 'select exists (select 1 from public.google_profile_connections)' into v_used;
  end if;
  if to_regclass('public.google_profile_candidates') is not null then execute 'delete from public.google_profile_candidates'; end if;
  if not v_used then
    drop index if exists public.review_sources_google_location_uq;
    drop index if exists public.review_sources_connection_idx;
    alter table public.review_sources drop constraint if exists review_sources_connection_fkey,
      drop constraint if exists review_sources_verification_check, drop constraint if exists review_sources_verified_connection_check,
      drop constraint if exists review_sources_location_title_check,
      drop constraint if exists review_sources_fetch_resume_token_check;
    alter table public.review_sources drop column if exists verification, drop column if exists connection_id, drop column if exists verified_at,
      drop column if exists location_title, drop column if exists waiting_since, drop column if exists fetch_claim_hash,
      drop column if exists fetch_seen_until,
      drop column if exists fetch_resume_token, drop column if exists fetch_resume_mark,
      drop column if exists fetch_restarted_at;
    alter table public.reviews drop constraint if exists reviews_google_location_id_check;
    alter table public.reviews drop column if exists google_location_id, drop column if exists post_sending_at, drop column if exists post_claim_hash;
    drop table if exists public.google_profile_candidates;
    drop table if exists public.google_profile_connections;   -- and its trigger
    drop function if exists public.zella_google_profile_connection_gone();
    delete from public.platform_settings where key = 'google_reply_wait_days' and value = '7'::jsonb;
  end if;

  delete from public.zella_function_archive where migration = 'zella_google_profile_sign_in';
  delete from public.zella_migration_values where migration = 'zella_google_profile_sign_in';
end $rb$;

commit;
