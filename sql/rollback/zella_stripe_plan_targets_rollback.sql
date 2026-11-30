-- Restore the exact pre-target functions. Refuse to discard any staged target or its history.
begin;
do $$
declare k text; f regprocedure; existing text; expected jsonb; archived record;
  hashes constant jsonb := '{
  "public.zella_plan_change_next(uuid)": [
    "29222b09e0689648acd1b2d4576f47b0",
    "0dd556db89bbc81ea31075fbcbb6b189"
  ],
  "public.zella_owner_plan_change(uuid)": [
    "84630d091325d01414782de4f84fcbe7",
    "6f36cc6a6a05b0fda501a94fa4324840"
  ],
  "public.zella_owner_plan_change_confirm(uuid,uuid)": [
    "241af0ac569a689cc262f2a48ccfbd8b",
    "e438547a15c6675e4c3f9c6b3ae13e56"
  ],
  "public.zella_stripe_after_schedule(billing_outbox)": [
    "a4f331f4cd6f6f8637f624b674c9955d",
    "3f8e88723fa5bb0d10638e3b8a7a4dc8"
  ],
  "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": [
    "829dc44e480a83e93fb99754dcc00db0",
    "3ef6b25f0f3ac7949f29a58241f94fb0"
  ],
  "public.zella_stripe_grant_subscription_update(jsonb,jsonb)": [
    "5cc6d258e11134f28f8780c175693bcd",
    "d7f081ff4a31bbef51e3301ce7b6d4d1"
  ],
  "public.zella_stripe_grant_subscription_cycle(jsonb,jsonb)": [
    "a1cdb3adec4a4cc07485ee4c76dcfba0",
    "3fa5cc32916700a88ce0dc0444191f89"
  ],
  "public.zella_admin_plan_change_start(uuid,jsonb,jsonb,text)": [
    null,
    "ab5bf8b45d292845f9beb5f5620aad94"
  ],
  "public.zella_stripe_publish_plan_target(billing_plan_changes,timestamptz)": [
    null,
    "e38b8272e63b32a576bda07e44df96ce"
  ]
}';
begin
  if not exists (select 1 from pg_attribute where attrelid = 'public.billing_plan_changes'::regclass
      and attname = 'target_terms' and not attisdropped) then return; end if;
  lock table public.billing_plan_changes in access exclusive mode;
  if exists (select 1 from public.billing_plan_changes where target_terms is not null) then
    raise exception 'ROLLBACK_HAS_DATA: Stripe plan targets';
  end if;
  for k, expected in select * from jsonb_each(hashes) loop
    f := to_regprocedure(k);
    select md5(prosrc) into existing from pg_proc where oid = f;
    if existing is distinct from expected ->> 1 then raise exception 'ROLLBACK_DRIFT: %', k; end if;
    if expected ->> 0 is not null then
      select definition, definition_md5 into archived from public.zella_function_archive
       where migration = 'zella_stripe_plan_targets' and signature = k;
      if archived.definition is null or md5(archived.definition) is distinct from archived.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: missing or changed archive for %', k;
      end if;
      execute archived.definition;
      if (select md5(prosrc) from pg_proc where oid = f) is distinct from expected ->> 0 then
        raise exception 'ROLLBACK_DRIFT: unexpected archive for %', k;
      end if;
    end if;
  end loop;
end $$;

drop function if exists public.zella_admin_plan_change_start(uuid,jsonb,jsonb,text);
drop function if exists public.zella_stripe_publish_plan_target(billing_plan_changes,timestamptz);
alter table public.billing_plan_changes drop column if exists target_terms;
alter table public.billing_plan_changes alter column to_plan_id set not null;
delete from public.zella_function_archive where migration = 'zella_stripe_plan_targets';
commit;
