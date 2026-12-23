-- Zella Voice: staff reading one business's calls, messages or runs leaves an audit entry (tenant isolation audit F-19; TEN-6, SUP-1).
-- WHY: these admin lists check a permission but kept no record of who looked. (The other half of F-19, a customer's full email
--   address in zella_admin_messages, is already closed on production: the address is masked.)
-- WHAT IT CHANGES: zella_admin_calls, zella_admin_messages, zella_admin_runs, zella_admin_automations, zella_admin_platform_emails and
--   zella_admin_call_usage call zella_admin_note_read() (new) after their permission check. It writes one audit entry,
--   platform.business_data_viewed, when the read names one business, or searches calls or messages by a person's number or
--   email (then with no business unless one is named). At most one per person, business, list and search a day (UTC), however often
--   they open it.
--   The number or email searched for is never written. The six become volatile, which PostgREST needs for a write; their
--   answers, arguments and grants are the same.
--   zella_security_log, the business's own log for its owner and admins, shows them as Zella Voice's, without the staff member's email,
--   with the list's name: the screen says "Zella Voice viewed your calls". Our own audit log names the person.
-- VERSION GUARD (DB-3): production's versions or this file's; originals in zella_function_archive. Read committed,
--   zella_schema_change lock, safe to run twice (DB-2).
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/run.sh (F-19). Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_admin_reads_audited_rollback.sql (exact; audit entries already written stay). DEPLOY: with the owner's approval (NN-4).
--   Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
-- the new functions: absent, or exactly this file's
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_admin_note_read(uuid,text,text)', 'c5e7aa5a32c7f80de024b5c68630a738')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', e.sig;
    end if;
  end loop;
end $do$;
create or replace function public.zella_admin_note_read(p_business uuid, p_view text, p_search text default null) returns void
language plpgsql security definer set search_path to 'public' as $function$
declare v_kind text := case when p_search like '%@%' then 'email' when length(regexp_replace(coalesce(p_search, ''), '\D', '', 'g')) >= 4 then 'number' end;
begin
  -- one entry per person, business, list and search a day: pages, refreshes and the day's other visits add nothing new. What was
  -- searched for is never kept, only that it was a number or an email (PRV-7)
  if p_business is null and v_kind is null then return; end if;
  if not public.zella_rate_limit(concat_ws(':', 'staff_read', auth.uid(), p_business, p_view, md5(case when v_kind is not null then lower(trim(p_search)) end)), 1, 86400) then return; end if;
  perform public.zella_admin_audit('platform.business_data_viewed', 'business', p_business, p_business, null,
    jsonb_strip_nulls(jsonb_build_object('view', p_view, 'searched_by', v_kind)));
end $function$;
revoke all on function public.zella_admin_note_read(uuid,text,text) from public, anon, authenticated, service_role;
do $do$
declare e record; d text; v_live text; v_skip boolean := false;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
    (1, 'public.zella_admin_calls(timestamp with time zone,timestamp with time zone,uuid,text,text,text,boolean,text,integer,integer,text)', '225877eacb139d05f7414f64482bff56', 'e4e14782e13c4b79110b5cd3fc840155', true, false,
     $o$
 STABLE SECURITY DEFINER
$o$,
     $n$
 SECURITY DEFINER
$n$),
    (2, 'public.zella_admin_calls(timestamp with time zone,timestamp with time zone,uuid,text,text,text,boolean,text,integer,integer,text)', '225877eacb139d05f7414f64482bff56', 'e4e14782e13c4b79110b5cd3fc840155', false, true,
     $o$  perform public.zella_admin_require('businesses.view');
$o$,
     $n$  perform public.zella_admin_require('businesses.view');
  perform public.zella_admin_note_read(p_business, 'calls', p_q);   /* zella_admin_reads_audited: TEN-6 */
$n$),
    (3, 'public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)', '635312e6c2838ac061b2db52b80e503a', '3773002b9b48fc2ad82f884c474b263b', true, false,
     $o$
 STABLE SECURITY DEFINER
$o$,
     $n$
 SECURITY DEFINER
$n$),
    (4, 'public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)', '635312e6c2838ac061b2db52b80e503a', '3773002b9b48fc2ad82f884c474b263b', false, true,
     $o$  perform public.zella_admin_require('businesses.view');
$o$,
     $n$  perform public.zella_admin_require('businesses.view');
  perform public.zella_admin_note_read(p_business, 'messages', p_q);   /* zella_admin_reads_audited: TEN-6 */
$n$),
    (5, 'public.zella_admin_runs(text,uuid,text,timestamp with time zone,timestamp with time zone,integer,integer)', '342c84f42d4e7df997abe5f5f3f0da97', 'f7aa984d820daf5435fa37eb3bdd31b1', true, false,
     $o$
 STABLE SECURITY DEFINER
$o$,
     $n$
 SECURITY DEFINER
$n$),
    (6, 'public.zella_admin_runs(text,uuid,text,timestamp with time zone,timestamp with time zone,integer,integer)', '342c84f42d4e7df997abe5f5f3f0da97', 'f7aa984d820daf5435fa37eb3bdd31b1', false, true,
     $o$  perform public.zella_admin_require('businesses.view');
$o$,
     $n$  perform public.zella_admin_require('businesses.view');
  perform public.zella_admin_note_read(p_business, 'automation_runs', null);   /* zella_admin_reads_audited: TEN-6 */
$n$),
    (7, 'public.zella_admin_automations(text,text,text,uuid,uuid,integer,integer)', 'f02b02915d6f7ab29390fd83c45ca302', '12808f65cf64146e5e900ab1893454d4', true, false,
     $o$
 STABLE SECURITY DEFINER
$o$,
     $n$
 SECURITY DEFINER
$n$),
    (8, 'public.zella_admin_automations(text,text,text,uuid,uuid,integer,integer)', 'f02b02915d6f7ab29390fd83c45ca302', '12808f65cf64146e5e900ab1893454d4', false, true,
     $o$  perform public.zella_admin_require('businesses.view');
$o$,
     $n$  perform public.zella_admin_require('businesses.view');
  perform public.zella_admin_note_read(p_business, 'automations', null);   /* zella_admin_reads_audited: TEN-6 */
$n$),
    (9, 'public.zella_admin_platform_emails(uuid,text,text,integer,integer)', '83be11c0f0e2935395839f0cb27239d8', 'b6c7961db069c6abad2f6b81a8425607', true, false,
     $o$
 STABLE SECURITY DEFINER
$o$,
     $n$
 SECURITY DEFINER
$n$),
    (10, 'public.zella_admin_platform_emails(uuid,text,text,integer,integer)', '83be11c0f0e2935395839f0cb27239d8', 'b6c7961db069c6abad2f6b81a8425607', false, true,
     $o$  perform public.zella_admin_require('businesses.view');
$o$,
     $n$  perform public.zella_admin_require('businesses.view');
  perform public.zella_admin_note_read(p_business, 'platform_emails', null);   /* zella_admin_reads_audited: TEN-6 */
$n$),
    (11, 'public.zella_admin_call_usage(uuid,timestamp with time zone,timestamp with time zone,integer,integer)', '748780f7bed91975918f533968009e11', 'fd0d8f36034c9dd2545087a85bfddb2c', true, false,
     $o$
 STABLE SECURITY DEFINER
$o$,
     $n$
 SECURITY DEFINER
$n$),
    (12, 'public.zella_admin_call_usage(uuid,timestamp with time zone,timestamp with time zone,integer,integer)', '748780f7bed91975918f533968009e11', 'fd0d8f36034c9dd2545087a85bfddb2c', false, true,
     $o$  if not public.zella_admin_can('billing.view') then raise exception 'NOT_ALLOWED'; end if;
$o$,
     $n$  if not public.zella_admin_can('billing.view') then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_admin_note_read(p_business_id, 'call_usage', null);   /* zella_admin_reads_audited: TEN-6 */
$n$),
    (13, 'public.zella_security_log(uuid,integer,timestamp with time zone)', 'ac7e2be9c71daec569586269d39a92d3', 'e4fcfaf76e290c84668320badd06680c', true, true,
     $o$coalesce((select u.email from auth.users u where u.id = a.user_id), 'Zella Voice'))$o$,
     $n$case when a.action = 'platform.business_data_viewed' then 'Zella Voice'   /* zella_admin_reads_audited: the team, never a staff member's own email */
               else coalesce((select u.email from auth.users u where u.id = a.user_id), 'Zella Voice') end,
      'view', case when a.action = 'platform.business_data_viewed' then a.new_data ->> 'view' end)$n$)) v(n, sig, base, want, first, last, o, w) order by n loop
    if e.first then
      if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
      d := pg_get_functiondef(e.sig::regprocedure);
      v_live := md5(d);
      v_skip := v_live = e.want;   -- already this file's
      if not v_skip then
        if v_live <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, v_live; end if;
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_admin_reads_audited', e.sig, d, v_live)
        on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
      end if;
    end if;
    continue when v_skip;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    d := replace(d, e.o, e.w);
    if e.last then
      execute d;
      if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'PATCH_FAILED: %', e.sig; end if;
    end if;
  end loop;
end $do$;
commit;
