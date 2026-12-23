-- Rollback of sql/zella_location_fallback_number.sql: exact. The two triggers and their functions are dropped; no row changes.
-- After it, a location's own fallback number can again be saved as a Zella Voice number (D-273).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless both are exactly that file's, or neither is there (already rolled back,
-- or never applied). Waits at most 2 seconds for each table (AI-12). Safe to run twice. Read committed only, under the
-- zella_schema_change lock. Before sql/zella_fallback_number_required.sql's rollback. Run with sql/rollback/run.sh, with
-- the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare f record; n int := 0; m int := 0;
begin
  for f in select * from (values
      ('public.zella_location_fallback_guard()', 'daacd65e2d5f90fde63131ddec5eb458', 'public.location_settings', 'zella_location_fallback_guard', '6a13bc9301e7c051424faccc0ac45374'),
      ('public.zella_location_fallback_number_guard()', '8721bbefdfc71d638217967df686cf67', 'public.business_phone_numbers', 'zella_location_fallback_number_guard', '54a8cf91a0af628d0b4ecdd3a8417f38')) v(sig, want, tbl, trg, tdef) loop
    if to_regprocedure(f.sig) is null and not exists (select 1 from pg_trigger g where g.tgrelid = to_regclass(f.tbl) and g.tgname = f.trg) then
      m := m + 1; continue;
    end if;
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want
       or not exists (select 1 from pg_trigger g where g.tgrelid = to_regclass(f.tbl) and g.tgname = f.trg
                        and md5(pg_get_triggerdef(g.oid)) = f.tdef and g.tgenabled = 'O') then
      raise exception 'ROLLBACK_DRIFT: % or its trigger is not what zella_location_fallback_number.sql made. Nothing was changed.', f.sig;
    end if;
    n := n + 1;
  end loop;
  if m = 2 then return; end if;   -- already rolled back
  if n <> 2 then raise exception 'ROLLBACK_DRIFT: only one of the two checks is there. Nothing was changed.'; end if;
  drop trigger zella_location_fallback_guard on public.location_settings;
  drop trigger zella_location_fallback_number_guard on public.business_phone_numbers;
  drop function public.zella_location_fallback_guard();
  drop function public.zella_location_fallback_number_guard();
end $$;
commit;
