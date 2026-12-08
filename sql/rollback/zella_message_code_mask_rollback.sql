-- Undoes sql/zella_message_code_mask.sql exactly: zella_customer_timeline, zella_export_customer_data and
-- zella_admin_message_detail come back from zella_function_archive (production's md5s) with their grants, and the views
-- sms_message_log and email_message_log and the helper zella_mask_booking_codes are dropped. No message rows change
-- (the migration never changed any). Each object must be the migration's version or already production's, otherwise
-- ROLLBACK_DRIFT and nothing changes. Safe to run twice. Roll the web app back first (its Inbox and Spam page read the
-- views). Run with sql/rollback/run.sh, with the owner's approval.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; h text; a text;
begin
  if to_regclass('public.sms_message_log') is not null and md5(pg_get_viewdef(to_regclass('public.sms_message_log'))) <> '22f06197821d72b35baa56b361b04a39' then
    raise exception 'ROLLBACK_DRIFT: sms_message_log has changed since the migration';
  end if;
  if to_regclass('public.email_message_log') is not null and md5(pg_get_viewdef(to_regclass('public.email_message_log'))) <> '8c76271bef53bd1ae30d1810cdbd6ba8' then
    raise exception 'ROLLBACK_DRIFT: email_message_log has changed since the migration';
  end if;
  if to_regprocedure('public.zella_mask_booking_codes(text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_mask_booking_codes(text)'))) <> '17a155436fe200aa38e027c2cc234942' then
    raise exception 'ROLLBACK_DRIFT: zella_mask_booking_codes(text) has changed since the migration';
  end if;
  for f in select * from (values
      ('public.zella_customer_timeline(uuid,uuid,integer)', '9bf10c8f87ed904f4cd783bbb2cd7939', '50474c644843f99f009704c922a482e5'),
      ('public.zella_export_customer_data(uuid,uuid)', '9cd0f01fcb8d814394d3070d76001c5c', '7a8465080a749ac93b98bfbe361a3cd7'),
      ('public.zella_admin_message_detail(text,uuid,boolean)', 'b50368af28d43198d519f69799705596', 'cab55531a0d6e395d60a19393008930b')) v(sig, prod, mine) loop
    h := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if h = f.prod then continue; end if;
    if h is distinct from f.mine then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', f.sig, h; end if;
    select definition into a from public.zella_function_archive where migration = 'zella_message_code_mask' and signature = f.sig;
    if a is null or md5(a) <> f.prod then raise exception 'ROLLBACK_DRIFT: the archived % is missing or changed', f.sig; end if;
    execute a;
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.prod then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', f.sig; end if;
  end loop;
  drop view if exists public.sms_message_log;
  drop view if exists public.email_message_log;
  drop function if exists public.zella_mask_booking_codes(text);
  delete from public.zella_function_archive where migration = 'zella_message_code_mask';
end $$;
commit;
