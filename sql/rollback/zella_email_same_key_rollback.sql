-- Rollback of sql/zella_email_same_key.sql, exact except for one table that stays when it was used: drops the five
-- functions it made, brings the four it replaced back from zella_function_archive, and drops admin_alert_email_sends
-- when it is empty (its rows are the record of what was sent, so a used table stays, server only and with its two step
-- policy: DB-4). Refuses, changing nothing: EMAIL_UNSURE while an email or an alert digest is between tries (its key
-- would be lost and it could go out twice); ROLLBACK_DRIFT when a function is neither that file's version nor the one
-- before, or the table's policy changed; ROLLBACK_ARCHIVE when an archived original is missing or altered. Roll the
-- four email workflows back first. Before sql/rollback/zella_text_unknown_rollback.sql. Read committed only, under the
-- zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare e record; a record; v_live text; v_open boolean;
begin
  -- no email starts a try between the check and the end: every table checked is locked
  lock table public.email_messages in share row exclusive mode;
  if exists (select 1 from public.email_messages where direction = 'outbound' and status = 'queued' and metadata ? 'send') then
    raise exception 'EMAIL_UNSURE: an email is between tries; wait for its answer or resolve it first';
  end if;
  if to_regclass('public.admin_alert_email_sends') is not null then
    execute 'lock table public.admin_alert_email_sends in share row exclusive mode';
    if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'admin_alert_email_sends' and policyname = 'zella_mfa_required'
         and permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}' and with_check is not distinct from qual
         and replace(qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)') then
      raise exception 'ROLLBACK_DRIFT: zella_mfa_required on admin_alert_email_sends changed since';
    end if;
    execute $q$select exists (select 1 from public.admin_alert_email_sends where status = 'sending')$q$ into v_open;
    if v_open then raise exception 'EMAIL_UNSURE: an alert digest is between tries; wait for its answer first'; end if;
  end if;
  for e in select * from (values
      ('public.zella_email_send_begin(uuid,jsonb)', '238773a803e6c5aad5e14b08830b1898'),
      ('public.zella_email_unsure(text,uuid,uuid,boolean,text,integer,uuid,text)', '6d346a7c8646fa32860fd22430ed30f3'),
      ('public.zella_admin_alert_email_begin(uuid[],jsonb,uuid)', '099585076771f38668d74d44083276fd'),
      ('public.zella_admin_alert_email_resume()', 'c43e02aa95c6702903dda1b7af0ad874'),
      ('public.zella_admin_alert_email_unsure(uuid,boolean,text,integer)', 'b71352be47953ba2837ac167002bfb47')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', e.sig;
    end if;
  end loop;
  for e in select * from (values
      ('public.zella_log_outbound_email(uuid,uuid,text,text,text,text,text,text,text,jsonb)', '3f878d87e3a4c13ee234b912b12f9e87', 'f87599969aa2f6d731eabceb3712707a'),
      ('public.zella_reminder_reconcile(uuid,boolean,text)', '87d1fed406bbe36449f643aa1652fef5', '77fc56a6de09db27ae4197ca2af19191'),
      ('public.zella_claim_admin_alert_email(integer)', '60b4fb93165486abed9b1aca95356308', '224ecd27748d6316b3902750ef74b8f6'),
      ('public.zella_finish_admin_alert_email(uuid[],boolean,text)', 'c7efc744412179636665dbf45ff1587c', 'ee9d36367f59fd7e7d69b78efd98b74f')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_email_same_key' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_email_same_key';
  if to_regclass('public.admin_alert_email_sends') is not null then
    execute 'select exists (select 1 from public.admin_alert_email_sends)' into v_open;
    if not v_open then execute 'drop table public.admin_alert_email_sends'; end if;
  end if;
end $$;
drop function if exists public.zella_email_send_begin(uuid,jsonb);
drop function if exists public.zella_email_unsure(text,uuid,uuid,boolean,text,integer,uuid,text);
drop function if exists public.zella_admin_alert_email_begin(uuid[],jsonb,uuid);
drop function if exists public.zella_admin_alert_email_resume();
drop function if exists public.zella_admin_alert_email_unsure(uuid,boolean,text,integer);
commit;
