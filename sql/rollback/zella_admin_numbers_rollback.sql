-- Undoes sql/zella_admin_numbers.sql: drops the triggers zella_number_move_guard and zella_number_capacity_lock and the
-- functions zella_admin_number_assign, zella_admin_business_limits, zella_number_move_guard and
-- zella_number_capacity_lock, only if each is exactly that file's version (otherwise ROLLBACK_DRIFT and nothing changes).
-- Every number and audit row is kept (DB-4). Safe to run twice. After it, a number can again be moved by a plain write
-- (audit risk #1 returns), and the edge action number_assign answers NOT_INSTALLED rather than writing the table, so
-- roll the edge function back with it.
begin;
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_business_limits(uuid)": "8b574d059b9d843e65e05bb8626b6462",
    "public.zella_admin_number_assign(uuid,text,text,text,uuid,text,text,uuid)": "aabaafbab827f2333ea97ea8a5822d89",
    "public.zella_number_move_guard()": "c146de8f5f67a4d964aa0ccb9ce50be1",
    "public.zella_number_capacity_lock()": "1cb14ea15770e76aad34c7865774ae49"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop trigger if exists zella_number_move_guard on public.business_phone_numbers;
  drop trigger if exists zella_number_capacity_lock on public.business_phone_numbers;
  drop function if exists public.zella_admin_number_assign(uuid, text, text, text, uuid, text, text, uuid);
  drop function if exists public.zella_admin_business_limits(uuid);
  drop function if exists public.zella_number_move_guard();
  drop function if exists public.zella_number_capacity_lock();
end $$;
commit;
