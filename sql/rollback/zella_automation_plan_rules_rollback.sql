-- Undoes sql/zella_automation_plan_rules.sql exactly: the three replaced functions come back from zella_function_archive
-- (the setup save no longer checks timings and channels, the industry defaults no longer
-- look at the plan), and the plan trigger and the four new functions are dropped. It refuses (ROLLBACK_DRIFT, nothing
-- undone) when any of them, or the plan trigger, is missing or changed after that file, and (ROLLBACK_ARCHIVE_MISSING,
-- ROLLBACK_ARCHIVE_CHANGED) when an archived function is gone or changed. No data is touched. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record; a record; v_now text;
begin
  -- the replaced functions: this file's version (to undo) or the original (already undone), nothing else
  for f in select * from (values
      ('public.zella_apply_industry_automations(uuid)', '7faa67fef4a15ffaf0f3b40f6ce466bf', '8b5228bbae723b50ae170088ac263dc5'),
      ('public.zella_apply_industry_defaults(uuid)', 'f75f6089d784c610fa12f5615b58f0be', 'f7cd462ecd62fce9b783d9d54b68f587'),
      ('public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)', '34a812614a62d8b42f375dc23a498ec5', '5e44ac0ae90eeedf34bcb58748b1588f')) as x(sig, was, now) loop
    v_now := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if v_now is null or v_now not in (f.was, f.now) then
      raise exception 'ROLLBACK_DRIFT: % is missing or changed after zella_automation_plan_rules; nothing was undone', f.sig;
    end if;
  end loop;
  -- the new functions: this file's version or gone
  for f in select * from (values
      ('public.zella_automation_pack(uuid, text, text)', 'ea1cf4e1b2bd03d4d0ffdcc8efebca94'), ('public.zella_plan_includes_pack(uuid, text)', '63fca80e75b1ef6aa02c7d59e85099b7'),
      ('public.zella_automation_plan_guard()', '326479922bab73fb9664a23a7db28bfc'), ('public.zella_setup_automation_plan(uuid, uuid)', '230048b3d00da11cb334b934001e5a91')) as x(sig, now) loop
    v_now := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if v_now is not null and v_now <> f.now then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_automation_plan_rules; nothing was undone', f.sig;
    end if;
  end loop;
  -- the plan trigger: while the file's guard is there, exactly the file's trigger (before insert, or an update of status,
  -- name, trigger_type or business_id, for each row, always enabled), so a missing or changed one is drift too (CodeAnt on #846)
  if to_regprocedure('public.zella_automation_plan_guard()') is not null and not exists (
       select 1 from pg_trigger t
        where t.tgname = 'zella_automation_plan_trg' and t.tgrelid = 'public.automations'::regclass and not t.tgisinternal
          and t.tgfoid = to_regprocedure('public.zella_automation_plan_guard()') and t.tgtype = 23 and t.tgenabled = 'O' and t.tgqual is null
          and (select array_agg(c.attname::text order by c.attname) from pg_attribute c where c.attrelid = t.tgrelid and c.attnum = any (t.tgattr))
              = array['business_id', 'name', 'status', 'trigger_type']) then
    raise exception 'ROLLBACK_DRIFT: zella_automation_plan_trg is missing or changed after zella_automation_plan_rules; nothing was undone';
  end if;
  for f in select * from (values
      ('public.zella_apply_industry_automations(uuid)', '7faa67fef4a15ffaf0f3b40f6ce466bf', '8b5228bbae723b50ae170088ac263dc5'),
      ('public.zella_apply_industry_defaults(uuid)', 'f75f6089d784c610fa12f5615b58f0be', 'f7cd462ecd62fce9b783d9d54b68f587'),
      ('public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)', '34a812614a62d8b42f375dc23a498ec5', '5e44ac0ae90eeedf34bcb58748b1588f')) as x(sig, was, now) loop
    continue when md5(pg_get_functiondef(to_regprocedure(f.sig))) = f.was;   -- already undone
    select * into a from public.zella_function_archive where migration = 'zella_automation_plan_rules' and signature = f.sig;
    if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is gone; nothing was undone', f.sig; end if;
    if md5(a.definition) <> a.definition_md5 or a.definition_md5 <> f.was then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % changed; nothing was undone', f.sig;
    end if;
  end loop;
  for f in select * from (values ('public.zella_apply_industry_automations(uuid)'),
      ('public.zella_apply_industry_defaults(uuid)'), ('public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)')) as x(sig) loop
    select * into a from public.zella_function_archive where migration = 'zella_automation_plan_rules' and signature = f.sig;
    if found then execute a.definition; end if;
  end loop;
  drop trigger if exists zella_automation_plan_trg on public.automations;
  drop function if exists public.zella_automation_plan_guard();
  drop function if exists public.zella_setup_automation_plan(uuid, uuid);
  drop function if exists public.zella_plan_includes_pack(uuid, text);
  drop function if exists public.zella_automation_pack(uuid, text, text);
  delete from public.zella_function_archive where migration = 'zella_automation_plan_rules';
end $$;
commit;
