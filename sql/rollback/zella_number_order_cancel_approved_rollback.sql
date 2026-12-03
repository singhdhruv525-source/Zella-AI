-- Rollback of sql/zella_number_order_cancel_approved.sql: drops zella_number_order_cancel_approved. Every order (including
-- those it cancelled) and every audit row stays (DB-4). Refuses (ROLLBACK_DRIFT) if the function isn't exactly that
-- file's version. Roll back the edge action number_order_cancel_approved first (without the function it fails closed).
-- Safe to run twice.
begin;
do $$
declare f constant text := 'public.zella_number_order_cancel_approved(uuid,uuid,text)';
begin
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> 'd7bd774f4312c800fb7e7ce424abfb34' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_number_order_cancel_approved.sql made', f;
  end if;
end $$;
drop function if exists public.zella_number_order_cancel_approved(uuid, uuid, text);
commit;
