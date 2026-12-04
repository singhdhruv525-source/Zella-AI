-- Rollback of sql/zella_stripe_plan_version.sql. Refuses (ROLLBACK_BLOCKED) while any draft version exists
-- (effective_from infinity): the restored readers would treat it as a plain version. Refuses (ROLLBACK_DRIFT)
-- if a function isn't exactly that file's version. Restores zella_billing_plan_current and zella_billing_plan_at exactly (production's versions),
-- drops the request function, the after-send steps and the trigger. Keeps billing_plan_version_requests, every version,
-- Price link and audit row (DB-4). Roll back the edge action plan_version_stripe first (without the function it answers
-- NOT_INSTALLED). Safe to run twice.
begin;
do $$
declare s text; sig constant regprocedure := 'public.zella_billing_plan_current(uuid)'::regprocedure;
  pat constant regprocedure := 'public.zella_billing_plan_at(uuid,timestamp with time zone)'::regprocedure;
  owned constant jsonb := '{
    "public.zella_admin_plan_version_stripe(uuid,jsonb,text,uuid)": "7e68c4692b4eed2bc6dc805314d6f048",
    "public.zella_stripe_after_version_price(billing_outbox)": "6bb168205c54eff3610e7cab2b9d7d5d",
    "public.zella_stripe_failed_version_price(billing_outbox)": "b95f17ccc09768719bcbd531da6edd62",
    "public.zella_plan_version_draft_effect()": "0ad414b46913402043a8490bb712b2dc"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_stripe_plan_version.sql made', s;
    end if;
  end loop;
  if md5(pg_get_functiondef(sig)) not in ('5c7df01ae4b8677d8a9ba9c26ed6e1ff', '8ef78dd8323a75cb78f00afe4d12c0a5')
     or md5(pg_get_functiondef(pat)) not in ('b690372ce8800a7f6f8cecd2c76bfbc6', '648d4c9b33a8abf29baea83bd90abc90') then
    raise exception 'ROLLBACK_DRIFT: zella_billing_plan_current or zella_billing_plan_at is not a version this rollback knows';
  end if;
  -- the restored readers would treat a draft as a plain version (current plan, or in effect next period)
  if exists (select 1 from public.business_plans where effective_from = 'infinity') then
    raise exception 'ROLLBACK_BLOCKED: % draft plan versions exist; a person decides what happens to them first', (select count(*) from public.business_plans where effective_from = 'infinity');
  end if;
  if md5(pg_get_functiondef(sig)) = '8ef78dd8323a75cb78f00afe4d12c0a5' then
    execute replace(pg_get_functiondef(sig), $n$  select b.* from public.business_plans b left join public.billing_plan_version_requests q on q.plan_id = b.id
   where b.business_id = p_business_id order by (coalesce(q.effective_from, b.effective_from) = 'infinity'::timestamptz), b.version desc limit 1;$n$,
      $o$  select * from public.business_plans where business_id = p_business_id order by version desc limit 1;$o$);
    if md5(pg_get_functiondef(sig)) <> '5c7df01ae4b8677d8a9ba9c26ed6e1ff' then raise exception 'ROLLBACK_FAILED: %', sig; end if;
  end if;
  if md5(pg_get_functiondef(pat)) = '648d4c9b33a8abf29baea83bd90abc90' then
    execute replace(pg_get_functiondef(pat), $n$  select b.* from public.business_plans b left join public.billing_plan_version_requests q on q.plan_id = b.id
   where b.business_id = p_business_id
   order by (coalesce(q.effective_from, b.effective_from) <= p_at) desc,
            case when coalesce(q.effective_from, b.effective_from) <= p_at then b.version else -b.version end desc limit 1;$n$,
      $o$  select * from public.business_plans where business_id = p_business_id
   order by (effective_from <= p_at) desc, case when effective_from <= p_at then version else -version end desc limit 1;$o$);
    if md5(pg_get_functiondef(pat)) <> 'b690372ce8800a7f6f8cecd2c76bfbc6' then raise exception 'ROLLBACK_FAILED: %', pat; end if;
  end if;
end $$;
drop trigger if exists zella_plan_version_draft_effect on public.billing_plan_changes;
drop function if exists public.zella_plan_version_draft_effect();
drop function if exists public.zella_admin_plan_version_stripe(uuid, jsonb, text, uuid);
drop function if exists public.zella_stripe_after_version_price(public.billing_outbox);
drop function if exists public.zella_stripe_failed_version_price(public.billing_outbox);
commit;
