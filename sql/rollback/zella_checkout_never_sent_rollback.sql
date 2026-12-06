-- Rollback of sql/zella_checkout_never_sent.sql: drops zella_billing_checkout_release and
-- zella_billing_checkout_sweep_preparing. Keeps every checkout, outbox command and audit row as it is (a checkout the
-- file released stays failed; DB-4). Refuses (ROLLBACK_DRIFT) if either function is not that file's version. Runs
-- only at read committed (ISOLATION_REQUIRED) and takes the billing chain lock first. Roll back billing-api and the
-- billing worker first (they call these functions; without them the calls fail softly and nothing is released). Safe
-- to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

do $$
declare s text;
  made constant jsonb := '{"public.zella_billing_checkout_release(uuid,text)": "7ce2d98febf965594b23f6abed49c7f4",
                           "public.zella_billing_checkout_sweep_preparing(integer)": "1852fad224dd15e5780caeeada6d2c59"}';
begin
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> made ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_checkout_never_sent.sql made', s;
    end if;
  end loop;
end $$;
drop function if exists public.zella_billing_checkout_sweep_preparing(integer);
drop function if exists public.zella_billing_checkout_release(uuid, text);
commit;
