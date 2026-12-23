-- Zella Voice: a paid upgrade raises the seat, phone number and location limits at once (owner decision, 13 Dec 2026,
-- D-290, on CodeAnt thread 4905926826 of #811).
-- PURPOSE
--   zella_plan_limits reads the plan version the current period started with, so after a paid upgrade (whose version
--   sql/zella_plan_change_on_effect.sql writes, effective at the proration time) the business kept the old plan's team
--   seats, phone numbers and locations until renewal, while its minutes, texts and emails got the prorated extra at once.
--   Now, when a Stripe upgrade has been paid in the current period (a billing_plan_changes row, direction up, status
--   applied, whose written version took effect inside this period and not later than now), team_members, phone_numbers
--   and locations come from that version, never lower than the period's. Everything else is exactly production's:
--   voice_minutes, texts, emails, languages and contact_limits stay the period's (the extra usage is the prorated
--   allowance granted with the payment), a downgrade keeps its period-end timing (its version starts at the period end),
--   a version saved by an admin without a paid upgrade keeps the period-start rule, and the answer's keys are unchanged.
-- DEPENDS ON: sql/zella_plan_change_on_effect.sql (billing_plan_changes.to_plan_id written when an upgrade is paid).
-- WHO CAN DO WHAT AFTER: unchanged; zella_plan_limits stays server side (its callers check limits).
-- VERSION GUARD (DB-3): zella_plan_limits must be production's version (md5 below; archived first) or this file's;
--   otherwise VERSION_MISMATCH and nothing changes. SAFE TO RUN TWICE (DB-2).
-- VERIFY: tests/plan_limits_upgrade_now/run.sh (isolated copy only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_plan_limits_upgrade_now_rollback.sql restores production's function exactly
--   (after checking the archived text is production's) and drops the index; it holds no data of its own.
-- Owner approval before production (NN-4). Rules: BIL-8, NN-6, ARC-7, DB-1..4, DB-15, SCL-1.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  -- [production's version, this file's version]
  known constant jsonb := '{
    "public.zella_plan_limits(uuid)": ["e4eeff5513172db1ace23dfec64ecfc8", "3949098db2b0d6d130baa1e554685d39"]
  }';
begin
  if to_regclass('public.billing_plan_changes') is null or to_regprocedure('public.zella_plan_change_write_version(uuid,timestamp with time zone)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_plan_change_on_effect.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_plan_limits_upgrade_now', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
end $$;

-- DB-15: the lookup below goes from a plan version to its change
create index if not exists billing_plan_changes_to_plan_idx on public.billing_plan_changes (to_plan_id) where to_plan_id is not null;

create or replace function public.zella_plan_limits(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; s public.subscriptions; l jsonb; bnd jsonb; n public.business_plans;
begin
  -- the plan in effect: the version the current period started with (a downgrade applies from the next billing date);
  -- before the first period, the latest saved version
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  b := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz) else public.zella_billing_plan_current(p_business_id) end;
  if b.id is not null then
    -- zella_plan_limits_upgrade_now (owner, 13 Dec 2026, D-290): an upgrade paid in this period raises seats, phone
    -- numbers and locations at once: the newest version a paid Stripe upgrade wrote inside this period, already in
    -- effect; never lower than the period's. Minutes, texts and emails stay the period's (the prorated extra is granted
    -- as allowance with the payment); a downgrade's version starts at the period end, so it is never picked here
    n := b;
    if bnd is not null then
      select p.* into n from public.business_plans p
        join public.billing_plan_changes c on c.to_plan_id = p.id and c.business_id = p.business_id
       where p.business_id = p_business_id and c.direction = 'up' and c.status = 'applied'
         and p.effective_from > (bnd ->> 'from')::timestamptz and p.effective_from <= now()
       order by p.version desc limit 1;
      if n.id is null then n := b; end if;
    end if;
    return b.contact_limits || jsonb_build_object('voice_minutes', b.minutes, 'texts', b.texts, 'emails', b.emails,
      'team_members', greatest(b.team_seats, n.team_seats) + public.zella_business_addons_extra(p_business_id, 'extra_user'),
      'phone_numbers', greatest(b.phone_numbers, n.phone_numbers) + public.zella_business_addons_extra(p_business_id, 'extra_phone_number'),
      'locations', greatest(b.locations, n.locations), 'languages', cardinality(b.languages));
  end if;
  s := public.zella_current_subscription(p_business_id);
  select p.limits into l from public.plans p where p.id = s.plan_id;
  return coalesce(l, '{}'::jsonb);
end $$;

-- this file's versions, checked after they are made (a partial apply never commits)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_plan_limits(uuid)": "3949098db2b0d6d130baa1e554685d39"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: %', s; end if;
  end loop;
end $$;

commit;
