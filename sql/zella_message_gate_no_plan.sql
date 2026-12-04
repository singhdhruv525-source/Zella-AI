-- Zella Voice: a business with no paid plan or trial sends no texts or emails to customers (owner decision, 29 Nov 2026:
-- "it should be charged, otherwise the text will not go").
-- Before: the message gate (sql/zella_usage_enforcement.sql, applied 15 Nov 2026) never blocked a business it could not
-- count for: with no current billing period, or no plan, a text went out and was simply not counted.
-- Now: zella_message_gate also blocks when there is no paid plan or trial right now (zella_billing_balance reports
-- no_current_period or no_plan), with the reason no_active_plan; zella_prepare_sms and zella_prepare_email report that
-- reason instead of allowance_used. Like every gate decision it acts only while platform_settings.usage_enforcement
-- messages is on (off today; turning it on is a separate live change that needs the owner's approval); while off, the
-- gate only reports would_block. Staff alerts to the business's own team do not pass this gate (zella_staff_sms writes
-- them directly) and keep going. Appointment confirmations and reminders to customers are stopped too: with no plan
-- there is no reserve to use.
-- Before switching messages on: every live business needs a paid plan or a trial, or all its customer messages stop.
-- Guarded by fingerprint: each of the three functions' bodies and other settings must be exactly the tested production
-- version (or already the changed one, then nothing is done); anything else is refused and nothing changes. Safe to run
-- twice. No table, setting or grant changes. Needs the owner's approval before it is applied to production.
-- The two prepare functions are production's versions after sql/zella_caller_verification.sql (checked read only on
-- 29 Nov 2026: their definitions' md5 are 038dad2c... and d0d67a38..., that file's own), so this file applies after it.
-- Rollback: sql/rollback/zella_message_gate_no_plan_rollback.sql (exact reverse, same fingerprints).
begin;
-- the guarded change, shared by this file and its rollback: the function's body and its other settings (security
-- definer, search_path, volatility, planner support, owner, grants) must be exactly the tested version, each change
-- point exactly once; if the body is already the target, nothing is done; anything else is refused and nothing changes
create function pg_temp.zella_guarded_swap(p_fn regprocedure, p_from_md5 text, p_to_md5 text, p_attrs text, p_from text, p_to text) returns text
language plpgsql as $f$
declare s text; v_attrs text;
begin
  if p_fn is null then raise exception 'VERSION_MISMATCH: a function this file changes is missing'; end if;
  select md5(concat_ws('|', p.prokind, l.lanname, p.prosecdef, p.proleakproof, p.proisstrict, p.proretset, p.provolatile,
           p.proparallel, p.procost, p.prorows, pg_get_function_arguments(p.oid), pg_get_function_result(p.oid),
           coalesce(array_to_string(p.proconfig, ','), ''), p.prosupport::regproc::text, pg_get_userbyid(p.proowner),
           coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')))
    into v_attrs from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = p_fn;
  select prosrc into s from pg_proc where oid = p_fn;
  if v_attrs <> p_attrs then
    raise exception 'VERSION_MISMATCH: % has other settings than the tested version (md5 %); nothing changed', p_fn, v_attrs;
  end if;
  if md5(s) = p_to_md5 then return 'already'; end if;
  if md5(s) <> p_from_md5 then
    raise exception 'VERSION_MISMATCH: % is not the tested version (md5 %); nothing changed', p_fn, md5(s);
  end if;
  if (length(s) - length(replace(s, p_from, ''))) / length(p_from) <> 1 then
    raise exception 'VERSION_MISMATCH: the change point is not exactly once in %', p_fn;
  end if;
  if md5(replace(s, p_from, p_to)) <> p_to_md5 then
    raise exception 'VERSION_MISMATCH: the changed % is not the tested one (md5 %)', p_fn, md5(replace(s, p_from, p_to));
  end if;
  execute replace(pg_get_functiondef(p_fn), p_from, p_to);
  if (select md5(prosrc) from pg_proc where oid = p_fn) <> p_to_md5 then
    raise exception 'VERSION_MISMATCH: % in place is not the expected one after the change', p_fn;
  end if;
  return 'changed';
end $f$;
create temp table zella_gate_points (n int primary key, fn regprocedure, md5_before text, md5_after text, attrs text, before_text text, after_text text) on commit drop;
insert into zella_gate_points values
(1, 'public.zella_message_gate(uuid,text,text)', '1700a93647de4a8d197be7d3e1a9673d', '89321b78e629beb3d994ff5331a4e84b', '473661b5804122be65303b951fa50b6d',
$t$        a jsonb; v_block boolean;
begin
  a := public.zella_message_allowance(p_business_id, p_channel, v_kind);
  v_block := coalesce((a ->> 'would_permit')::boolean, true) = false;   -- not configured: never blocked
  return jsonb_build_object('allow', not (v_block and public.zella_usage_enforced('messages')), 'enforced', public.zella_usage_enforced('messages'),
    'would_block', v_block, 'kind', v_kind, 'reason', a ->> 'reason');$t$,
$t$        a jsonb; v_block boolean; v_no_plan boolean;   /* zella_message_gate_no_plan */
begin
  a := public.zella_message_allowance(p_business_id, p_channel, v_kind);
  -- no paid plan or trial right now (no current billing period, or no plan for it): the message cannot be counted,
  -- so it does not go (owner decision, 29 Nov 2026)
  v_no_plan := coalesce(a ->> 'reason', '') in ('no_current_period', 'no_plan');
  v_block := v_no_plan or coalesce((a ->> 'would_permit')::boolean, true) = false;
  return jsonb_build_object('allow', not (v_block and public.zella_usage_enforced('messages')), 'enforced', public.zella_usage_enforced('messages'),
    'would_block', v_block, 'kind', v_kind, 'reason', case when v_no_plan then 'no_active_plan' else a ->> 'reason' end);$t$),
(2, 'public.zella_prepare_sms(uuid,uuid,text,jsonb,text)', '0cae70c06c897031549302e1b5a77378', 'c7fd0534dde0d78deb5a8e6b5fbcc9cb', '8ba7601ee94c7abe48db6a114cb55b01',
$t$  if not (public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'allow')::boolean then   /* zella_usage_enforcement */
    return jsonb_build_object('allowed', false, 'reason', 'allowance_used', 'live', v_live);$t$,
$t$  if not (public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'allow')::boolean then   /* zella_usage_enforcement */
    return jsonb_build_object('allowed', false, 'live', v_live, 'reason',   /* zella_message_gate_no_plan: say why */
      case when public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'reason' = 'no_active_plan' then 'no_active_plan' else 'allowance_used' end);$t$),
(3, 'public.zella_prepare_email(uuid,uuid,text,jsonb,text)', '60a15dfef24735f8b07517f891355310', '7d4278286ebfcfccf7b104624534d19c', '1d6f40e0a27ac0d987cf240668aca7bd',
$t$  if not (public.zella_message_gate(p_business_id, 'email', p_template_key) ->> 'allow')::boolean then   /* zella_usage_enforcement */
    return jsonb_build_object('allowed', false, 'reason', 'allowance_used', 'live', v_live);$t$,
$t$  if not (public.zella_message_gate(p_business_id, 'email', p_template_key) ->> 'allow')::boolean then   /* zella_usage_enforcement */
    return jsonb_build_object('allowed', false, 'live', v_live, 'reason',   /* zella_message_gate_no_plan: say why */
      case when public.zella_message_gate(p_business_id, 'email', p_template_key) ->> 'reason' = 'no_active_plan' then 'no_active_plan' else 'allowance_used' end);$t$);
do $$ declare r record; begin
  for r in select * from zella_gate_points order by n loop
    raise notice '%: %', r.fn, pg_temp.zella_guarded_swap(r.fn, r.md5_before, r.md5_after, r.attrs, r.before_text, r.after_text);
  end loop;
end $$;
drop function pg_temp.zella_guarded_swap(regprocedure, text, text, text, text, text);
commit;
