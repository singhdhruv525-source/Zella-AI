-- A charge that found no billing period is never closed silently (patch to zella_billing_retry_charges, from
-- sql/zella_billing_allowances.sql, applied to production on 14 Nov 2026).
-- Before: when the hourly retry found no billing period for usage, it tried 5 times and then closed the issue as
-- "no_billing_period". Nothing was charged, nobody was told, and it was never tried again, so a period that opened
-- later never got that usage.
-- Now:
--   * the issue is never resolved while nothing was charged. Each try waits longer (as before); after 5 tries the
--     issue is escalated once, with one platform alert (as other usage issues are, sql/zella_call_usage.sql), and it is
--     still tried on the same growing wait, so the charge is made once a billing period covering the usage's time exists. Every charge is idempotent.
--     The no-period branch updates the issue directly instead of raising, so the escalation and the alert are kept.
--   * one open issue stands for every uncounted message of its business. While it is open, the scan reaches back 60
--     days from when it opened (not from now), by when a message was created or sent (a message's charge fails when
--     it is sent), and always includes every message named on it (kept in detail.ids by the second patch below, to
--     zella_usage_open_issue, which used to replace the named message when another failure joined), so an uncharged message
--     never ages out of the retry: an old one with no period keeps the issue open even when a newer one is counted.
--   * an issue is resolved as "recorded" only when every message found was counted. After a try with no billing
--     period, a try that finds nothing left (the message is no longer sent, or was removed) closes it as
--     "no_billing_period", never as "recorded".
-- Guarded by fingerprint: the function's body, and its other settings (security definer, search_path, volatility, planner support,
-- owner, grants), must be exactly the version this file patches (or exactly the patched version, then nothing is
-- done); any other version is refused and nothing changes. Safe to run twice. Server only, like before (no grant
-- changes). Before production, confirm the fingerprints there match (c_orig and c_attrs, for both functions).
-- Rollback: sql/rollback/zella_billing_retry_escalation_rollback.sql (exact reverse, same fingerprints).
-- Needs the owner's approval before it is applied to production.
begin;
-- apply and rollback never run at the same time, so both functions always end at the same version
select pg_advisory_xact_lock(hashtext('zella_billing_retry_escalation'));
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
  if to_regprocedure('public.zella_billing_retry_charges(integer)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: a function this file needs is missing (apply sql/zella_billing_allowances.sql first)';
  end if;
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
  select prosrc into s from pg_proc where oid = 'public.zella_billing_retry_charges(integer)'::regprocedure;
  if md5(s) = c_patched then raise notice 'zella_billing_retry_charges: already patched'; return; end if;
  if md5(s) <> c_orig then
    raise exception 'VERSION_MISMATCH: zella_billing_retry_charges is not the version this file patches (md5 %); nothing changed', md5(s);
  end if;
  d := pg_get_functiondef('public.zella_billing_retry_charges(integer)'::regprocedure);
  for k in 1 .. array_length(v_from, 1) loop
    if (length(s) - length(replace(s, v_from[k], ''))) / length(v_from[k]) <> 1 then
      raise exception 'VERSION_MISMATCH: patch point % is not exactly once in zella_billing_retry_charges', k;
    end if;
    s := replace(s, v_from[k], v_to[k]); d := replace(d, v_from[k], v_to[k]);
  end loop;
  if md5(s) <> c_patched then raise exception 'VERSION_MISMATCH: the patched body is not the tested one (md5 %)', md5(s); end if;
  execute d;
  -- the body now in place is exactly the expected one (its settings are kept by create or replace)
  if (select md5(prosrc) from pg_proc where oid = 'public.zella_billing_retry_charges(integer)'::regprocedure) <> c_patched then
    raise exception 'VERSION_MISMATCH: the function in place is not the expected one after the change';
  end if;
end $$;

-- 2. zella_usage_open_issue (sql/zella_call_usage.sql): when another failure joins an open issue it replaced the issue's
-- detail, so the message named before was lost. Now every message named on the issue is kept in detail.ids, and the
-- retry above always scans those, whatever their dates; a try that found no billing period (detail.no_period) is kept too. Nothing else about it changes. Same guards as above.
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
  if c_fn is null then raise exception 'VERSION_MISMATCH: zella_usage_open_issue is missing (apply sql/zella_call_usage.sql first)'; end if;
  select md5(concat_ws('|', p.prokind, l.lanname, p.prosecdef, p.proleakproof, p.proisstrict, p.proretset, p.provolatile,
           p.proparallel, p.procost, p.prorows, pg_get_function_arguments(p.oid), pg_get_function_result(p.oid),
           coalesce(array_to_string(p.proconfig, ','), ''), p.prosupport::regproc::text, pg_get_userbyid(p.proowner),
           coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')))
    into v_attrs from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = c_fn;
  if v_attrs <> c_attrs then
    raise exception 'VERSION_MISMATCH: zella_usage_open_issue has other settings than the tested version (md5 %); nothing changed', v_attrs;
  end if;
  select prosrc into s from pg_proc where oid = c_fn;
  if md5(s) = c_patched then raise notice 'zella_usage_open_issue: already patched'; return; end if;
  if md5(s) <> c_orig then
    raise exception 'VERSION_MISMATCH: zella_usage_open_issue is not the version this file patches (md5 %); nothing changed', md5(s);
  end if;
  if (length(s) - length(replace(s, v_from, ''))) / length(v_from) <> 1 then
    raise exception 'VERSION_MISMATCH: the patch point is not exactly once in zella_usage_open_issue';
  end if;
  s := replace(s, v_from, v_to); d := replace(pg_get_functiondef(c_fn), v_from, v_to);
  if md5(s) <> c_patched then raise exception 'VERSION_MISMATCH: the patched zella_usage_open_issue is not the tested one (md5 %)', md5(s); end if;
  execute d;
  if (select md5(prosrc) from pg_proc where oid = c_fn) <> c_patched then
    raise exception 'VERSION_MISMATCH: zella_usage_open_issue in place is not the expected one after the change';
  end if;
end $$;
commit;
