-- Undoes sql/zella_offer_approval_always.sql exactly: zella_offer_needs_approval and zella_offer_rule_save come back
-- from zella_function_archive (offers skip approval again below the approval_thresholds rule, and that rule can be
-- saved again), and every draft's needs_approval is worked out again by the restored function, as the old rule save
-- did. It refuses (ROLLBACK_DRIFT, nothing undone) when either function changed after that file, and
-- (ROLLBACK_ARCHIVE_MISSING, ROLLBACK_ARCHIVE_CHANGED) when an archived function is gone or changed. Safe to run twice.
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
declare a record; v_need text; v_save text; v_new boolean;
begin
  v_need := md5(pg_get_functiondef(to_regprocedure('public.zella_offer_needs_approval(offers)')));
  v_save := md5(pg_get_functiondef(to_regprocedure('public.zella_offer_rule_save(text,boolean,jsonb)')));
  -- a missing function is drift too: a null md5 would slip past the check below (CodeAnt on #865)
  if v_need is null or v_save is null then
    raise exception 'ROLLBACK_DRIFT: an offer approval function is missing; nothing was undone';
  end if;
  -- both are this file's, or both the versions before it (not applied, or already rolled back)
  if not ((v_need = 'b32eae6d8d47ff490ab3cde8dfb8cf8d' and v_save = '723462c2d54d2b2faeb339572f3a5d72')
       or (v_need = 'a5e1e55d97759d42e13ebbfeed3da1d6' and v_save = '2f287bffcd6fd0ed38ee2aecd6ebc66b')) then
    raise exception 'ROLLBACK_DRIFT: the offer approval functions changed after zella_offer_approval_always; nothing was undone';
  end if;
  v_new := v_need = 'b32eae6d8d47ff490ab3cde8dfb8cf8d';
  if v_new then
    for a in select * from public.zella_function_archive where migration = 'zella_offer_approval_always' loop
      if md5(a.definition) <> a.definition_md5 or a.definition_md5 not in ('a5e1e55d97759d42e13ebbfeed3da1d6', '2f287bffcd6fd0ed38ee2aecd6ebc66b') then
        raise exception 'ROLLBACK_ARCHIVE_CHANGED: an archived offer approval function changed; nothing was undone';
      end if;
    end loop;
    if (select count(*) from public.zella_function_archive where migration = 'zella_offer_approval_always') <> 2 then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: an archived offer approval function is gone; nothing was undone';
    end if;
    for a in select * from public.zella_function_archive where migration = 'zella_offer_approval_always' loop
      execute a.definition;
    end loop;
    update public.offers o set needs_approval = public.zella_offer_needs_approval(o) where o.status = 'draft';
  end if;
  delete from public.zella_function_archive where migration = 'zella_offer_approval_always';
end $$;
commit;
