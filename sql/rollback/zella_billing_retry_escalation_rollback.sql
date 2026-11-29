-- Undoes sql/zella_billing_retry_escalation.sql: puts zella_billing_retry_charges back exactly as
-- sql/zella_billing_allowances.sql left it (exact reverse of the patch; refuses if the function was changed
-- differently since). Safe to run twice. Issues it escalated stay escalated (history is kept); the old function treats
-- them like any other unresolved issue. Platform alerts it raised are kept.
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
  if to_regprocedure('public.zella_billing_retry_charges(integer)') is null then return; end if;
  d := pg_get_functiondef('public.zella_billing_retry_charges(integer)'::regprocedure);
  if position('zella_billing_retry_escalation' in d) = 0 then return; end if;   -- not patched: nothing to undo
  if position(v_new in d) = 0 then raise exception 'VERSION_MISMATCH: zella_billing_retry_charges was changed after the patch; review it by hand'; end if;
  execute replace(d, v_new, v_old);
end $$;
commit;
