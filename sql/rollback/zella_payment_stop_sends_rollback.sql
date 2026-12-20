-- Zella Voice: undo sql/zella_payment_stop_sends.sql exactly (D-209 (d)): zella_meta_claim_outbox,
-- zella_review_claim_posts and zella_retry_failed come back from zella_function_archive (the live versions the file
-- was written for). Each must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing changes (never
-- replace a function someone changed). While this file's version is installed, its archived copy must be whole (its
-- stored md5 and the md5 of its definition both the live version's): a changed copy is ROLLBACK_DRIFT, and a missing
-- copy, or zella_function_archive itself missing, is ROLLBACK_ARCHIVE_MISSING (backend review of #682), checked before
-- anything runs; an archive row of this migration under any other signature is ROLLBACK_DRIFT (CodeAnt on #887).
-- No row is changed: replies already cancelled or skipped with the reason payment_stopped stay as recorded. Refuses
-- while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits (ROLLBACK_REQUEST_WAITING), under the switch's own lock, so the switch never reports enforcement this part no
-- longer gives; its row is read FOR SHARE and a request's expiry judged by clock_timestamp(). Gives up after a 2 second
-- lock wait (lock_timeout, AI-12), changing nothing. Read committed only, under the zella_schema_change lock. Safe to
-- run twice.
-- Verify: tests/payment_stop_sends/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the payment stop switch's own lock, as zella_live_switch_lock('payment_stop_live', null) takes it, held to the commit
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
declare s text; d text; a_md5 text; a_txt text;
  -- each function: [the live version, this file's]
  known constant jsonb := '{
    "public.zella_meta_claim_outbox(integer)": ["bcf30b4611a6c8d6ce487d96f44c5105", "fdacfd8900136bf224b172d82ee1e97f"],
    "public.zella_review_claim_posts(integer)": ["80818e861c1ade88bfd03d448946d2bd", "cf902679ce839cffc5ea888b39aa769f"],
    "public.zella_retry_failed(uuid,text,uuid)": ["40a628f33e7d8ba50a66170625b6e7fb", "c561eae947474b14b90463d3898353ad"]
  }';
begin
  -- every check first, then every restore: a refusal changes nothing
  -- every archive row of this migration must be one this file made (one of its three signatures): the delete below
  -- never discards an unexpected archived definition unchecked (CodeAnt on #887, as the automations rollback)
  -- (nested: a statement naming the table is planned only when the table exists)
  if to_regclass('public.zella_function_archive') is not null then
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_payment_stop_sends' and not known ? a.signature) then
      raise exception 'ROLLBACK_DRIFT: zella_function_archive holds a row of zella_payment_stop_sends this file did not archive (%); nothing was changed',
        (select string_agg(a.signature, ', ') from public.zella_function_archive a where a.migration = 'zella_payment_stop_sends' and not known ? a.signature);
    end if;
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_sends.sql made', s;
    end if;
    continue when d = known -> s ->> 0;   -- already the live version
    -- this file's version: its archived copy must be there and whole (the archive pair check, backend review of #682)
    if to_regclass('public.zella_function_archive') is null then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: public.zella_function_archive is missing, so the archived % can''t come back; nothing was changed', s;
    end if;
    select definition_md5, md5(definition) into a_md5, a_txt from public.zella_function_archive
     where migration = 'zella_payment_stop_sends' and signature = s;
    if not found then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was changed', s;
    end if;
    if a_md5 is distinct from known -> s ->> 0 or a_txt is distinct from known -> s ->> 0 then
      raise exception 'ROLLBACK_DRIFT: the archived % is changed (stored md5 %, text md5 %); nothing was changed', s, a_md5, a_txt;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null then return; end if;   -- nothing of this file's installed
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_payment_stop_sends' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: the archived % is not the live version', s; end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_payment_stop_sends';
end $$;
commit;
