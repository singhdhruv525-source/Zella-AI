-- A charge that found no billing period is never closed silently (patch to zella_billing_retry_charges, from
-- sql/zella_billing_allowances.sql, applied to production on 14 Nov 2026).
-- Before: when the hourly retry found no billing period for usage, it tried 5 times and then closed the issue as
-- "no_billing_period". Nothing was charged, nobody was told, and it was never tried again, so a period that opened
-- later never got that usage.
-- Now:
--   * the issue is never resolved while nothing was charged. Each try waits longer (as before); after 5 tries the
--     issue is escalated once, with one platform alert (as other usage issues are, sql/zella_call_usage.sql), and it is
--     still tried on the same growing wait, so a period that opens later gets the charge. Every charge is idempotent.
--     The no-period branch updates the issue directly instead of raising, so the escalation and the alert are kept.
--   * a message issue is resolved as "recorded" only when a message was actually found and counted on that try. A
--     message older than the 60 day scan, found on no try, is resolved as "no_billing_period" (it was escalated and
--     alerted before it aged out), never as "recorded".
-- Guarded by fingerprint: the function's body must be exactly the version this file patches (or exactly the patched
-- version, then nothing is done); any other version is refused and nothing changes. Safe to run twice. Server only,
-- like before (no grant changes).
-- Rollback: sql/rollback/zella_billing_retry_escalation_rollback.sql (exact reverse, same fingerprints).
-- Needs the owner's approval before it is applied to production.
begin;
do $$
declare d text; s text; k int;
  c_orig constant text := 'd0fc219a05914b635c0d8234c1688e41';      -- md5(prosrc) of the function as sql/zella_billing_allowances.sql made it
  c_patched constant text := '1b3acb02d75fb5cc7a169baf93553b77'; -- md5(prosrc) after this patch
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
             resolution = case when v_none then ''no_billing_period'' else ''recorded'' end, updated_at = now() where id = i.id;'];
  v_to text[] := array[
'declare i record; n integer := 0; m record; r jsonb; v_kind text; v_none boolean; v_found boolean;   /* zella_billing_retry_escalation */',
'      v_none := false;   -- set when a charge found no billing period: nothing was charged, so it is not "recorded"
      v_found := false;  -- set when this try found the call, or a message, to count',
'        v_none := r ->> ''result'' = ''not_configured''; v_found := true;',
'          v_none := v_none or r ->> ''result'' = ''not_configured''; v_found := true;',
'      -- no billing period yet (it may still open): nothing was charged, so the issue is never resolved. It is tried
      -- again on the growing wait; after 5 tries it is escalated once with a platform alert, and it is still tried, so
      -- a period that opens later gets the charge. No exception here, so the escalation and the alert are kept (every
      -- charge above is idempotent).
      if v_none then
        update public.usage_processing_issues set attempts = attempts + 1, last_error = ''NO_BILLING_PERIOD: nothing was charged yet'',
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
      -- "recorded" only when something was counted on this try; a message that aged out of the 60 day scan while it
      -- had no billing period was never charged, so it is closed as having none (it was escalated and alerted)
      update public.usage_processing_issues set status = ''resolved'', resolved_at = now(),
             resolution = case when not v_found and i.last_error like ''NO_BILLING_PERIOD%'' then ''no_billing_period'' else ''recorded'' end,
             updated_at = now() where id = i.id;'];
begin
  if to_regprocedure('public.zella_billing_retry_charges(integer)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: a function this file needs is missing (apply sql/zella_billing_allowances.sql first)';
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
end $$;
commit;
