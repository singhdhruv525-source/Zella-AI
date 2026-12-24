-- Zella Voice: an offered time is never before the time asked from (NN-8). Found by tests/calls in the audit's full run, 24 Dec 2026.
-- WHY: zella_available_slots rounds "from" up to the next half hour by its minutes only. During the first minute of every half hour (10:30:00
--   to 10:30:59) the minutes are already a whole step, so the first time offered was 10:30:00, up to a minute BEFORE "from". The receptionist
--   asks from "now plus the business's minimum notice", so for one minute in thirty it offered a time that booking then refused ("outside when
--   this business takes bookings"), and with no notice a time already past. The no show, reschedule link and social booking read the same list.
-- WHAT: the round up counts the seconds too. A "from" on a whole minute gives exactly the times it gave before. Nothing else changes:
--   hours, closures, buffers, staff, tables, the limit, the order and who may call it are as they were.
-- VERSION GUARD (DB-3): production's version of the function (its original in zella_function_archive) or this file's; otherwise
--   VERSION_MISMATCH and nothing changes. No table, row or permission changes. Safe to run twice (DB-2).
-- NEEDS: nothing that isn't applied.
-- TESTS: tests/slot_seconds/run.sh. Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_slot_seconds_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare sig constant text := 'public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)'; v text; d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(sig) is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  d := pg_get_functiondef(to_regprocedure(sig)); v := md5(d);
  if v = '49c6a1e66052b9c5fb500fb652d2602b' then
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_slot_seconds' and signature = sig and definition_md5 = '54aa3481f964a58a50013767778bb2c7') then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', sig;
    end if;
    return;   -- applied already
  end if;
  if v <> '54aa3481f964a58a50013767778bb2c7' then raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', sig, v; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_slot_seconds', sig, d, v);
  execute replace(d, $old$ceil(extract(minute from greatest(p_from, now())) / (extract(epoch from v_step) / 60))$old$,
    $new$ceil(extract(epoch from greatest(p_from, now()) - date_trunc('hour', greatest(p_from, now()))) / extract(epoch from v_step))$new$);
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> '49c6a1e66052b9c5fb500fb652d2602b' then raise exception 'VERSION_MISMATCH: the edit of % gave another version', sig; end if;
end $do$;
commit;
