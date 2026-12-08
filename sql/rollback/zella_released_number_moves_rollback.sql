-- Undoes sql/zella_released_number_moves.sql: drops the three triggers and the three functions. Keeps
-- released_phone_numbers and released_phone_ids with every record (DB-4: release history is a record, never deleted by a
-- rollback; declared "keeps:" in docs/admin/deploy-order.txt). Server only as before: row security on, nothing granted.
-- This reopens the gap (D-89): a released number or voice provider phone ID could again be assigned to another business
-- without a number move. Applied again, the file reuses the kept tables, so the records count again. Refuses
-- (ROLLBACK_DRIFT) when a function or trigger is not the migration's version, or a kept table is not the migration's.
-- Safe to run twice. Run with sql/rollback/run.sh. Deploy the previous owner-provision-business first if it was deployed
-- with this. Refuses (ROLLBACK_DRIFT) while sql/zella_admin_number_assign.sql (#607), which needs these guards, still has
-- a trigger or function installed: roll that back first.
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
  -- newest first: sql/zella_admin_number_assign.sql (#607) relies on these guards (an assigned number is checked against
  -- the released records), so while any of its triggers or functions remains, these stay (any signature counts)
  if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass
               and tgname in ('zella_number_move_guard', 'zella_number_capacity_lock'))
     or exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
                  and p.proname in ('zella_admin_number_assign', 'zella_number_move_guard_trg', 'zella_number_capacity_lock_trg')) then
    raise exception 'ROLLBACK_DRIFT: roll back sql/zella_admin_number_assign.sql first (its triggers or functions are still installed)';
  end if;
  for r in select * from (values ('public.zella_released_number_record()', '8cae8b01a021f90f4c590c608384f9f0'),
                                 ('public.zella_released_number_guard()', 'cd6e3cdc901f1cc704d376b08e24c759'),
                                 ('public.zella_released_number_record_all()', '693a25c99e5ce702467f2ca4d4f3c8a1')) v(sig, want) loop
    f := to_regprocedure(r.sig);
    if f is not null and md5(pg_get_functiondef(f)) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the migration''s version', r.sig; end if;
  end loop;
  for r in select * from (values ('zella_released_number_record', 'b373e7b0b13c59af929671b83013111b'),
                                 ('zella_released_number_guard', 'e1bf404269ea044f000a0c873dee4959'),
                                 ('zella_released_number_record_all', 'b220002d44716a044438ce26f09af230')) v(tg, want) loop
    if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = r.tg
                 and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> r.want)) then
      raise exception 'ROLLBACK_DRIFT: the % trigger is not the migration''s version', r.tg;
    end if;
  end loop;
  -- never drop a released_phone_numbers table this file's migration didn't create
  if to_regclass('public.released_phone_numbers') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.released_phone_numbers') and objsubid = 0
          and description = 'Zella Voice released numbers (sql/zella_released_number_moves.sql)') then
    raise exception 'ROLLBACK_DRIFT: public.released_phone_numbers is not the migration''s table';
  end if;
  if to_regclass('public.released_phone_ids') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.released_phone_ids') and objsubid = 0
          and description = 'Zella Voice released phone IDs (sql/zella_released_number_moves.sql)') then
    raise exception 'ROLLBACK_DRIFT: public.released_phone_ids is not the migration''s table';
  end if;
  drop trigger if exists zella_released_number_record on public.business_phone_numbers;
  drop trigger if exists zella_released_number_guard on public.business_phone_numbers;
  drop trigger if exists zella_released_number_record_all on public.business_phone_numbers;
  drop function if exists public.zella_released_number_record();
  drop function if exists public.zella_released_number_guard();
  drop function if exists public.zella_released_number_record_all();
  -- released_phone_numbers and released_phone_ids are kept with their records (DB-4: release history is a record; the
  -- backend review of #266): applied again, the file reuses them, and they still say which business each number left
end $$;
commit;
