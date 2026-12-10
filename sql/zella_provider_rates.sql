-- Zella Voice: provider rates are seen and changed only by the owner and the partner (owner decisions AP10, O3 and
-- AA1, 2 Dec 2026; rules BIZ-7, CST-3, Part 3 "money"). Before this file any admin with billing.view read every
-- per-minute rate (voice_pricing) and the estimated cost of calls, and billing.manage added rates; the edge function
-- read and wrote the table directly.
--   1. zella_provider_rates(actor): the rates, newest first (100), for the owner or the partner only
--      (zella_platform_is_approver); anyone else APPROVER_REQUIRED.
--   2. zella_provider_rate_add(actor, provider, unit_cost, increment_seconds, effective_from, note): the owner or the
--      partner; a known provider, a cost from 0 to 100 a minute, 1 to 3600 seconds, a known currency; audited
--      (billing.voice_pricing_added). Earlier calls keep the rate that applied then.
--   3. zella_voice_usage(actor, from, to): calls and minutes for any admin with businesses.view; the estimated cost and
--      the cost by provider only for the owner or the partner (can_see_cost). Other admins get no money keys at all.
-- voice_pricing's own grants are unchanged here (the server key can still read it); owner-provision-business moves to
-- these functions in the same change, and taking the table grant away is a later contract step (DB-6).
-- Who can do what after it: the owner and the partner see and add rates; other admins see usage, not rates.
-- Every function here is new: absent or exactly this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
-- Needs sql/zella_platform_approvers.sql. Verify: tests/aiphone_provider_rates/run.sh.
-- Rollback: sql/rollback/zella_provider_rates_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_provider_rates(uuid)": "a5e8ee9195f37bfb53f55823633fc88c",
    "public.zella_provider_rate_add(uuid,text,numeric,integer,timestamp with time zone,text,text)": "551afdc9e07effa645deecaf281a9c1d",
    "public.zella_voice_usage(uuid,timestamp with time zone,timestamp with time zone)": "aaf3783b458e826ddb0993fa18963a2c"
  }';
begin
  if to_regclass('public.voice_pricing') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regprocedure('public.zella_voice_usage_summary(timestamptz,timestamptz)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_platform_approvers.sql first)';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_provider_rates(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'provider', v.provider, 'component', v.component, 'unit_cost', v.unit_cost,
             'currency', v.currency, 'billing_increment_seconds', v.billing_increment_seconds, 'effective_from', v.effective_from, 'note', v.note,
             'created_at', v.created_at, 'created_by_email', (select u.email from auth.users u where u.id = v.created_by)) order by v.effective_from desc, v.created_at desc)
    from (select * from public.voice_pricing order by effective_from desc, created_at desc limit 100) v), '[]'::jsonb);
end $$;

create or replace function public.zella_provider_rate_add(p_actor uuid, p_provider text, p_unit_cost numeric, p_increment integer,
  p_effective_from timestamptz, p_note text, p_currency text default 'USD')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.voice_pricing;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_provider is null or p_provider not in ('vapi', 'telnyx', 'twilio', 'llm', 'other') then raise exception 'INVALID_PROVIDER'; end if;
  if p_unit_cost is null or p_unit_cost < 0 or p_unit_cost > 100 then raise exception 'INVALID_COST'; end if;
  if coalesce(p_increment, 60) not between 1 and 3600 then raise exception 'INVALID_INCREMENT'; end if;
  if coalesce(p_currency, 'USD') not in ('USD', 'CAD', 'GBP', 'EUR', 'AUD') then raise exception 'INVALID_CURRENCY'; end if;
  insert into public.voice_pricing (provider, unit_cost, currency, billing_increment_seconds, effective_from, note, created_by)
  values (p_provider, p_unit_cost, coalesce(p_currency, 'USD'), coalesce(p_increment, 60), coalesce(p_effective_from, now()),
          nullif(left(btrim(coalesce(p_note, '')), 200), ''), p_actor) returning * into v;
  perform public.zella_actor_audit(p_actor, 'billing.voice_pricing_added', 'voice_pricing', v.id, null, null, to_jsonb(v));
  return to_jsonb(v);
end $$;

create or replace function public.zella_voice_usage(p_actor uuid, p_from timestamptz, p_to timestamptz)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb; v_cost boolean := public.zella_platform_is_approver(p_actor);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  if p_from is null or p_to is null or p_from >= p_to or p_to - p_from > interval '366 days' then raise exception 'INVALID_WINDOW'; end if;
  v := public.zella_voice_usage_summary(p_from, p_to);
  if not v_cost then v := v - 'estimated_cost' - 'by_provider' - 'priced'; end if;
  return v || jsonb_build_object('can_see_cost', v_cost);
end $$;

revoke all on function public.zella_provider_rates(uuid), public.zella_provider_rate_add(uuid, text, numeric, integer, timestamptz, text, text),
  public.zella_voice_usage(uuid, timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.zella_provider_rates(uuid), public.zella_provider_rate_add(uuid, text, numeric, integer, timestamptz, text, text),
  public.zella_voice_usage(uuid, timestamptz, timestamptz) to service_role;

commit;
