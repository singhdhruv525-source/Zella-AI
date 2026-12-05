-- Zella Voice: undo sql/zella_admin_number_assign.sql exactly (#169 rebuild R4): drops the triggers
-- zella_number_move_guard and zella_number_capacity_lock and the functions zella_admin_number_assign,
-- zella_number_move_guard_trg and zella_number_capacity_lock_trg. Every number and audit row is kept. Deploy the previous
-- owner-provision-business first (this file's number_assign would answer that it needs the update). A function that
-- isn't this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under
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
    "public.zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text)": "8e47a04a360e7e42fa9a9d32b6093966",
    "public.zella_number_move_guard_trg()": "5032651f2f7c80bbdad8987d59cacc36",
    "public.zella_number_capacity_lock_trg()": "d5267540c849e1f78d448016242c401a"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_admin_number_assign.sql installed', s;
    end if;
  end loop;
end $$;
drop trigger if exists zella_number_move_guard on public.business_phone_numbers;
drop trigger if exists zella_number_capacity_lock on public.business_phone_numbers;
drop function if exists public.zella_admin_number_assign(uuid, uuid, text, text, text, uuid, text);
drop function if exists public.zella_number_move_guard_trg();
drop function if exists public.zella_number_capacity_lock_trg();
commit;
