-- Undoes sql/zella_billing_retry_escalation.sql: puts zella_billing_retry_charges back exactly as
-- sql/zella_billing_allowances.sql left it, and zella_usage_open_issue as sql/zella_call_usage.sql left it. Guarded by the same fingerprints: it acts only when the function's body and
-- its other settings (security definer, search_path, owner, grants...) are exactly the patched version, refuses if
-- either was changed in any other way since, and does nothing if the body is not patched. Safe to
-- run twice. Issues the patch escalated stay escalated (history is kept); the old function treats them like any other
-- unresolved issue. Platform alerts it raised are kept.
begin;
-- apply and rollback never run at the same time, so both functions always end at the same version
select pg_advisory_xact_lock(hashtext('zella_billing_retry_escalation'));
-- and both are read together first: one patched and the other not is refused, nothing changes
do $$ begin
  if to_regprocedure('public.zella_billing_retry_charges(integer)') is not null and to_regprocedure('public.zella_usage_open_issue(uuid,uuid,text,text,jsonb)') is not null
     and (select count(distinct position('/* zella_billing_retry_escalation' in prosrc) > 0) from pg_proc
           where oid in ('public.zella_billing_retry_charges(integer)'::regprocedure, 'public.zella_usage_open_issue(uuid,uuid,text,text,jsonb)'::regprocedure)) > 1 then
    raise exception 'VERSION_MISMATCH: only one of zella_billing_retry_charges and zella_usage_open_issue is patched; review them by hand';
  end if;
end $$;
do $$
declare d text; s text; v_attrs text; k int;
  c_orig constant text := 'd0fc219a05914b635c0d8234c1688e41';      -- md5(prosrc) of the function as sql/zella_billing_allowances.sql made it
  c_patched constant text := '2b6de08d5d47bcfd42819264ed72d232'; -- md5(prosrc) after this patch
  c_attrs constant text := 'bba95404dd812e4a217f2d9598383190';     -- md5 of its other settings (below); the same before and after
  v_from text[] := array[
'declare i record; n integer := 0; m record; r jsonb; v_kind text; v_none boolean;',
'      v_none := false;   -- set when a charge found no billing period: nothing was charged, so it is not "recorded"',
'        v_none := r ->> ''result'' = ''not_configured'';',
'          v_none := v_none or r ->> ''result'' = ''not_configured'';',
'      -- no billing period yet (it may still open): keep the issue and try again; after 5 tries it is closed as
      -- having no billing period, never as recorded, so nothing claims a charge that did not happen
      if v_none and i.attempts < 4 then
        raise exception ''NO_BILLING_PERIOD: nothing was charged yet'';
      end if;
      update public.usage_processing_issues set status = ''resolved'', resolved_at = now(),
             resolution = case when v_none then ''no_billing_period'' else ''recorded'' end, updated_at = now() where id = i.id;',
'and x.created_at > now() - interval ''60 days''
                    and not exists (select 1 from public.usage_charges u where u.idempotency_key = ''sms:'' || x.id)',
'and x.created_at > now() - interval ''60 days''
                    and not exists (select 1 from public.usage_charges u where u.idempotency_key = ''email:'' || x.id)'];
  v_to text[] := array[
'declare i record; n integer := 0; m record; r jsonb; v_kind text; v_none boolean; v_found boolean;   /* zella_billing_retry_escalation */',
'      v_none := false;   -- set when a charge found no billing period: nothing was charged, so it is not "recorded"
      v_found := false;  -- set when this try found the call, or a message, to count',
'        v_none := r ->> ''result'' = ''not_configured''; v_found := true;',
'          v_none := v_none or r ->> ''result'' = ''not_configured''; v_found := true;',
'      -- no billing period yet (it may still open): nothing was charged, so the issue is never resolved. It is tried
      -- again on the growing wait; after 5 tries it is escalated once with a platform alert, and it is still tried, so
      -- the charge is made once a period covering its time exists. No exception here, so the escalation and the alert are kept (every
      -- charge above is idempotent).
      if v_none then
        update public.usage_processing_issues set attempts = attempts + 1, last_error = ''NO_BILLING_PERIOD: nothing was charged yet'',
               detail = detail || ''{"no_period": true}''::jsonb,   -- kept when another failure joins (patch 2 below)
               next_attempt_at = now() + make_interval(mins => least(240, 15 * power(2, least(attempts, 4))::int)),
               status = case when attempts >= 4 then ''escalated'' else status end,
               escalated_at = case when attempts >= 4 then coalesce(escalated_at, now()) else escalated_at end, updated_at = now()
         where id = i.id;
        if i.attempts >= 4 and i.status <> ''escalated'' then
          perform public.zella_platform_alert(''usage_processing_failed'', ''Usage could not be charged'',
            ''No billing period was found after 5 tries for '' || coalesce(i.detail ->> ''table'', ''calls'') || '' '' || coalesce(i.detail ->> ''id'', i.call_id::text, ''''),
            ''warning'', i.business_id, ''billing-no-period:'' || i.id);
        end if;
        continue;
      end if;
      -- "recorded" only when something was counted on this try. While the issue is open every message from 60 days
      -- before it opened is scanned, so nothing ages out; a message no longer found (no longer sent, or removed) after a
      -- try with no billing period was never charged, so it is closed as having none (never as recorded)
      update public.usage_processing_issues set status = ''resolved'', resolved_at = now(),
             resolution = case when not v_found and (i.last_error like ''NO_BILLING_PERIOD%'' or i.detail ->> ''no_period'' = ''true'')
                               then ''no_billing_period'' else ''recorded'' end,
             updated_at = now() where id = i.id;',
'and (x.created_at > i.created_at - interval ''60 days'' or coalesce(x.sent_at, x.created_at) > i.created_at - interval ''60 days''
                         or x.id::text = i.detail ->> ''id'' or coalesce(i.detail -> ''ids'', ''[]''::jsonb) ? x.id::text)
                    and not exists (select 1 from public.usage_charges u where u.idempotency_key = ''sms:'' || x.id)',
'and (x.created_at > i.created_at - interval ''60 days'' or coalesce(x.sent_at, x.created_at) > i.created_at - interval ''60 days''
                         or x.id::text = i.detail ->> ''id'' or coalesce(i.detail -> ''ids'', ''[]''::jsonb) ? x.id::text)
                    and not exists (select 1 from public.usage_charges u where u.idempotency_key = ''email:'' || x.id)'];
begin
  if to_regprocedure('public.zella_billing_retry_charges(integer)') is null then return; end if;
  select prosrc into s from pg_proc where oid = 'public.zella_billing_retry_charges(integer)'::regprocedure;
  if md5(s) = c_orig then return; end if;   -- not patched: nothing to undo
  -- everything else about the function (language, security definer, search_path, volatility, planner support, owner,
  -- grants): this
  -- patch changes none of it, so it must be exactly as the tested version has it, before and after
  select md5(concat_ws('|', p.prokind, l.lanname, p.prosecdef, p.proleakproof, p.proisstrict, p.proretset, p.provolatile,
           p.proparallel, p.procost, p.prorows, pg_get_function_arguments(p.oid), pg_get_function_result(p.oid),
           coalesce(array_to_string(p.proconfig, ','), ''), p.prosupport::regproc::text, pg_get_userbyid(p.proowner),
           coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')))
    into v_attrs from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'public.zella_billing_retry_charges(integer)'::regprocedure;
  if v_attrs <> c_attrs then
    raise exception 'VERSION_MISMATCH: zella_billing_retry_charges has other settings than the tested version (md5 %); nothing changed', v_attrs;
  end if;
  if md5(s) <> c_patched then
    raise exception 'VERSION_MISMATCH: zella_billing_retry_charges was changed after the patch (md5 %); review it by hand', md5(s);
  end if;
  d := pg_get_functiondef('public.zella_billing_retry_charges(integer)'::regprocedure);
  for k in reverse array_length(v_to, 1) .. 1 loop
    s := replace(s, v_to[k], v_from[k]); d := replace(d, v_to[k], v_from[k]);
  end loop;
  if md5(s) <> c_orig then raise exception 'VERSION_MISMATCH: the restored body is not the original (md5 %)', md5(s); end if;
  execute d;
  -- the body now in place is exactly the expected one (its settings are kept by create or replace)
  if (select md5(prosrc) from pg_proc where oid = 'public.zella_billing_retry_charges(integer)'::regprocedure) <> c_orig then
    raise exception 'VERSION_MISMATCH: the function in place is not the expected one after the change';
  end if;
end $$;

-- 2. zella_usage_open_issue back exactly as sql/zella_call_usage.sql made it. The message ids the patch kept on open
-- issues (detail.ids) stay on them as history; the old function and the old retry ignore them.
do $$
declare d text; s text; v_attrs text;
  c_fn constant regprocedure := to_regprocedure('public.zella_usage_open_issue(uuid,uuid,text,text,jsonb)');
  c_orig constant text := '8ff7aa0b82dcefc288454fab7b01c2b7';      -- md5(prosrc) as sql/zella_call_usage.sql made it
  c_patched constant text := '553c3596bf1c26d840182e1f7e54718a';                       -- md5(prosrc) after this patch
  c_attrs constant text := 'e938fad6cb9bf0f08441c0a1b0b3e505';     -- md5 of its other settings; the same before and after
  v_from constant text := $t$detail = excluded.detail, updated_at = now();$t$;
  v_to constant text := $t$detail = excluded.detail || case when usage_processing_issues.detail ? 'id' or usage_processing_issues.detail ? 'ids'
           then jsonb_build_object('ids', (select jsonb_agg(distinct v) from jsonb_array_elements_text(coalesce(usage_processing_issues.detail -> 'ids', '[]'::jsonb)
             || coalesce(usage_processing_issues.detail -> 'id', '[]'::jsonb) || coalesce(excluded.detail -> 'id', '[]'::jsonb)) v))
           else '{}'::jsonb end
         || case when usage_processing_issues.detail ? 'no_period' then jsonb_build_object('no_period', usage_processing_issues.detail -> 'no_period')
           else '{}'::jsonb end,   /* zella_billing_retry_escalation: every message named on the issue, and a no-period try, are kept */
         updated_at = now();$t$;
begin
  if c_fn is null then return; end if;
  select prosrc into s from pg_proc where oid = c_fn;
  if md5(s) = c_orig then return; end if;   -- not patched: nothing to undo
  select md5(concat_ws('|', p.prokind, l.lanname, p.prosecdef, p.proleakproof, p.proisstrict, p.proretset, p.provolatile,
           p.proparallel, p.procost, p.prorows, pg_get_function_arguments(p.oid), pg_get_function_result(p.oid),
           coalesce(array_to_string(p.proconfig, ','), ''), p.prosupport::regproc::text, pg_get_userbyid(p.proowner),
           coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')))
    into v_attrs from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = c_fn;
  if v_attrs <> c_attrs then
    raise exception 'VERSION_MISMATCH: zella_usage_open_issue has other settings than the tested version (md5 %); nothing changed', v_attrs;
  end if;
  if md5(s) <> c_patched then
    raise exception 'VERSION_MISMATCH: zella_usage_open_issue was changed after the patch (md5 %); review it by hand', md5(s);
  end if;
  s := replace(s, v_to, v_from); d := replace(pg_get_functiondef(c_fn), v_to, v_from);
  if md5(s) <> c_orig then raise exception 'VERSION_MISMATCH: the restored zella_usage_open_issue is not the original (md5 %)', md5(s); end if;
  execute d;
  if (select md5(prosrc) from pg_proc where oid = c_fn) <> c_orig then
    raise exception 'VERSION_MISMATCH: zella_usage_open_issue in place is not the expected one after the change';
  end if;
end $$;
commit;
