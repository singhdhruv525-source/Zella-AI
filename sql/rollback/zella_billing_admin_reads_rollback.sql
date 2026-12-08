-- Rollback of sql/zella_billing_admin_reads.sql: drops its five read functions (reads only: no data to keep).
-- Refuses (ROLLBACK_DRIFT) if one has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_billing_payments(uuid,text,integer,integer)": "0f41e0aa81016474f21a4930fce99b35",
    "public.zella_admin_billing_reader()": "d28481a22e9f2b9ce3660b6b001c01a9",
    "public.zella_admin_business_billing(uuid)": "194614ee9eacc2f3c4a429e4054efc33",
    "public.zella_extra_line_state(billing_extra_lines)": "90e9e5b7feddb8a33679677a839e032d",
    "public.zella_owner_billing_card(uuid)": "76e9051bab11e04393e2060c7c20eec2"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_billing_admin_reads.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
end $$;
commit;
