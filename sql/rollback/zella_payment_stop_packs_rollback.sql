-- Zella Voice: undo sql/zella_payment_stop_packs.sql exactly (D-210): zella_owner_pack_buy(uuid,text,text) and
-- zella_billing_maybe_reload(uuid,text) come back from zella_function_archive (the version each was when the file was
-- applied). Each must be exactly one of this file's results, paired with the archived version it came from, otherwise
-- ROLLBACK_DRIFT and nothing changes (never replace a function someone changed). No row is changed: the counts in
-- payment_stop_events stay as history. Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn
-- it on waits (ROLLBACK_REQUEST_WAITING), under the switch's own lock, so the switch never reports enforcement this part
-- no longer gives; its row is read FOR SHARE (the race found in #682). Gives up after a 2 second lock wait
-- (lock_timeout, AI-12), changing nothing. Read committed only, under the zella_schema_change lock and then the zella_billing_chain lock. Safe
-- to run twice. Verify: tests/payment_stop_packs/run.sh and tests/payment_stop_renewal/run.sh.
-- An archived text runs only when it is the paired original, whole (its stored md5 and the md5 of its definition both
-- the version it was made from), otherwise ROLLBACK_DRIFT; this file's version installed with its archived original gone
-- is ROLLBACK_ARCHIVE_MISSING, also when the archive table itself is missing. Every check runs before anything is
-- restored or deleted.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
-- the payment stop switch's own lock, as zella_live_switch_lock('payment_stop_live', null) takes it, held to the commit
select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0));
-- AI-12: the switch's row is read FOR SHARE and zella_function_archive is read below: a wait longer than 2 seconds stops
-- the rollback with "lock timeout", nothing changed (run it again). Set after the advisory locks, so waiting for another
-- schema change or billing step is unchanged (as #679's and #682's rollbacks)
set local lock_timeout = '2s';
do $$ begin
  -- the switch's row is read FOR SHARE and held to the commit (CodeAnt nitpick on #679, the same race found in #682): a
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
       -- expired while this rollback waited for them would still look unexpired (as #679's R12c rollback, c970b775)
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > clock_timestamp()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
do $$
declare s text; d text; a record;   -- a record, not the archive's row type, so a missing archive table is reported below
  -- each function: {this file's result: the version it was made from}
  made constant jsonb := '{
    "public.zella_owner_pack_buy(uuid,text,text)": {"3ed9ee1020dcf3adef6e69428e5e787f": "ce968b09b251a2192c48fefd2de0cb52",
                                                     "a76d8def5379a38527f019160ad30a3e": "d10a9c769091f776da0989ecff14ccde"},
    "public.zella_billing_maybe_reload(uuid,text)": {"be5d829ba85ff4a3d941fe8fe0670d69": "b6b17e578427352f918fb5c324c70448",
                                                      "ad37056b1203609301542ac6284b60d2": "1b77c1b99bd84f093c281504688b7977"}
  }';
begin
  if to_regclass('public.zella_function_archive') is null then
    -- no archive at all: already rolled back only when neither function is this file's result; this file's result with
    -- its archived original gone is refused, never a quiet success with the refusals still in place (CodeAnt on #691)
    for s in select jsonb_object_keys(made) loop
      if to_regprocedure(s) is not null and made -> s ? md5(pg_get_functiondef(s::regprocedure)) then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: zella_function_archive is missing, so the archived % is too; nothing was changed', s;
      end if;
      -- missing, or neither this file's result nor a version it was made from: drift, as with the archive there (CodeAnt
      -- on #891), never a quiet success
      if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
      if not exists (select 1 from jsonb_each_text(made -> s) x where x.value = md5(pg_get_functiondef(s::regprocedure))) then
        raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_packs.sql made', s;
      end if;
    end loop;
    return;
  end if;
  -- every check first, then every restore: a refusal changes nothing
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    select * into a from public.zella_function_archive where migration = 'zella_payment_stop_packs' and signature = s;
    if made -> s ? d then
      -- only the paired original, whole, is run: its stored md5 and the md5 of its definition both the version this
      -- file's result was made from
      if a.signature is null then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was changed', s;
      end if;
      if a.definition_md5 is distinct from made -> s ->> d or md5(a.definition) is distinct from made -> s ->> d then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the version it was made from, whole', s;
      end if;
    elsif not exists (select 1 from jsonb_each_text(made -> s) x where x.value = d) then
      -- neither this file's result nor an accepted version: someone changed it
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_packs.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(made) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if made -> s ? d then
      select * into a from public.zella_function_archive where migration = 'zella_payment_stop_packs' and signature = s;
      execute a.definition;
      if md5(pg_get_functiondef(s::regprocedure)) <> a.definition_md5 then raise exception 'ROLLBACK_DRIFT: the archived % did not come back exactly', s; end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_payment_stop_packs';
end $$;
commit;
