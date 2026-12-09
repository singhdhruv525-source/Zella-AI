-- Rollback of sql/zella_live_switches.sql: puts the five changed functions back exactly as that file found them (from
-- zella_function_archive: production's, or #727's zella_prepare_sms when #727 came first, owner decision D-258, or for
-- zella_prepare_email the version sql/zella_email_action_buttons.sql left), and removes the guard, the new functions and the switch list. live_switch_requests and every
-- request in it are kept (a rollback never deletes data; it stays server only, and applying the file again uses it).
-- Refuses (ROLLBACK_DRIFT) while a business is in message only (rolling back would put it back to full service without
-- the second person R2 asks for), while a request is waiting, or if any function is neither a version it applies to nor
-- that file's (each restore is checked against the md5 of the version it was applied to first).
-- No platform switch changes. The audit trail stays in audit_logs. Safe to run twice.
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- platform_settings is read on the voice path (zella_vapi_authenticate, zella_assistant_for_call, zella_call_config):
-- every lock below waits at most 5 seconds; when the table is busy the rollback fails, changing nothing, and is run again
-- when quiet (SCL-4, REL-3; the backend review of #730, as sql/zella_sms_stop_line.sql does)
set local lock_timeout = '5s';

do $$
declare
  f record; d text;
  mine constant jsonb := '{
    "public.zella_message_only(uuid)": "176ea134ef1067b01619d89c5ff4decd",
    "public.zella_live_switch_guard()": "d32c013132b9b33763ee632ccda26823",
    "public.zella_live_switch_off(uuid,text,uuid,text,text)": "8244d5d1f3edeb9d5d134761da49ae44",
    "public.zella_live_switch_request_on(uuid,text,uuid,text)": "8ade1352b4f6aa5de1577458acc2d44a",
    "public.zella_live_switch_decide(uuid,uuid,boolean,text,text)": "7460bd96b11a0954306e0df84f77d388",
    "public.zella_live_switch_cancel(uuid,uuid)": "3566b95321285bc87f0ed60094f0916a",
    "public.zella_live_switches(uuid)": "3c816a7b46f8f6ded74516cff2f16c92",
    "public.zella_live_switch_lock(text,uuid)": "8da0771cd24d5246589e3ffaf56e6176"
  }';
  -- each function's md5s before the file and after it, as exact pairs (the n-th before became the n-th after);
  -- zella_prepare_sms: production's, or #727's (sql/zella_sms_stop_line.sql, owner decision D-258); zella_prepare_email:
  -- production's, or as sql/zella_email_action_buttons.sql leaves it; anything else is drift
  patched constant jsonb := '{
    "public.zella_setup_disabled_tools(uuid)": [["6db5d471c7e40da81df91ba87cbc1996"], ["df490dd97f8bd4259f861f43e55602ff"]],
    "public.zella_prepare_sms(uuid,uuid,text,jsonb,text)": [["8d7704f5f3400e7242fe00caede48b90", "a5e0c67e3eb9bcaa1ad88f13380860f0"], ["d4d29b8c4ae326b01873024e20180de1", "4724dbb5adca331d7074fdfdd2b59f17"]],
    "public.zella_prepare_email(uuid,uuid,text,jsonb,text)": [["4e6e89a857b1e3ce073808b3dc4cab32", "ee7dbc4c20c663f4d72c8abfaecca8de"], ["7e84a439c90b9ef1733638854c756d6f", "4e9eeb46d66f80238c3f1c20481fc066"]],
    "public.zella_claim_callbacks(integer)": [["f461b104451734eb97ab673d9dcce9e0"], ["0852ba59a692af5bcaf267f21e2655ed"]],
    "public.zella_claim_followup_calls(integer,text[])": [["d9c7b21d02cc49765aadeea1a54a2a4d"], ["7fb3dfcf27bb757119632a36cc8a5a4e"]]
  }';
  i integer; cur text;
  v_busy boolean := false;
begin
  if to_regclass('public.business_message_only') is not null then
    execute 'lock table public.business_message_only in share row exclusive mode';
    execute 'select exists (select 1 from public.business_message_only)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a business is in message only; an approver returns it to full service first'; end if;
  end if;
  if to_regclass('public.live_switch_requests') is not null then
    -- held to commit: a request being written finishes first (and is then seen here); one that starts after waits and
    -- finds the switch list gone (NOT_INSTALLED), for listed switches and full service alike (review 6182355085)
    execute 'lock table public.live_switch_requests in share row exclusive mode';
    execute 'select exists (select 1 from public.live_switch_requests where status = ''requested'' and expires_at >= now())' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a request to turn a switch on is waiting; decide or cancel it first'; end if;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_live_switches.sql', f.sig;
    end if;
  end loop;
  -- every check first, then the restores: a refusal changes nothing
  for f in select key as sig, array(select jsonb_array_elements_text(value -> 0)) as before, array(select jsonb_array_elements_text(value -> 1)) as after
             from jsonb_each(patched) loop
    cur := md5(pg_get_functiondef(f.sig::regprocedure));
    if cur = any (f.before) then continue; end if;   -- already the original
    i := array_position(f.after, cur);
    if i is null then raise exception 'ROLLBACK_DRIFT: % has changed since zella_live_switches.sql', f.sig; end if;
    -- the archived original must be the version this result was made from (a later file on top, such as #727 applied
    -- after this file, makes another pair: roll that file back first)
    select a.definition into d from public.zella_function_archive a where a.migration = 'zella_live_switches' and a.signature = f.sig;
    if d is null or md5(d) <> f.before[i] then raise exception 'ROLLBACK_DRIFT: no archived definition of % with the version this file found', f.sig; end if;
  end loop;
  for f in select key as sig, array(select jsonb_array_elements_text(value -> 1)) as after, array(select jsonb_array_elements_text(value -> 0)) as before
             from jsonb_each(patched) loop
    i := array_position(f.after, md5(pg_get_functiondef(f.sig::regprocedure)));
    if i is not null then
      execute (select a.definition from public.zella_function_archive a where a.migration = 'zella_live_switches' and a.signature = f.sig);
      -- exactly the version this result was made from (its pair), not any version the file accepts
      if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.before[i] then
        raise exception 'ROLLBACK_DRIFT: % did not come back as the version this file found; nothing changed', f.sig;
      end if;
    end if;
  end loop;
end $$;

-- dropping the trigger needs ACCESS EXCLUSIVE on platform_settings: queued behind an open reader, it would hold every
-- voice-path read behind it, so it waits at most 300 ms; if the table is busy the rollback fails, changing nothing, and
-- is run again when quiet (backend review of #730; SCL-4, AI-12)
set local lock_timeout = '300ms';
drop trigger if exists zella_live_switch_guard on public.platform_settings;
drop function if exists public.zella_live_switches(uuid);
drop function if exists public.zella_live_switch_cancel(uuid, uuid);
drop function if exists public.zella_live_switch_decide(uuid, uuid, boolean, text, text);
drop function if exists public.zella_live_switch_request_on(uuid, text, uuid, text);
drop function if exists public.zella_live_switch_off(uuid, text, uuid, text, text);
drop function if exists public.zella_live_switch_guard();
drop function if exists public.zella_live_switch_lock(text, uuid);
drop function if exists public.zella_message_only(uuid);
drop table if exists public.business_message_only;   -- empty (checked above)
drop table if exists public.live_switch_catalog;     -- the list this file wrote; no customer data
delete from public.zella_function_archive where migration = 'zella_live_switches';

commit;
