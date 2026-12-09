-- Zella Voice: undo sql/zella_payment_stop_automations.sql exactly (#169 rebuild R12d): zella_message_only
-- (sql/zella_live_switches.sql's version) and the switch controls zella_live_switch_ask_stop and
-- zella_live_switch_request_on (sql/zella_platform_approvers.sql's) come back from zella_function_archive, and
-- zella_payment_stop_state is dropped. Each must be exactly this file's version first, otherwise ROLLBACK_DRIFT and
-- nothing changes. While this file's version is installed, its archived copy must be whole (its stored md5 and the md5
-- of its definition both the version this file replaced): a changed copy is ROLLBACK_DRIFT, and a missing copy, or
-- zella_function_archive itself missing, is ROLLBACK_ARCHIVE_MISSING (backend review of #682), each changing nothing.
-- No row is changed. Safe to
-- run twice. Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676), its row read FOR SHARE and a request's expiry
-- judged by clock_timestamp(). Gives up after a 2 second lock wait (lock_timeout, AI-12), changing nothing. Read
-- committed only, under the zella_schema_change lock. Verify: tests/payment_stop_automations/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the payment stop switch's own lock, as zella_live_switch_lock('payment_stop_live', null) takes it, held to the commit:
-- a part of the stop is never rolled back while the stop is switched on, or while a request to turn it on waits, so the
-- switch can't report enforcement this part no longer gives (CodeAnt on #676)
select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0));
-- AI-12: the switch's row is read FOR SHARE and zella_function_archive is read below: a wait longer than 2 seconds stops
-- the rollback with "lock timeout", nothing changed (run it again). Set after the advisory locks, so waiting for another
-- schema change is unchanged (as sql/rollback/zella_payment_stop_calls_rollback.sql)
set local lock_timeout = '2s';
do $$ begin
  -- the switch's row is read FOR SHARE and held to the commit (CodeAnt nitpick on #679, the same race found here): a
  -- direct UPDATE that would turn it on after this check waits for the rollback to finish, rather than switch the stop
  -- on while this part is removed. Locked whatever its value: the row that is off now is the one an UPDATE would turn on
  if to_regclass('public.platform_settings') is not null then
    perform 1 from public.platform_settings where key = 'payment_stop_live' for share;
  end if;
  if to_regclass('public.platform_settings') is not null
     and exists (select 1 from public.platform_settings where key = 'payment_stop_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_SWITCH_ON: payment_stop_live is on; an owner turns it off first';
  end if;
  if to_regclass('public.live_switch_requests') is not null and exists (select 1 from public.live_switch_requests
       -- clock_timestamp(), not now(): now() is this transaction's start, before the locks above, so a request that
       -- expired while this rollback waited for them would still look unexpired (CodeAnt on #679)
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > clock_timestamp()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
do $$
declare f record; d text; a_md5 text; a_txt text;
  -- each function this file replaced: [the version it was written for (archived), this file's]
  fns constant jsonb := '[
    {"sig": "public.zella_message_only(uuid)", "from": "176ea134ef1067b01619d89c5ff4decd", "to": "273deb7f67247660b9fc309cf9191673"},
    {"sig": "public.zella_live_switch_ask_stop(uuid,text,uuid,text)", "from": "914507697240b38311ce36d79dff7266", "to": "833e1e35a010cf62a6b51903afbe8752"},
    {"sig": "public.zella_live_switch_request_on(uuid,text,uuid,text)", "from": "b824d2db878752c0b21849b62680cb49", "to": "aebda242caa1f3614205b7a34aa474ce"}]';
begin
  if to_regprocedure('public.zella_payment_stop_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_state(uuid)'))) <> 'c4312b3fd449bd6b1407155d0d26083d' then
    raise exception 'ROLLBACK_DRIFT: public.zella_payment_stop_state(uuid) is not the version sql/zella_payment_stop_automations.sql installed';
  end if;
  -- every check first, nothing changed until all pass: each function is this file's version or already the one it
  -- replaced; this file's version is put back only from its archived copy, and only when the copy's stored md5 and
  -- the md5 of its definition are both the version this file was written for (the archive pair check). A missing or
  -- changed copy refuses, so the state read is never dropped with R12d's versions left behind (CodeAnt on #682)
  -- every archive row of this migration must be one this file made (one of its three signatures): the delete below
  -- never discards an unexpected archived definition unchecked (CodeAnt Major on #682)
  -- (nested: a statement naming the table is planned only when the table exists)
  if to_regclass('public.zella_function_archive') is not null then
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_payment_stop_automations'
                  and not exists (select 1 from jsonb_array_elements(fns) x where x ->> 'sig' = a.signature)) then
      raise exception 'ROLLBACK_DRIFT: zella_function_archive holds a row of zella_payment_stop_automations this file did not archive (%); nothing was changed',
        (select string_agg(a.signature, ', ') from public.zella_function_archive a where a.migration = 'zella_payment_stop_automations'
            and not exists (select 1 from jsonb_array_elements(fns) x where x ->> 'sig' = a.signature));
    end if;
  end if;
  for f in select x ->> 'sig' sig, x ->> 'from' fr, x ->> 'to' t from jsonb_array_elements(fns) x loop
    if to_regprocedure(f.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing; nothing was changed', f.sig; end if;
    d := md5(pg_get_functiondef(f.sig::regprocedure));
    continue when d = f.fr;   -- already rolled back
    if d <> f.t then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_automations.sql installed; nothing was changed', f.sig;
    end if;
    -- a missing copy is ROLLBACK_ARCHIVE_MISSING, a changed one ROLLBACK_DRIFT (backend review of #682)
    if to_regclass('public.zella_function_archive') is null then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: public.zella_function_archive is missing, so the archived % can''t come back; nothing was changed', f.sig;
    end if;
    select definition_md5, md5(definition) into a_md5, a_txt from public.zella_function_archive
     where migration = 'zella_payment_stop_automations' and signature = f.sig;
    if not found then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was changed', f.sig;
    end if;
    if a_md5 is distinct from f.fr or a_txt is distinct from f.fr then
      raise exception 'ROLLBACK_DRIFT: the archived % is changed (stored md5 %, text md5 %); nothing was changed', f.sig, a_md5, a_txt;
    end if;
  end loop;
  for f in select x ->> 'sig' sig, x ->> 'from' fr from jsonb_array_elements(fns) x loop
    continue when md5(pg_get_functiondef(f.sig::regprocedure)) = f.fr;
    select definition into d from public.zella_function_archive
     where migration = 'zella_payment_stop_automations' and signature = f.sig;
    execute d;   -- create or replace: language, volatility and grants come back as they were
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.fr then
      raise exception 'ROLLBACK_DRIFT: % did not come back exactly; nothing was changed', f.sig;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is not null then
    delete from public.zella_function_archive where migration = 'zella_payment_stop_automations';
  end if;
end $$;
drop function if exists public.zella_payment_stop_state(uuid);
commit;
