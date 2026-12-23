-- Rollback of sql/zella_export_owner_delivery.sql (D-88): puts back production's zella_export_request exactly (md5
-- f47b159a55dbc664012efcc5f31a91d3) from zella_function_archive, and drops the functions and the storage policy the file
-- added. The two columns on business_export_jobs, and the table of link hashes (business_export_links), are dropped
-- only while nothing uses them; once an owner export was mailed or its pop-up closed, or a link was made, they stay
-- (no record is lost; DB-4). Emails already queued stay in the outbox.
-- After it, no one can open an export's files (the owner download goes; the admin download was removed by PR #258).
-- Safe to run twice. Refuses on drift (ROLLBACK_DRIFT). Run with sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';   -- every lock waits at most 2 seconds (AI-12)
do $$
declare
  sig constant text := 'public.zella_export_request(uuid,uuid,text)';
  prior text; cur text := md5(pg_get_functiondef(to_regprocedure(sig))); f record; d text;
begin
  select definition into prior from public.zella_function_archive where migration = 'zella_export_owner_delivery' and signature = sig;
  if prior is null and cur = 'f47b159a55dbc664012efcc5f31a91d3' then return; end if;   -- never applied, or rolled back
  if prior is null or md5(prior) <> 'f47b159a55dbc664012efcc5f31a91d3' or cur <> '885cf72b1ade7d6e5c97a9b49c13fc3d' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_export_owner_delivery.sql installed (md5 %)', sig, cur;
  end if;
  -- check everything before changing anything
  for f in select * from (values
    ('public.zella_export_link_mint(uuid,text)', 'de2b0399625443dc57c3a82f4adfb8f3'),
    ('public.zella_export_link_open(uuid,text)', '2000d3937a9c911aa0cfc7d51d29cf13'),
    ('public.zella_export_mail_owner(uuid,text,text,text)', 'bc066b6e282b0bd170b1ec21ea04a4fa'),
    ('public.zella_export_may_open(uuid)', '4d18e96082fa136c7390bc495fc0baea'),
    ('public.zella_export_object_ok(text)', '9675303ebf8f0f40f6429707b015ba89'),
    ('public.zella_export_unmailed(integer)', '5884ea490a06288073460ea22c5b92aa'),
    ('public.zella_owner_export_files(uuid)', 'ab1afca87589bbbc24b9caf90df45fdf'),
    ('public.zella_owner_export_request(uuid)', 'de2ab572bddd2db8b2f2d98031c9612a'),
    ('public.zella_owner_export_seen(uuid)', '54510370639e0dcce03665abef2d19c6'),
    ('public.zella_owner_exports(uuid)', '34f2533f474d85a5831c05305d6de835')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % changed since this migration', f.sig;
    end if;
  end loop;
  select pg_get_expr(polqual, polrelid) into d from pg_policy where polrelid = 'storage.objects'::regclass and polname = 'business_exports_owner_select';
  if d is not null and d <> '((bucket_id = ''business-exports''::text) AND zella_export_object_ok(name))' then
    raise exception 'ROLLBACK_DRIFT: business_exports_owner_select changed since this migration';
  end if;

  execute prior;
  drop policy if exists business_exports_owner_select on storage.objects;
  drop function if exists public.zella_owner_export_files(uuid);
  drop function if exists public.zella_owner_export_seen(uuid);
  drop function if exists public.zella_owner_exports(uuid);
  drop function if exists public.zella_owner_export_request(uuid);
  drop function if exists public.zella_export_mail_owner(uuid, text, text, text);
  drop function if exists public.zella_export_unmailed(integer);
  drop function if exists public.zella_export_object_ok(text);
  drop function if exists public.zella_export_may_open(uuid);
  drop function if exists public.zella_export_link_open(uuid, text);
  drop function if exists public.zella_export_link_mint(uuid, text);
  -- the link hashes: dropped only while there are none (an export link already mailed keeps its record)
  if to_regclass('public.business_export_links') is not null and not exists (select 1 from public.business_export_links) then
    drop table public.business_export_links;
  end if;
  if not exists (select 1 from public.business_export_jobs where owner_email_id is not null or owner_notice_seen_at is not null) then
    alter table public.business_export_jobs drop column if exists owner_email_id, drop column if exists owner_notice_seen_at;
    alter table public.platform_emails drop constraint if exists platform_emails_business_id_id_key;
  end if;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> 'f47b159a55dbc664012efcc5f31a91d3' then
    raise exception 'ROLLBACK_DRIFT: % did not return to production''s version', sig;
  end if;
  delete from public.zella_function_archive where migration = 'zella_export_owner_delivery' and signature = sig;
end $$;
-- the link table leaves zella_export_left_out's list again
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_left_out()');
  known constant jsonb := jsonb_build_object('99e1f67b5e74632b79600f036950ddb3', '5ccd91c7ae5c29c98d1f3147a3a3729c',
    '1f396ffce4e6d2db9559f41c7259276c', '54d8b9985e8ab4a8df3bd9e401f1c05b',
    '4e1474fad633b1a90b2790a0fc48496f', 'd9da95162b4eaafc473479e67ea216a1', '6f736a8eca7d1ac2428de9605f6f6222', '2eafec2a063e8797985d36dfe751f32b');
  d text; v text;
begin
  if to_regclass('public.business_export_links') is not null then return; end if;   -- kept with its records: it stays named
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_export_left_out() is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) x where x.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_export_left_out() is not a version this file was written for'; end if;
  d := replace(d, $o$'business_email_mailbox_links', 'business_export_links',$o$, $n$'business_email_mailbox_links',$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_export_left_out() definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_export_left_out() differs'; end if;
end $zdo$;
commit;
