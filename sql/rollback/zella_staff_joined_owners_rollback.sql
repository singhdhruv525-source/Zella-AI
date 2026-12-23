-- Exact rollback of sql/zella_staff_joined_owners.sql: the function back from zella_function_archive, to the version the file found
-- (ROLLBACK_DRIFT when it changed since). After it "joined your team" goes to the inviter again, a Zella Voice admin included. No
-- row changes. Safe to run twice. Before the rollback of sql/zella_invitation_keeps_role.sql.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare s constant text := 'public.zella_accept_staff_invitations_v2()'; pairs constant jsonb := '[["c448d01ee3f05993abc1bb5473594b1e", "5ef309c26bc363b845bc8b08413a750d"], ["205dcae8f464882c9d41c3b21ac027aa", "3b8b6574c1cfb14b0cd79dfcc13ab5ba"]]'; a record; v_live text;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  v_live := md5(pg_get_functiondef(s::regprocedure));
  select * into a from public.zella_function_archive where migration = 'zella_staff_joined_owners' and signature = s;
  if a.definition is null and exists (select 1 from jsonb_array_elements(pairs) p where p ->> 0 = v_live) then return; end if;   -- already rolled back
  if a.definition is null or md5(a.definition) <> a.definition_md5
     or not exists (select 1 from jsonb_array_elements(pairs) p where p ->> 0 = a.definition_md5 and p ->> 1 = v_live) then
    raise exception 'ROLLBACK_DRIFT: % or its archived original changed since (md5 %)', s, v_live;
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(s::regprocedure)) <> a.definition_md5 then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
  delete from public.zella_function_archive where migration = 'zella_staff_joined_owners';
end $do$;
commit;
