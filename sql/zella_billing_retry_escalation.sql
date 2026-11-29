-- A charge that found no billing period is never closed silently (patch to zella_billing_retry_charges, from
-- sql/zella_billing_allowances.sql, applied to production on 14 Nov 2026).
-- Before: when the hourly retry found no billing period for usage, it tried 5 times and then closed the issue as
-- "no_billing_period". Nothing was charged, nobody was told, and it was never tried again, so a period that opened
-- later never got that usage.
-- Now: the issue is never resolved while nothing was charged. Each try waits longer (as before); after 5 tries the issue
-- is escalated once, with one platform alert (as other usage issues are, sql/zella_call_usage.sql), and it is still
-- tried on the same growing wait, so a period that opens later gets the charge. Every charge it makes is idempotent.
-- The no-period branch updates the issue directly instead of raising, so the escalation and the alert are not rolled
-- back.
-- Guarded: the exact text this file replaces must be in the live function (or the patch must already be there);
-- otherwise it refuses and changes nothing. Safe to run twice. Server only, like before (no grant changes).
-- Rollback: sql/rollback/zella_billing_retry_escalation_rollback.sql (exact reverse).
-- Needs the owner's approval before it is applied to production.
begin;
do $$
declare d text;
  v_old text := '      -- no billing period yet (it may still open): keep the issue and try again; after 5 tries it is closed as
      -- having no billing period, never as recorded, so nothing claims a charge that did not happen
      if v_none and i.attempts < 4 then
        raise exception ''NO_BILLING_PERIOD: nothing was charged yet'';
      end if;
      update public.usage_processing_issues set status = ''resolved'', resolved_at = now(),
             resolution = case when v_none then ''no_billing_period'' else ''recorded'' end, updated_at = now() where id = i.id;';
  v_new text := '      -- no billing period yet (it may still open): nothing was charged, so the issue is never resolved.   /* zella_billing_retry_escalation */
      -- It is tried again on the growing wait; after 5 tries it is escalated once with a platform alert, and it is
      -- still tried, so a period that opens later gets the charge. No exception here, so the escalation and the
      -- alert are kept (every charge above is idempotent).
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
      update public.usage_processing_issues set status = ''resolved'', resolved_at = now(), resolution = ''recorded'', updated_at = now() where id = i.id;';
begin
  if to_regprocedure('public.zella_billing_retry_charges(integer)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: a function this file needs is missing (apply sql/zella_billing_allowances.sql first)';
  end if;
  d := pg_get_functiondef('public.zella_billing_retry_charges(integer)'::regprocedure);
  if position('zella_billing_retry_escalation' in d) > 0 then
    if position(v_new in d) = 0 then raise exception 'VERSION_MISMATCH: zella_billing_retry_charges was changed after this patch; review it by hand'; end if;
    raise notice 'zella_billing_retry_charges: already patched';
  elsif position(v_old in d) = 0 then
    raise exception 'VERSION_MISMATCH: zella_billing_retry_charges is not the version this file patches; nothing changed';
  else
    execute replace(d, v_old, v_new);
  end if;
end $$;
commit;
