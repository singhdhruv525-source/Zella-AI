-- zella_phone_capacity_trg as #288 (sql/zella_plan_limits_closed.sql at 2a9539bf) makes it: function md5
-- f68cdceb46e3e92ee5dbe2f63d95f133, trigger definition md5 dc124c3ee8d1faaefded91e2e6358cf0. tests/admin_number_assign/run.sh
-- checks that sql/zella_admin_number_assign.sql accepts it, since deploy-order.txt applies that file first. Test only.
create or replace function public.zella_phone_capacity_trg()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  -- also when an active number is moved to another business: it is counted there /* zella_plan_limits_closed */
  if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from 'active' or old.business_id is distinct from new.business_id) then
    -- one add at a time per business (CodeAnt on #288): two adds at the same moment can't both see the last number free.
    -- The count below runs after this lock, in its own statement, so it sees an add that committed while this waited
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_plan_numbers|' || new.business_id::text, 0));
    if not public.zella_entitlement_allows(new.business_id, 'phone_numbers', 1) then
      raise exception 'PHONE_NUMBER_LIMIT_REACHED';
    end if;
  end if;
  return new;
end $function$;
create or replace trigger zella_phone_capacity_trg before insert or update of status, business_id on public.business_phone_numbers
  for each row execute function public.zella_phone_capacity_trg();
