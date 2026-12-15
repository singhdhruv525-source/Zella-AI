-- Undoes sql/zella_recording_per_plan.sql exactly: the trigger and the eleven new functions go, and the six replaced
-- functions come back from zella_function_archive. A replaced function changed after that file is not overwritten
-- (ROLLBACK_DRIFT, nothing undone). No business data is touched: transcripts already replaced by the "Not kept" line stay
-- as they are (nothing was kept to bring back). The Spanish wording setting (recording_disclosure_text_es) goes only
-- when that file added it (its note in the archive) and it is still empty; wording counsel approved and the owner saved
-- is never deleted: it stays, unread by anything that remains, and is used again if the file is applied again (its
-- before and after values are also in audit_logs). The table of callers' requests not to be recorded
-- (call_recording_optouts) goes only while it is empty: a request is never deleted (DB-4); kept, nothing reads it.
-- The Vapi deletion queue's check on reasons (provider_deletions_reason_check) comes back exactly unless a queued
-- deletion uses one of the two reasons that file added (caller_opt_out, opening_not_finished): then it is kept, as the
-- deletion is never dropped (DB-4), and the worker still sends it.
-- Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
-- each function that file replaced (its fixed list, not only the rows the archive holds), before anything is
-- restored or dropped (CodeAnt 4921774385, 4922103340, 4922103760): the version before that file is already rolled
-- back; that file's version needs its archived original (ROLLBACK_ARCHIVE_MISSING); anything else, dropped included, is
-- a change made since and is never overwritten (ROLLBACK_DRIFT), archive or not
do $$
declare f record; v_live text; v_row boolean;
begin
  for f in select * from (values
      ('public.zella_recording_effective(uuid)', array['104511e50db0dc4c549ce555d2578b74'], array['58b136f8baa392fd5a55ec05799a18c5']),
      ('public.zella_call_greeting(uuid,text)', array['8d458c39b5d6f69f5d51f1891a56cc8d'], array['a399adfa1e2d372fa90c24fc6f05abe5']),
      ('public.zella_assistant_config(uuid)', array['36ba71051bc6382c08e782d0a9754e20', 'c7a61f718834af4aa822f26e294d1f14'], array['8855b416528f1a50618d982fb5ac77cf']),
      ('public.zella_recording_legal_set(uuid,boolean,text,text)', array['675ef5b4b57a97652cdf55f2984fb2cb'], array['094b114e5a1eb19fc3e6c8e78b28b9e5']),
      ('public.zella_recording_setting_guard()', array['6d3ebb3ae696080e27205a1f6d326e77'], array['3afcbcb428b092af5bb5aab69bda972d']),
      ('public.zella_recording_policies(uuid)', array['24008889cb73a40039aff433a86b53b8'], array['50ae7f5ab6a9ef4e3e2f7d388c0903bb'])) v(sig, was, want) loop
    v_live := case when to_regprocedure(f.sig) is not null then md5(pg_get_functiondef(to_regprocedure(f.sig))) end;
    if v_live = any (f.was) then continue; end if;
    if v_live = any (f.want) then
      v_row := false;
      if to_regclass('public.zella_function_archive') is not null then
        v_row := exists (select 1 from public.zella_function_archive where migration = 'zella_recording_per_plan' and signature = f.sig);
      end if;
      if not v_row then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was undone', f.sig; end if;
      continue;
    end if;
    raise exception 'ROLLBACK_DRIFT: % changed after zella_recording_per_plan; nothing was undone', f.sig;
  end loop;
end $$;
do $$
declare a record; v_now text;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  -- the functions (the archive's note about the setting is not a function and is never executed)
  for a in select * from public.zella_function_archive where migration = 'zella_recording_per_plan' and signature like 'public.%(%)' loop
    -- the archived text is exactly what was archived, or it is never executed (CodeAnt 4921390861)
    if md5(a.definition) is distinct from a.definition_md5 then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % was changed; nothing was undone', a.signature;
    end if;
    v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
    -- a function dropped since (v_now null) is drift too: never recreated by the loop below
    if v_now is distinct from a.definition_md5 and (v_now is null or v_now not in ('58b136f8baa392fd5a55ec05799a18c5', 'a399adfa1e2d372fa90c24fc6f05abe5',
                                                                 '8855b416528f1a50618d982fb5ac77cf', '094b114e5a1eb19fc3e6c8e78b28b9e5',
                                                                 '3afcbcb428b092af5bb5aab69bda972d', '50ae7f5ab6a9ef4e3e2f7d388c0903bb')) then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_recording_per_plan; nothing was undone', a.signature;
    end if;
  end loop;
  drop trigger if exists zella_calls_recording_plan on public.calls;
  for a in select * from public.zella_function_archive where migration = 'zella_recording_per_plan' and signature like 'public.%(%)' loop
    execute a.definition;
  end loop;
  -- the Spanish wording setting: removed only when this file added it and it is still empty
  if exists (select 1 from public.zella_function_archive where migration = 'zella_recording_per_plan'
                and signature = 'platform_settings:recording_disclosure_text_es') then
    perform set_config('zella.recording_legal', 'on', true);
    delete from public.platform_settings where key = 'recording_disclosure_text_es' and btrim(coalesce(value #>> '{}', '')) = '';
    perform set_config('zella.recording_legal', '', true);
  end if;
  delete from public.zella_function_archive where migration = 'zella_recording_per_plan';
end $$;
drop trigger if exists zella_calls_recording_plan on public.calls;
drop function if exists public.zella_recording_status(uuid, uuid);
drop function if exists public.zella_business_recording_status(uuid);
drop function if exists public.zella_recording_status_body(uuid, boolean);
drop function if exists public.zella_recording_calls_trg();
drop function if exists public.zella_call_recording_optout(text, uuid);
drop function if exists public.zella_recording_optout_neutralize(uuid);
drop trigger if exists zella_recording_provider_deletion_guard on public.business_recording_policies;
drop function if exists public.zella_recording_provider_deletion_guard();
do $$ begin
  if to_regclass('public.call_recording_optouts') is not null then
    -- locked before counting and held to commit: a request being saved makes this wait, then it is counted and kept, so
    -- none can land between the check and the drop (CodeAnt on #826)
    lock table public.call_recording_optouts in access exclusive mode;
    if exists (select 1 from public.call_recording_optouts) then
      raise notice 'KEPT call_recording_optouts: callers'' requests not to be recorded are never deleted by a rollback (DB-4); nothing reads them now';
    else
      drop table public.call_recording_optouts;
    end if;
  end if;
end $$;
do $$ begin
  if to_regprocedure('public.zella_recording_effective(uuid)') is not null
     and (position('zella_recording_in_plan' in pg_get_functiondef('public.zella_recording_effective(uuid)'::regprocedure)) > 0
          or position('zella_recording_disclosure_gaps' in pg_get_functiondef('public.zella_recording_effective(uuid)'::regprocedure)) > 0) then
    raise exception 'ROLLBACK_DRIFT: zella_recording_effective still uses zella_recording_in_plan or zella_recording_disclosure_gaps';
  end if;
  if to_regprocedure('public.zella_recording_legal_set(uuid,boolean,text,text)') is not null
     and position('null::text, p_reason' in pg_get_functiondef('public.zella_recording_legal_set(uuid,boolean,text,text)'::regprocedure)) > 0 then
    raise exception 'ROLLBACK_DRIFT: the four argument zella_recording_legal_set still calls the five argument one';
  end if;
end $$;
-- the deletion reasons: exactly production's again, unless a deletion uses one of this file's two (kept, DB-4)
do $$ begin
  if to_regclass('public.provider_deletions') is not null
     and (select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = 'public.provider_deletions'::regclass and c.conname = 'provider_deletions_reason_check')
         = $c$CHECK ((reason = ANY (ARRAY['retention'::text, 'customer_erasure'::text, 'business_deletion'::text, 'caller_opt_out'::text, 'opening_not_finished'::text])))$c$ then
    -- no deletion with these reasons can be queued between the count and the change
    lock table public.provider_deletions in share row exclusive mode;
    if exists (select 1 from public.provider_deletions where reason in ('caller_opt_out', 'opening_not_finished')) then
      raise notice 'KEPT provider_deletions_reason_check: queued Vapi deletions use caller_opt_out or opening_not_finished; they are never dropped (DB-4)';
    else
      alter table public.provider_deletions drop constraint provider_deletions_reason_check;
      alter table public.provider_deletions add constraint provider_deletions_reason_check
        check (reason in ('retention', 'customer_erasure', 'business_deletion'));
    end if;
  end if;
end $$;
drop function if exists public.zella_language_switch_prompt(uuid);
drop function if exists public.zella_opening_seconds(uuid);
drop function if exists public.zella_call_opening(uuid, text);
drop function if exists public.zella_recording_in_plan(uuid);
drop function if exists public.zella_recording_disclosure_gaps(uuid);
drop function if exists public.zella_recording_legal_set(uuid, boolean, text, text, text);
commit;
