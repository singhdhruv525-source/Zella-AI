-- Exact rollback of sql/zella_continue_plan_link.sql: drops public.zella_continue_plan_link. Run it only after the
-- previous continue-plan edge function is deployed again (that version reads and updates businesses itself and
-- doesn't call this function). Safe to run twice; refuses an unexpected function body. No data changes: audit rows
-- written through it stay.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare v text;
begin
  select md5(prosrc) into v from pg_proc where oid = to_regprocedure('public.zella_continue_plan_link(uuid,timestamptz,boolean,text)');
  if v is null then return; end if;
  if v not in ('e411a69f97a62109d87795cac010bdb8', '28f75322ed799271950c270092454639') then raise exception 'VERSION_MISMATCH: public.zella_continue_plan_link'; end if;
  drop function public.zella_continue_plan_link(uuid, timestamptz, boolean, text);
end $$;
commit;
