-- Rollback of sql/zella_checkout_never_sent.sql: drops zella_billing_checkout_release, zella_billing_checkout_hold,
-- zella_billing_checkout_unhold, zella_billing_checkout_hold_bind, zella_billing_checkout_sweep_preparing and the
-- billing_checkout_holds table (short lived request holds, no customer data; the composite key's index only when the file made it; an earlier draft's two argument release too, if there). Keeps every checkout,
-- outbox command and audit row as it is (a checkout the file released stays failed; DB-4). Refuses (ROLLBACK_DRIFT) if
-- a function is not that file's version. Runs only at read committed (ISOLATION_REQUIRED) and takes the billing chain
-- lock first. Roll back billing-api and the billing worker first (they call these functions; without them the calls
-- fail softly and nothing is released). Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

do $$
declare s text;
  made constant jsonb := '{"public.zella_billing_checkout_release(uuid,text,text)": "2e97c894bac4608a804f61b5f730f1e1",
                           "public.zella_billing_checkout_sweep_preparing(integer)": "75828eb907c5da09d752668f063e75fd",
                           "public.zella_billing_checkout_hold(uuid)": "afe01b4c1869ddb4912e9fb9beed62fc",
                           "public.zella_billing_checkout_unhold(text)": "a8e876a67d887a0ae51aeee6235c0116",
                           "public.zella_billing_checkout_hold_bind(text,uuid)": "adb009e0002b473410fdd68b3a4c4dd7"}';
begin
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> made ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_checkout_never_sent.sql made', s;
    end if;
  end loop;
end $$;
drop function if exists public.zella_billing_checkout_sweep_preparing(integer);
drop function if exists public.zella_billing_checkout_release(uuid, text, text);
drop function if exists public.zella_billing_checkout_release(uuid, text);
drop function if exists public.zella_billing_checkout_hold(uuid);
drop function if exists public.zella_billing_checkout_unhold(text);
drop function if exists public.zella_billing_checkout_hold_bind(text, uuid);
drop table if exists public.billing_checkout_holds;
-- the composite key's index goes only when this file made it (its mark); the same index made before it is kept
-- (CodeAnt P3 on #604, DB-4), and so is this file's while a later key still uses it (the holds' own key is gone by now;
-- senior review on #604), so the rollback completes
do $$ begin
  if obj_description(to_regclass('public.billing_checkouts_business_id_id_key'), 'pg_class') = 'made by sql/zella_checkout_never_sent.sql'
     and not exists (select 1 from pg_constraint c where c.conindid = to_regclass('public.billing_checkouts_business_id_id_key')) then
    drop index public.billing_checkouts_business_id_id_key;
  end if;
end $$;
commit;
