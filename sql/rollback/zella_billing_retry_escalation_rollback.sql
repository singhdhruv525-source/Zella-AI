-- Undoes sql/zella_billing_retry_escalation.sql: puts zella_billing_retry_charges back exactly as
-- sql/zella_billing_allowances.sql left it. Guarded by the same fingerprints: it acts only when the function is exactly
-- the patched version, refuses if it was changed in any other way since, and does nothing if it is not patched. Safe to
-- run twice. Issues the patch escalated stay escalated (history is kept); the old function treats them like any other
-- unresolved issue. Platform alerts it raised are kept.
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
  if to_regprocedure('public.zella_billing_retry_charges(integer)') is null then return; end if;
  select prosrc into s from pg_proc where oid = 'public.zella_billing_retry_charges(integer)'::regprocedure;
  if md5(s) = c_orig then return; end if;   -- not patched: nothing to undo
  if md5(s) <> c_patched then
    raise exception 'VERSION_MISMATCH: zella_billing_retry_charges was changed after the patch (md5 %); review it by hand', md5(s);
  end if;
  d := pg_get_functiondef('public.zella_billing_retry_charges(integer)'::regprocedure);
  for k in reverse array_length(v_to, 1) .. 1 loop
    s := replace(s, v_to[k], v_from[k]); d := replace(d, v_to[k], v_from[k]);
  end loop;
  if md5(s) <> c_orig then raise exception 'VERSION_MISMATCH: the restored body is not the original (md5 %)', md5(s); end if;
  execute d;
end $$;
commit;
