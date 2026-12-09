-- Zella Voice: undo sql/zella_number_order_cancel_approved.sql exactly (#169 rebuild R2): drops
-- zella_number_order_cancel_approved. Every order and audit row is kept (orders it cancelled stay cancelled). A function
-- that isn't this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only,
-- under the zella_schema_change lock. Deploy the previous owner-provision-business first (its action then answers
-- NOT_INSTALLED). Verify: tests/number_order_cancel_approved/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f constant text := 'public.zella_number_order_cancel_approved(uuid,uuid,text)';
begin
  if to_regprocedure(f) is null then return; end if;
  if md5(pg_get_functiondef(to_regprocedure(f))) <> '7e9d3205298f67928bdcfa4a1f06b419' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_number_order_cancel_approved.sql installed', f;
  end if;
  drop function public.zella_number_order_cancel_approved(uuid, uuid, text);
end $$;
commit;
