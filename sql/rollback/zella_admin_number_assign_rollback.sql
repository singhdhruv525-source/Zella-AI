-- Zella Voice: undo sql/zella_admin_number_assign.sql exactly (#169 rebuild R4): drops the triggers
-- zella_number_move_guard and zella_number_capacity_lock (business_phone_numbers) and zella_number_release_order_lock
-- (number_orders), and the functions zella_admin_number_assign, zella_number_move_guard_trg,
-- zella_number_capacity_lock_trg and zella_number_release_order_lock_trg. Every number and audit row is kept. Deploy the previous
-- owner-provision-business first (this file's number_assign would answer that it needs the update). A function that
-- isn't this file's version, or a trigger whose definition (function, timing, events) or enabled state isn't the one
-- it made, stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under
-- the zella_schema_change lock. Verify: tests/admin_number_assign/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text)": "4a287ef28b95ca174d76eb210c353547",
    "public.zella_number_move_guard_trg()": "016602efff006100429ab9107e01f585",
    "public.zella_number_capacity_lock_trg()": "d5267540c849e1f78d448016242c401a",
    "public.zella_number_release_order_lock_trg()": "9a3247ba841e713182be6c712e28e06a"
  }';
  trg constant jsonb := '{
    "zella_number_capacity_lock": "10ea7c91daaf52137b2b6c57cbcf002d",
    "zella_number_move_guard": "fb0702135a9a07164b34076bc667c8e9"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_admin_number_assign.sql installed', s;
    end if;
  end loop;
  -- each trigger exactly as the file made it (md5 of pg_get_triggerdef: its function, timing, events, columns and
  -- level) and enabled as made; any other is refused, never dropped
  for s in select jsonb_object_keys(trg) loop
    if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = s
                 and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> trg ->> s)) then
      raise exception 'ROLLBACK_DRIFT: the % trigger is not the one sql/zella_admin_number_assign.sql installed', s;
    end if;
  end loop;
  if exists (select 1 from pg_trigger where tgrelid = 'public.number_orders'::regclass and tgname = 'zella_number_release_order_lock'
               and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> 'c67fd18adab27814dbece50b29035d31')) then
    raise exception 'ROLLBACK_DRIFT: the zella_number_release_order_lock trigger is not the one sql/zella_admin_number_assign.sql installed';
  end if;
end $$;
-- the drops wait at most 2 seconds for their lock on business_phone_numbers, which zella_business_for_number reads to
-- route every inbound call (AI-12, as the file): a lock timeout stops the rollback and nothing changes
set local lock_timeout = '2s';
drop trigger if exists zella_number_move_guard on public.business_phone_numbers;
drop trigger if exists zella_number_capacity_lock on public.business_phone_numbers;
drop function if exists public.zella_admin_number_assign(uuid, uuid, text, text, text, uuid, text, text, text);
drop function if exists public.zella_number_move_guard_trg();
drop function if exists public.zella_number_capacity_lock_trg();
drop trigger if exists zella_number_release_order_lock on public.number_orders;
drop function if exists public.zella_number_release_order_lock_trg();
commit;
