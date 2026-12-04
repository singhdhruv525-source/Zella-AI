-- Undoes sql/zella_released_number_moves.sql exactly: drops both triggers, both functions and released_phone_numbers.
-- This reopens the gap (D-89): a released number could again be assigned to another business without a number move.
-- The released numbers it recorded are dropped with the table; nothing else changes. Refuses (ROLLBACK_DRIFT) when a
-- function or trigger is not the migration's version. Safe to run twice. Run with sql/rollback/run.sh. Deploy the
-- previous owner-provision-business first if it was deployed with this.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare r record; f regprocedure;
begin
  for r in select * from (values ('public.zella_released_number_record()', 'f20c90492c72371ce8a52d9d0bdac477'),
                                 ('public.zella_released_number_guard()', 'f9f279e209d6a8512073136b6707d571')) v(sig, want) loop
    f := to_regprocedure(r.sig);
    if f is not null and md5(pg_get_functiondef(f)) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the migration''s version', r.sig; end if;
  end loop;
  for r in select * from (values ('zella_released_number_record', '0b2c6df07cdc0df00d3ab011874dce40'),
                                 ('zella_released_number_guard', 'c0ce3bd9dba53e992438ecf11c01c964')) v(tg, want) loop
    if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = r.tg
                 and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> r.want)) then
      raise exception 'ROLLBACK_DRIFT: the % trigger is not the migration''s version', r.tg;
    end if;
  end loop;
  drop trigger if exists zella_released_number_record on public.business_phone_numbers;
  drop trigger if exists zella_released_number_guard on public.business_phone_numbers;
  drop function if exists public.zella_released_number_record();
  drop function if exists public.zella_released_number_guard();
  drop table if exists public.released_phone_numbers;
end $$;
commit;
