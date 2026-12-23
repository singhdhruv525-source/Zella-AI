-- Exact rollback of sql/zella_invitation_keeps_role.sql: both functions back from zella_function_archive (ROLLBACK_DRIFT when one changed since). After it
-- the F-23 gap is back. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare e record; a record; v_live text;
begin
  for e in select * from (values
      ('public.zella_invite_staff(uuid,text,text,text)', '8b480d541fd8029546b18ce828bdd688', '81c3bb25200248554758125556f57ad0'),
      ('public.zella_accept_staff_invitations_v2()', 'c448d01ee3f05993abc1bb5473594b1e', '205dcae8f464882c9d41c3b21ac027aa')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_invitation_keeps_role' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_invitation_keeps_role';
end $do$;
commit;
