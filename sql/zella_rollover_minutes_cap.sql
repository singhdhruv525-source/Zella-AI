-- Zella Voice: minutes rollover after a downgrade uses the lower plan's cap (owner decision P7, final, 2 Dec 2026;
-- price list v11 PRC p8, p21).
-- P7: on monthly and yearly plans, up to 20% of a month's unused plan minutes carries into the next month, is used first
-- and lasts one month; caps Core 40, Nova 120, Apex 350 (20% of the plan's included minutes). Texts, emails and
-- everything else never roll over.
-- Already true before this file (zella_billing_allowances.sql, checked by tests/rollover_minutes/run.sh): minutes only,
-- every interval, 20% of the plan's minutes (billing_rules.rollover_percent), used first (zella_billing_bucket_rank),
-- expiring at the end of the month it was carried into and never carried again, and lost on cancellation (no next
-- period opens without a current subscription; a gap has no previous period).
-- Missing, fixed here: the cap was 20% of the EARLIER month's plan, so a downgrade (for example Nova to Core) carried
-- 120 instead of 40. Now it is 20% of the lower of the two plans' minutes, in zella_billing_open_period and
-- zella_billing_rollover_reconcile (exact text replacement, one expression each).
-- Not changed (DB-5): no existing balance or period is rewritten; the rule applies when the next period opens (or when
-- late usage reconciles a period that opens after this file). Minute packs keep their own 20% carry (see
-- docs/admin/PRICING_BUILD.md §5).
-- Who can do what: nothing new; both functions stay server only.
-- Version guard (DB-3): each function must be production's version or this file's; originals are archived in
-- zella_function_archive; otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Verify: tests/rollover_minutes/run.sh. Rollback: sql/rollback/zella_rollover_minutes_cap_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

create or replace function pg_temp.zella_rollover_minutes_cap_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig; end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_rollover_minutes_cap', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text;
  known constant jsonb := '{
    "public.zella_billing_open_period(uuid,timestamp with time zone)": ["9d1e7d3721ee9a89e4b9bb3f04453a6b", "dce27cbd2cfe259a70a90efa90409cac"],
    "public.zella_billing_rollover_reconcile(uuid)": ["45e2d856bab08dd32c81371a33c0d824", "8e20984cd47f0c0cbeefe3f5ad701bc3"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for s in select jsonb_object_keys(known) loop   -- both checked before either is changed
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  -- b is the plan of the month being opened, pb the earlier month's
  perform pg_temp.zella_rollover_minutes_cap_swap('public.zella_billing_open_period(uuid,timestamp with time zone)', '9d1e7d3721ee9a89e4b9bb3f04453a6b',
    E'case when k.kind = ''plan'' then pb.minutes else pp.quantity end',
    E'case when k.kind = ''plan'' then least(pb.minutes, b.minutes) /* P7: the lower plan after a downgrade */ else pp.quantity end');
  perform pg_temp.zella_rollover_minutes_cap_swap('public.zella_billing_rollover_reconcile(uuid)', '45e2d856bab08dd32c81371a33c0d824',
    E'case when k.kind = ''plan'' then pb.minutes else pp.quantity end',
    E'case when k.kind = ''plan'' then least(pb.minutes, (select nb.minutes from public.business_plans nb where nb.id = n.business_plan_id)) /* P7: the lower plan after a downgrade */ else pp.quantity end');
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
