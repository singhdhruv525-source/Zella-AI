-- Zella Voice: no minimum price for a Custom plan (owner, 20 Dec 2026, D-318: "Remove the minimum"; Custom has no public
-- price and an admin can agree any Custom price). Two functions change by one exact text each (archived first, md5
-- guarded on production's versions, read 20 Dec 2026):
--   zella_plan_evaluate_internal(jsonb) (d31217fb..., the version sql/zella_ai_texting.sql leaves; it is ordered
--     before this file, 21 Dec 2026 rehearsal; production's 8374ce32 is refused): O4's floor ("Custom never below its from prices": price below
--     the catalogue's monthly from price, or ten times it yearly, or a setup fee below the catalogue's) is removed, so
--     below_from_price is always empty and the admin's save, the Custom request decision and the approvals no longer
--     refuse BELOW_FROM_PRICE. Everything else is unchanged: the price must still be a whole number of cents, a price of
--     0 is still a red warning, the margin and loss warnings and the business size minimum for Custom (users,
--     locations, minutes; zella_plan_step_guard) stay.
--   zella_plan_catalog_differences(business_plans) (4f25b6c8...): a Custom plan is no longer reported as
--     below_from_price (a difference from the price list); it still reports an older price list.
-- The catalogue row (pricing_plans, plan_custom, 249900) is unchanged: nothing reads it as a floor any more.
-- Needs (applied): zella_plan_catalog_lock, zella_plan_step_guard, zella_plans_offers_reads; and sql/zella_ai_texting.sql
-- before it (deploy-order.d after: zella_ai_texting). Read committed only, under
-- the zella_schema_change lock. Rollback: sql/rollback/zella_custom_no_minimum_rollback.sql. Tests:
-- tests/custom_no_minimum/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$
declare s text; d text; n text; a_txt text; a_md5 text; v_have boolean; old text; rep text;
  known constant jsonb := '{
    "public.zella_plan_evaluate_internal(jsonb)": ["d31217fb126732245ae40889bf38f6cb", "6ef5d2c8affbaf5f5cb1afba956a4891"],
    "public.zella_plan_catalog_differences(business_plans)": ["4f25b6c88681b37238fbc97c7e854449", "088d1e84cd1b24d3a4c129be295214ba"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = 'zella_custom_no_minimum' and a.signature = s;
    v_have := found;
    if md5(d) = known -> s ->> 0 then
      if v_have and (a_txt is distinct from md5(d) or a_md5 is distinct from md5(d)) then
        raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (migration zella_custom_no_minimum)', s;
      end if;
      if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_custom_no_minimum', s, d, md5(d)); end if;
      if s like '%evaluate_internal%' then
        old := E'  -- O4: Custom never below its "from" prices (yearly: ten times the monthly from price)\n'
            || E'  if cardinality(e) = 0 and pp.tier = ''custom'' then\n'
            || E'    if (v ->> ''price_cents'')::bigint < (case when v ->> ''billing_interval'' = ''yearly'' then pp.monthly_price_cents * 10 else pp.monthly_price_cents end) then\n'
            || E'      v_below := v_below || ''price_cents''::text;\n'
            || E'    end if;\n'
            || E'    if (v ->> ''setup_fee_cents'')::bigint < pp.setup_fee_cents then v_below := v_below || ''setup_fee_cents''::text; end if;\n'
            || E'  end if;\n';
        rep := E'  -- zella_custom_no_minimum (owner, 20 Dec 2026, D-318): no minimum price for Custom; an admin agrees any price\n';
      else
        old := E'  if b.tier = ''custom'' then\n'
            || E'    if b.price_cents < (case when b.billing_interval = ''yearly'' then pp.monthly_price_cents * 10 else pp.monthly_price_cents end)\n'
            || E'       or b.setup_fee_cents < pp.setup_fee_cents then d := d || ''below_from_price''::text; end if;\n'
            || E'    return d;\n'
            || E'  end if;\n';
        rep := E'  -- zella_custom_no_minimum (owner, 20 Dec 2026, D-318): a Custom price is never below a floor: there is none\n'
            || E'  if b.tier = ''custom'' then return d; end if;\n';
      end if;
      if (length(d) - length(replace(d, old, ''))) / length(old) <> 1 then raise exception 'VERSION_MISMATCH: % does not have the expected text once', s; end if;
      n := replace(d, old, rep);
      execute n;
    elsif md5(d) = known -> s ->> 1 then
      if not v_have or a_txt is distinct from known -> s ->> 0 or a_md5 is distinct from known -> s ->> 0 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed', s;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
    end if;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % did not change to the expected version (md5 %)', s, md5(pg_get_functiondef(s::regprocedure));
    end if;
  end loop;
end $$;
commit;
