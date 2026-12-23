-- Zella Voice: undo sql/zella_payment_stop_writes.sql exactly (#169 rebuild R12b): drops the trigger
-- zella_payment_stop_guard from every table that has it, the function zella_payment_stop_guard, the rows that file added
-- to the list payment_stop_tables and the list itself when that file made it and it is then empty (its ownership
-- markers; #727's list and row stay, owner decision D-258; a row it added whose values changed since stops it,
-- ROLLBACK_DRIFT, nothing changed), and puts zella_invite_email_gate back from the archive (refusing when the archived one is missing). No business row is changed; payment_stop_events (R12a) is kept. A function that isn't this
-- file's version stops it (ROLLBACK_DRIFT) and nothing changes. Refuses while payment_stop_live is on
-- (ROLLBACK_SWITCH_ON) or a request to turn it on waits (ROLLBACK_REQUEST_WAITING): an owner turns it off first. Safe to
-- run twice. Read committed only, under the zella_schema_change lock and then the switch's own lock. Roll it back before sql/rollback/zella_payment_stop_rollback.sql (R12a), which refuses while
-- the guard still asks its check. Verify: tests/payment_stop_writes/run.sh.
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
-- every table lock below waits at most 5 seconds (backend review of #735; SCL-4, REL-3): dropping the guard triggers locks 89
-- tables, calls and appointments among them, on the voice path; when one is busy the rollback fails, changing nothing, and
-- is run again when quiet, rather than queueing every write behind it
set local lock_timeout = '5s';
do $$ begin
  if to_regclass('public.platform_settings') is not null
     and exists (select 1 from public.platform_settings where key = 'payment_stop_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_SWITCH_ON: payment_stop_live is on; an owner turns it off first';
  end if;
  if to_regclass('public.live_switch_requests') is not null and exists (select 1 from public.live_switch_requests
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > now()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
do $$
declare r record; v_made_list boolean := false; v_empty boolean; v_no_other_owner boolean := true; v_changed text;
  v_marked integer; v_deleted integer;
begin
  -- a row this file added whose values changed since (a later decision): refused, nothing changed, rather than deleted
  -- (DB-4; CodeAnt on #735). Its record holds the values this file wrote. The list is locked against writes first (held
  -- to the commit, waiting at most the 5 second lock timeout), so no change can land between this check and the delete
  if to_regclass('public.zella_function_archive') is not null and to_regclass('public.payment_stop_tables') is not null then
    execute 'lock table public.payment_stop_tables in exclusive mode';
    execute $q$select string_agg(l.table_name, ', ' order by l.table_name) from public.payment_stop_tables l
                 join public.zella_function_archive a on a.migration = 'zella_payment_stop_writes' and a.signature = 'created: payment_stop_tables row ' || l.table_name
                where a.definition_md5 is distinct from md5(format('created by this migration: guarded %s, %s', l.guarded, l.why))$q$ into v_changed;
    if v_changed is not null then
      raise exception 'ROLLBACK_DRIFT: payment_stop_tables rows this file added have changed since (%); nothing changed', v_changed;
    end if;
  end if;
  if to_regprocedure('public.zella_payment_stop_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_guard()'))) <> '33e468cdca4f107ce88ec5d4a61a73f7' then
    raise exception 'ROLLBACK_DRIFT: public.zella_payment_stop_guard() is not the version sql/zella_payment_stop_writes.sql installed';
  end if;
  if to_regprocedure('public.zella_owner_set_fallback_number(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_owner_set_fallback_number(uuid,text)'))) <> '43c46bce82c5fe24ff3e3ede5572114b' then
    raise exception 'ROLLBACK_DRIFT: public.zella_owner_set_fallback_number(uuid,text) is not the version sql/zella_payment_stop_writes.sql installed';
  end if;
  -- the invitation email gate: this file's version (put back from the archive below) or already the earlier one
  if to_regprocedure('public.zella_invite_email_gate(uuid,uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'))) not in ('7bb7a7f7e9a2262a75e0f43209b30f37', 'c39bee09345cefbc0b32271ac6d6720a') then
    raise exception 'ROLLBACK_DRIFT: public.zella_invite_email_gate(uuid,uuid) is not the version sql/zella_payment_stop_writes.sql made';
  end if;
  if to_regprocedure('public.zella_invite_email_gate(uuid,uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'))) = 'c39bee09345cefbc0b32271ac6d6720a'
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_writes'
                      and signature = 'public.zella_invite_email_gate(uuid,uuid)' and definition_md5 = '7bb7a7f7e9a2262a75e0f43209b30f37') then
    raise exception 'ROLLBACK_DRIFT: the archived zella_invite_email_gate is missing';
  end if;
  if to_regprocedure('public.zella_invite_email_gate(uuid,uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'))) = 'c39bee09345cefbc0b32271ac6d6720a' then
    execute (select definition from public.zella_function_archive where migration = 'zella_payment_stop_writes' and signature = 'public.zella_invite_email_gate(uuid,uuid)');
    if md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'))) <> '7bb7a7f7e9a2262a75e0f43209b30f37' then
      raise exception 'ROLLBACK_DRIFT: the archived zella_invite_email_gate did not come back exactly';
    end if;
  end if;
  -- owner decision D-258: only the rows that file added (its ownership markers) leave the list; a row another file made
  -- (#727's) stays, and the list itself is dropped below only when that file made it and it is then empty (DB-4, NN-10)
  if to_regclass('public.zella_function_archive') is not null then
    v_made_list := exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_writes' and signature = 'created: table payment_stop_tables');
    if to_regclass('public.payment_stop_tables') is not null then
      -- each row only while it still holds the values this file wrote; any other count: refused, nothing changed
      execute $q$select count(*) from public.payment_stop_tables l join public.zella_function_archive a
                  on a.migration = 'zella_payment_stop_writes' and a.signature = 'created: payment_stop_tables row ' || l.table_name$q$ into v_marked;
      execute $q$delete from public.payment_stop_tables l using public.zella_function_archive a
                  where a.migration = 'zella_payment_stop_writes' and a.signature = 'created: payment_stop_tables row ' || l.table_name
                    and a.definition_md5 = md5(format('created by this migration: guarded %s, %s', l.guarded, l.why))$q$;
      get diagnostics v_deleted = row_count;
      if v_deleted <> v_marked then
        raise exception 'ROLLBACK_DRIFT: % of the % payment_stop_tables rows this file added have changed; nothing changed', v_marked - v_deleted, v_marked;
      end if;
    end if;
    -- the list's own marker is kept until the list is dropped or handed on (below)
    delete from public.zella_function_archive where migration = 'zella_payment_stop_writes' and signature <> 'created: table payment_stop_tables';
  end if;
  -- every table that has the trigger, listed or not (never one left calling a dropped function)
  for r in select t.tgrelid::regclass as rel from pg_trigger t where t.tgname = 'zella_payment_stop_guard' and not t.tgisinternal loop
    execute format('drop trigger zella_payment_stop_guard on %s', r.rel);
  end loop;
  -- the list this file made: dropped when empty; when another file's rows are still in it (rolled back out of order,
  -- #727 applied after this file), ownership goes to the file that owns those rows, so its rollback drops the list once
  -- empty and no empty list is left behind (backend and tenant reviews of #735). With no other owner, the marker stays
  if v_made_list then
    if to_regclass('public.payment_stop_tables') is not null then
      execute 'select not exists (select 1 from public.payment_stop_tables)' into v_empty;
      if v_empty then
        execute 'drop table public.payment_stop_tables';
      else
        execute $q$insert into public.zella_function_archive (migration, signature, definition, definition_md5)
                   select distinct a.migration, 'created: table payment_stop_tables', 'created by this migration', md5('created')
                     from public.zella_function_archive a join public.payment_stop_tables l on a.signature = 'created: payment_stop_tables row ' || l.table_name
                    where a.migration <> 'zella_payment_stop_writes'
                   on conflict (migration, signature) do nothing$q$;
        v_no_other_owner := not exists (select 1 from public.zella_function_archive where migration <> 'zella_payment_stop_writes' and signature = 'created: table payment_stop_tables');
      end if;
    end if;
    if to_regclass('public.payment_stop_tables') is null or not v_no_other_owner then
      delete from public.zella_function_archive where migration = 'zella_payment_stop_writes' and signature = 'created: table payment_stop_tables';
    end if;
  end if;
end $$;
drop function if exists public.zella_payment_stop_guard();
drop function if exists public.zella_owner_set_fallback_number(uuid, text);
commit;
