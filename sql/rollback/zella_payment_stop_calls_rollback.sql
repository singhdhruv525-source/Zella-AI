-- Zella Voice: undo sql/zella_payment_stop_calls.sql exactly (#169 rebuild R12c): zella_call_gate and
-- zella_assistant_for_call come back from zella_function_archive (production's sql/zella_call_limits.sql versions); each
-- must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing changes (for example after a rebuilt
-- sql/zella_money_dates.sql: roll that back first). The outcome check on assistant_deliveries is put back as
-- sql/zella_call_limits.sql left it (NOT VALID when calls were recorded as forwarded_payment or closed_payment, so call
-- history is kept). No row is changed. Safe to run twice.
-- An archived text runs only when it is the paired original, whole: its stored md5 and the md5 of its definition both
-- production's (90a0a69e for zella_call_gate; for zella_assistant_for_call 03ee44c3 when this file's ebf1f0cc is
-- installed, c53f11fc when its 86d2f66d is: the version it replaced, card 10 of 8 Dec 2026), otherwise ROLLBACK_DRIFT. This
-- file's version installed with its archived original gone: ROLLBACK_ARCHIVE_MISSING; one archived copy missing while
-- the other is there: refused as well. Only those two archived rows are run, chosen by signature; any other archived
-- row under this migration is refused (ROLLBACK_DRIFT), never run. Every check runs before anything is restored or deleted. Read committed only, under the zella_schema_change lock.
-- Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676). Gives up after a 2 second wait for
-- assistant_deliveries (lock_timeout, AI-12), changing nothing. Verify: tests/payment_stop_calls/run.sh.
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
-- AI-12: the check below is changed under ACCESS EXCLUSIVE on assistant_deliveries, which every call writes, and the
-- switch's row is read FOR SHARE: a wait longer than 2 seconds stops the rollback with "lock timeout", nothing changed
-- (run it again when calls are quiet). Set after the advisory locks, so waiting for another schema change is unchanged.
set local lock_timeout = '2s';
do $$ begin
  -- the switch's row is read FOR SHARE and held to the commit (CodeAnt nitpick on #679): a direct UPDATE that would turn
  -- it on after this check waits for the rollback to finish, rather than switch the stop on while this part is removed.
  -- Calls only read it (a share lock at most), so they are never held up by it. Locked whatever its value: the row
  -- that is off now is the one an UPDATE would turn on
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
declare a record; v_cur text; v_def text; v_md5 text; v_found boolean; v_any boolean; v_pair jsonb;
  -- [[production's md5, this file's md5 on it], ...]: production's versions (sql/zella_call_limits.sql, and for
  -- zella_assistant_for_call sql/zella_calls_at_same_time.sql's since 8 Dec 2026) are the only archived texts run
  pairs constant jsonb := jsonb_build_object(
    'public.zella_call_gate(uuid)',                    jsonb_build_array(jsonb_build_array('90a0a69e06ec14294b9eb83a4dd1da34', '91549aa5a536820f8bc3cd4e1090551a')),
    'public.zella_assistant_for_call(text,text,text)', jsonb_build_array(jsonb_build_array('03ee44c36607ca56782820a30bffee82', 'ebf1f0cc50ded706b12581b05fb966cd'),
                                                                         jsonb_build_array('c53f11fc73208b85bde7d9bc35ae0b87', '86d2f66d46f0626718765e594c87ff5c')));
  -- per function, the pair that applies: the one whose version is installed (this file's, or production's when already
  -- rolled back), else the one of the archived original, else the first; so this file's version is only ever given
  -- back the original it replaced (86d2f66d with c53f11fc, never 03ee44c3)
  mine jsonb := '{}'; orig jsonb := '{}';
begin
  v_any := to_regclass('public.zella_function_archive') is not null
           and exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_calls');
  for a in select key as sig, value as prs from jsonb_each(pairs) loop
    v_cur := case when to_regprocedure(a.sig) is null then null else md5(pg_get_functiondef(to_regprocedure(a.sig))) end;
    v_pair := null;
    select p into v_pair from jsonb_array_elements(a.prs) p where v_cur in (p ->> 0, p ->> 1) limit 1;
    if v_pair is null and v_any then
      select p into v_pair from jsonb_array_elements(a.prs) p join public.zella_function_archive f
          on f.migration = 'zella_payment_stop_calls' and f.signature = a.sig and f.definition_md5 = p ->> 0 limit 1;
    end if;
    v_pair := coalesce(v_pair, a.prs -> 0);
    mine := mine || jsonb_build_object(a.sig, v_pair ->> 1); orig := orig || jsonb_build_object(a.sig, v_pair ->> 0);
  end loop;
  -- every check before anything is restored or deleted, so a refusal never leaves a mixed installation (CodeAnt on #679)
  for a in select key as sig from jsonb_each(mine) loop
    v_cur := case when to_regprocedure(a.sig) is null then null else md5(pg_get_functiondef(to_regprocedure(a.sig))) end;
    v_found := false;
    if v_any then
      select true, f.definition, f.definition_md5 into v_found, v_def, v_md5 from public.zella_function_archive f
       where f.migration = 'zella_payment_stop_calls' and f.signature = a.sig;
      v_found := coalesce(v_found, false);
    end if;
    if not v_found then
      -- nothing archived at all and production's version installed: already rolled back
      if not v_any and v_cur is not distinct from orig ->> a.sig then continue; end if;
      -- this file's version installed and its archived original gone (the pattern CodeAnt found on #682)
      if v_cur is not distinct from mine ->> a.sig then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was changed', a.sig;
      end if;
      raise exception 'ROLLBACK_DRIFT: the archived % is missing and it is not the version sql/zella_payment_stop_calls.sql installed; nothing was changed', a.sig;
    end if;
    if v_cur is distinct from mine ->> a.sig then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_calls.sql installed', a.sig;
    end if;
    -- only the paired original, whole, is run: its stored md5 and the md5 of its definition both production's
    if v_md5 is distinct from orig ->> a.sig or md5(v_def) is distinct from orig ->> a.sig then
      raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version, whole; nothing was changed', a.sig;
    end if;
  end loop;
  -- only the two archived rows checked above are ever run: any other row archived under this migration is refused
  -- before anything is restored or deleted, never executed (CodeAnt on #679: a stray row could run any SQL)
  if v_any and exists (select 1 from public.zella_function_archive f
                        where f.migration = 'zella_payment_stop_calls' and not mine ? f.signature) then
    raise exception 'ROLLBACK_DRIFT: zella_function_archive holds a row for zella_payment_stop_calls that is not one of its two functions; nothing was changed';
  end if;
  if not v_any then return; end if;
  for a in select key as sig from jsonb_each(mine) loop
    -- by signature, and only the text whose stored md5 and own md5 are both production's (checked above, again here)
    select f.definition into v_def from public.zella_function_archive f
     where f.migration = 'zella_payment_stop_calls' and f.signature = a.sig
       and f.definition_md5 = orig ->> a.sig and md5(f.definition) = orig ->> a.sig;
    if v_def is null then
      raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version, whole; nothing was changed', a.sig;
    end if;
    execute v_def;
    if md5(pg_get_functiondef(to_regprocedure(a.sig))) <> orig ->> a.sig then
      raise exception 'ROLLBACK_DRIFT: the restored % is not production''s version', a.sig;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_payment_stop_calls';
  -- added NOT VALID (no scan), then validated only when no call was recorded with an outcome this file added (else it
  -- stays NOT VALID, so call history is kept); in this one transaction the scan runs under the lock the drop took
  alter table public.assistant_deliveries drop constraint if exists assistant_deliveries_outcome_check;
  alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check
    check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage', 'over_call_limit')) not valid;
  if not exists (select 1 from public.assistant_deliveries where outcome in ('forwarded_payment', 'closed_payment')) then
    alter table public.assistant_deliveries validate constraint assistant_deliveries_outcome_check;
  end if;
end $$;
commit;
