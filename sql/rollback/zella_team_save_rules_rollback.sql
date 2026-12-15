-- Undoes sql/zella_team_save_rules.sql exactly: the team save comes back from zella_function_archive (it no longer
-- names the refused person), and the staff rule's trigger and its two functions are dropped, so staff details are
-- checked by the edge function only again. It refuses (ROLLBACK_DRIFT, nothing undone) when the save or either rule
-- function is missing or changed after that file, and (ROLLBACK_ARCHIVE_MISSING, ROLLBACK_ARCHIVE_CHANGED) when the
-- archived save is gone or changed. No data is touched (rows saved under the rule stay as they are). Safe to run twice.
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
declare a record; v_now text; v_problem text; v_rules text;
begin
  v_now := md5(pg_get_functiondef(to_regprocedure('public.zella_setup_save_team(uuid, uuid, jsonb, jsonb)')));
  v_problem := md5(pg_get_functiondef(to_regprocedure('public.zella_staff_member_problem(text, text, text, text)')));
  v_rules := md5(pg_get_functiondef(to_regprocedure('public.zella_staff_member_rules()')));
  -- the rule's two functions are exactly this file's, or absent only while the save is still the version before it
  -- (the file not applied, or this rollback already run); a half installed rule is drift (CodeAnt on #840)
  if v_now is null or v_now not in ('a35631a984a4d95995a3470b5c9efa78', '6ead6f9643e113487ba7d2c1ed0a8eab')
     or (v_now = '6ead6f9643e113487ba7d2c1ed0a8eab' and (v_problem is null or v_rules is null))
     or coalesce(v_problem, '471bc105711ed78de2efe551e24ff4d6') <> '471bc105711ed78de2efe551e24ff4d6'
     or coalesce(v_rules, 'a6a2d32c565096403a3d24a41cb9a43d') <> 'a6a2d32c565096403a3d24a41cb9a43d' then
    raise exception 'ROLLBACK_DRIFT: the team save or the staff rule changed after zella_team_save_rules; nothing was undone';
  end if;
  if v_now = '6ead6f9643e113487ba7d2c1ed0a8eab' then
    select * into a from public.zella_function_archive where migration = 'zella_team_save_rules' and signature = 'public.zella_setup_save_team(uuid, uuid, jsonb, jsonb)';
    if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_setup_save_team is gone; nothing was undone'; end if;
    if md5(a.definition) <> a.definition_md5 or a.definition_md5 <> 'a35631a984a4d95995a3470b5c9efa78' then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived zella_setup_save_team changed; nothing was undone';
    end if;
    execute a.definition;
  end if;
  drop trigger if exists zella_staff_member_rules_trg on public.staff_members;
  drop function if exists public.zella_staff_member_rules();
  drop function if exists public.zella_staff_member_problem(text, text, text, text);
  delete from public.zella_function_archive where migration = 'zella_team_save_rules';
end $$;
commit;
