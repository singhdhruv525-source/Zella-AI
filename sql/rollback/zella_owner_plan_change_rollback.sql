-- Rollback of sql/zella_owner_plan_change.sql (DB-4, NN-10): restores zella_admin_platform_email_detail exactly, drops the
-- functions, triggers and row rule it made, the four columns it added to billing_plan_changes, and
-- plan_change_verifications. Exact: refuses (ROLLBACK_DRIFT) if a function it made differs from its version. Never
-- deletes data: refuses (ROLLBACK_HAS_DATA) while a verification exists or a change carries a link or verification, and
-- also while anything the next rollback (zella_plan_change_on_effect's) would refuse for exists, so both go or neither.
-- Roll the web app back first (it calls these functions). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; v_has boolean; a public.zella_function_archive;
  mine constant jsonb := '{
    "public.zella_admin_platform_email_detail(uuid)": "39eeef47063fc7ebc41e11457d794dc8",
    "public.zella_plan_code_mask(text)": "b9d7f1de80a1554b70cae469344c0ba2",
    "public.zella_plan_change_owner_contact(uuid,uuid)": "6194a44e736bf36ba34177c0d4f2cd45",
    "public.zella_plan_change_code_wipe(uuid)": "b32628ec29cdfc90ec0bfc4c125dc5f5",
    "public.zella_plan_change_codes_sweep(uuid)": "c354fb8af983411301dfec7a2664faa4",
    "public.zella_plan_change_email(uuid,uuid,text,text,text,text,text)": "3d125bf6b9ba01647163b175f81b6902",
    "public.zella_plan_change_text(uuid,uuid,uuid,text,text)": "6a613cea12bb8925c23ff93b07eae54c",
    "public.zella_plan_code_email_trg()": "ce7ab7030e315236f1573a5d2dcb7cb0",
    "public.zella_plan_code_sms_trg()": "b405b13ee1c20822126a2fc4d611fa18",
    "public.zella_plan_code_note_trg()": "8ae80132bf19fe371f9891b5f8fce114",
    "public.zella_owner_plan_options(uuid)": "abd446f665d21e0b17c47dfcbbc5eb1e",
    "public.zella_owner_plan_change_start(uuid,text)": "14cef55f189e5783c06fb55d5e578da1",
    "public.zella_owner_plan_change_pay(uuid,uuid,bigint)": "a65b0378f587d04bf71ad29c2a668f3b",
    "public.zella_owner_plan_change_refresh(uuid,uuid)": "d6acd44568c5a38333e292a87491d7c6",
    "public.zella_owner_plan_change_cancel(uuid,uuid)": "58ee1718d6a8bbb0a6a396f81505284b",
    "public.zella_admin_plan_change_caller(uuid)": "d7c39e1dc34f169ac11eb0e47ee07726",
    "public.zella_admin_plan_change_code_send(uuid,uuid,text,boolean)": "d891abdcc0487c96f1371c2e31c3ca7d",
    "public.zella_admin_plan_change_code_check(uuid,text)": "4991baf798ad3fe3e4a09832a2509367",
    "public.zella_admin_phone_plan_change_start(uuid,text)": "d4f346b1122fd1af4c7b0d44372dc513",
    "public.zella_admin_plan_change_send_link(uuid)": "db5f6311fd29472ac626d57b392df367",
    "public.zella_admin_plan_change_waiting(uuid)": "921d4c7c2322682eb03cdb4fa6252290",
    "public.zella_plan_change_link_refusal(billing_plan_changes)": "4cfee53f6ab387f06b39a575406b737f",
    "public.zella_admin_phone_plan_change_cancel(uuid,text)": "8644872987dcda43b47975a2d66b4be7"
  }';
begin
  if to_regclass('public.plan_change_verifications') is null then return; end if;   -- already rolled back
  for s in select jsonb_object_keys(mine) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_owner_plan_change.sql made', s;
    end if;
  end loop;
  lock table public.plan_change_verifications in access exclusive mode;
  lock table public.billing_plan_changes in share row exclusive mode;
  lock table public.business_plans in share row exclusive mode;
  select exists (select 1 from public.plan_change_verifications)
      or exists (select 1 from public.billing_plan_changes where verification_id is not null or links_sent > 0) into v_has;
  if v_has then raise exception 'ROLLBACK_HAS_DATA: plan change verifications exist; a person decides what to keep'; end if;
  -- CodeAnt on #811: the next rollback (sql/rollback/zella_plan_change_on_effect_rollback.sql) refuses while a change by
  -- tier, or a plan version this flow wrote, exists. Its check is made here too, before anything changes, so the two
  -- roll back together or not at all: never a release left half rolled back
  select exists (select 1 from public.billing_plan_changes where to_values is not null or to_plan_id is null or origin <> 'admin')
      or exists (select 1 from public.business_plans where idempotency_key like 'plan-change:%' or idempotency_key like 'plan-change-restore:%')
      or exists (select 1 from public.billing_stripe_links where local_kind = 'plan_change_price')
    into v_has;
  if v_has then raise exception 'ROLLBACK_HAS_DATA: plan changes made by tier exist (the next rollback would refuse); a person decides what to keep'; end if;
  -- CodeAnt on #811: the archived text runs only when it hashes to its own md5 and is production's version
  select * into a from public.zella_function_archive where migration = 'zella_owner_plan_change' and signature = 'public.zella_admin_platform_email_detail(uuid)';
  if a.signature is null or md5(a.definition) <> a.definition_md5 or a.definition_md5 <> '94b421aa140fc4c0642d6366b02b3c5d' then
    raise exception 'ROLLBACK_ARCHIVE_MISMATCH: the archived zella_admin_platform_email_detail is not production''s version';
  end if;
  execute a.definition;
  drop trigger if exists zella_plan_code_email on public.platform_emails;
  drop trigger if exists zella_plan_code_sms on public.sms_messages;
  drop trigger if exists zella_plan_code_note on public.staff_notifications;
  drop policy if exists platform_emails_no_plan_codes on public.platform_emails;
  for s in select jsonb_object_keys(mine) loop
    if s <> 'public.zella_admin_platform_email_detail(uuid)' and to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_owner_plan_change';
  alter table public.billing_plan_changes drop constraint if exists billing_plan_changes_verification_fkey;
  alter table public.billing_plan_changes drop constraint if exists billing_plan_changes_links_sent_check;
  drop index if exists public.billing_plan_changes_verification_idx;
  alter table public.billing_plan_changes drop column if exists verification_id, drop column if exists link_sent_at,
    drop column if exists link_sent_by, drop column if exists links_sent;
  drop table public.plan_change_verifications;
end $$;
commit;
