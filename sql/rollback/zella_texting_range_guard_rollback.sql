-- Undoes sql/zella_texting_range_guard.sql exactly: restores zella_log_outbound_sms to sql/zella_texting_sender.sql's
-- version, or #727's on it when #727 came first (owner decision D-258; exact pairs; from zella_function_archive), and
-- zella_text_item_finish to the sender's version with its service role grant (the work envelope, owner ruling on #736), drops the four functions and sms_range_counters (counts only). sms_range_holds
-- is dropped when empty; when it holds records (pauses and who lifted them) it is kept with them, out of use. Texts
-- held by a pause go back to normal sending on their next claim. Refuses (ROLLBACK_DRIFT) if any function isn't exactly
-- that file's version, or if zella_log_outbound_sms is still this file's version and the archived original is missing
-- (nothing is changed then). Open sms_range_paused alerts are resolved with a note that the guard was rolled back (the
-- holds stay as they are; no lift is recorded). Run sql/rollback/zella_texting_inbound_rollback.sql first if it was
-- applied after. Safe to run twice.
-- BEFORE running it: re-import the previous n8n Follow-up Texts and SMS Sender workflows (the ones that don't put
-- claim_token in p_meta; NN-10, PRV-7). The log this puts back is the sender's archived version, exactly (md5 checked),
-- and it stores p_meta whole, so a worker still sending claim_token would have the token stored in
-- sms_messages.metadata. It can't strip the token itself: it would then not be the archived version (DB-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"), as the texting sender does:
-- read committed, then the project's schema change lock, before the version check; every lock after it waits at most
-- 5 seconds, so a busy table makes the rollback fail, changing nothing, to be run again when quiet (reviews of #736)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '5s';
do $$
declare f record; p regprocedure; a record; v_mine boolean; v_found text;
begin
  for f in select * from (values
      ('public.zella_sms_range(text)', '460b52e9a7ce4ae7b2713070bd14b670'),
      ('public.zella_sms_range_check(text)', '836cffc686f48b515ef904ac0a8b1418'),
      ('public.zella_admin_sms_range_holds(text,integer,integer)', '32a14aa53ca62162d9e82c290450cc46'),
      ('public.zella_admin_lift_sms_range_hold(uuid,text)', '4a72734f601d7d28790a6b264bf8e9d1')) v(sig, mine) loop
    p := to_regprocedure(f.sig);
    if p is not null and md5(pg_get_functiondef(p)) <> f.mine then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  p := to_regprocedure('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)');
  -- e33b6272: production's own since the 9 Dec 2026 deploy (none of the texting files applied), the state a repeat
  -- run meets once the sender is rolled back too (cd8574c3 was production's before)
  if p is not null and md5(pg_get_functiondef(p)) not in ('2c1420a632b7aa6dfbfcf8377bb789fb', 'd4822732a8572cb7b921278f3398c90f', 'cd8574c3645cfd3137b0641806a3ae2c',
                                                          '4e198fda7b1958308d41b112b535013d', 'e0da1b39d78d6334df92c52c1cdb7467',
                                                          'e33b6272cc3ec06e59685e3ac84c7ae6') then
    raise exception 'ROLLBACK_DRIFT: public.zella_log_outbound_sms has changed since this migration';
  end if;
  -- the work envelope (owner ruling on #736): zella_text_item_finish is this file's 540b2de1 or the sender's 0b4ae294;
  -- this file's needs the archived sender's version (exact pair, md5 checked) before anything changes
  p := to_regprocedure('public.zella_text_item_finish(uuid,jsonb,boolean,text)');
  if p is not null and md5(pg_get_functiondef(p)) not in ('540b2de14627f7695588a478ce825bee', '0b4ae2948a8595d31741dc8d467c844e') then
    raise exception 'ROLLBACK_DRIFT: public.zella_text_item_finish has changed since this migration';
  end if;
  if p is not null and md5(pg_get_functiondef(p)) = '540b2de14627f7695588a478ce825bee'
     and (to_regclass('public.zella_function_archive') is null
          or not exists (select 1 from public.zella_function_archive where migration = 'zella_texting_range_guard'
                           and signature = 'public.zella_text_item_finish(uuid,jsonb,boolean,text)'
                           and definition_md5 = '0b4ae2948a8595d31741dc8d467c844e' and md5(definition) = definition_md5)) then
    raise exception 'ROLLBACK_DRIFT: the archived zella_text_item_finish is missing; nothing changed';
  end if;
  p := to_regprocedure('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)');
  -- still this file's version: the archived original must be there before anything changes, as an exact pair (owner
  -- decision D-258): 2c1420a6 was made from the sender's d4822732, 4e198fda from #727's e0da1b39
  v_mine := p is not null and md5(pg_get_functiondef(p)) in ('2c1420a632b7aa6dfbfcf8377bb789fb', '4e198fda7b1958308d41b112b535013d');
  v_found := case when v_mine and md5(pg_get_functiondef(p)) = '4e198fda7b1958308d41b112b535013d' then 'e0da1b39d78d6334df92c52c1cdb7467' else 'd4822732a8572cb7b921278f3398c90f' end;
  if v_mine and to_regclass('public.zella_function_archive') is null then
    raise exception 'ROLLBACK_DRIFT: zella_function_archive is missing, so zella_log_outbound_sms can''t be restored; nothing changed';
  end if;
  if v_mine then
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_texting_range_guard'
                     and signature = 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'
                     and definition_md5 = v_found and md5(definition) = definition_md5) then
      -- this file's result on #727's (4e198fda) with the sender's version archived: #727 was applied on top of this file
      -- (the other order; #727's guard now refuses this file's version, so only a hand-made state), so #727 goes first
      if md5(pg_get_functiondef(p)) = '4e198fda7b1958308d41b112b535013d'
         and exists (select 1 from public.zella_function_archive where migration = 'zella_texting_range_guard'
                       and signature = 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)' and definition_md5 = 'd4822732a8572cb7b921278f3398c90f') then
        raise exception 'ROLLBACK_DRIFT: roll back sql/zella_sms_stop_line.sql first (it sits on top of this file); nothing changed';
      end if;
      raise exception 'ROLLBACK_DRIFT: the archived zella_log_outbound_sms is missing; nothing changed';
    end if;
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    for a in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_texting_range_guard' loop
      execute a.definition;
      if md5(pg_get_functiondef(to_regprocedure(a.signature))) <> a.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: % did not come back exactly', a.signature;
      end if;
    end loop;
    delete from public.zella_function_archive where migration = 'zella_texting_range_guard';
  end if;
  -- the sender's grant comes back with its version (this file revoked it from the service role)
  if to_regprocedure('public.zella_text_item_finish(uuid,jsonb,boolean,text)') is not null then
    grant execute on function public.zella_text_item_finish(uuid, jsonb, boolean, text) to service_role;
  end if;
  drop function if exists public.zella_admin_lift_sms_range_hold(uuid, text);
  drop function if exists public.zella_admin_sms_range_holds(text, integer, integer);
  drop function if exists public.zella_sms_range_check(text);
  drop function if exists public.zella_sms_range(text);
  drop table if exists public.sms_range_counters;
  -- locked first, so no hold committed meanwhile is lost; checked in its own step, so a repeat after the drop runs
  if to_regclass('public.sms_range_holds') is not null then
    lock table public.sms_range_holds in access exclusive mode;
    -- texts to a held range are no longer held: its open alert would say otherwise
    if to_regprocedure('public.zella_resolve_platform_alerts(text,uuid,text,text)') is not null then
      for a in select distinct range_prefix from public.sms_range_holds where status = 'held' loop
        perform public.zella_resolve_platform_alerts('sms_range_paused', null, a.range_prefix,
          'Rolled back: the texting range guard was removed, so texts to this range are no longer held. The pause record is kept.');
      end loop;
    end if;
    if not exists (select 1 from public.sms_range_holds) then
      drop table public.sms_range_holds;
    end if;
  end if;
end $$;
commit;
