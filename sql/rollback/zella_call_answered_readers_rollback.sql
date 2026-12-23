-- Zella Voice: undo sql/zella_call_answered_readers.sql exactly (DB-4, NN-10): every edited function goes back byte for
-- byte from zella_call_answered_readers_record; calls_view is made again with its earlier text (a view can't lose a
-- column in place), with its options, grants and comment, and zella_call_row (whose argument is the view's row) is made
-- again exactly with its grants; signed-in users lose execute on the definition and its line. No data changes.
-- Refuses, changing nothing (ROLLBACK_DRIFT), when anything this file changed has changed since. Safe to run twice.
-- Read committed, under the zella_schema_change lock. Run before sql/rollback/zella_call_answered_rollback.sql.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $w$ begin
  if to_regclass('public.zella_call_answered_readers_record') is null then return; end if;
  execute $u$do $unpatch$
declare r public.zella_call_answered_readers_record; f regprocedure; g regprocedure; d text; x jsonb; m text; acl aclitem[]; a record;
begin
  for r in select * from public.zella_call_answered_readers_record where kind = 'function' order by seq desc loop
    f := to_regprocedure(coalesce(r.saved ->> 'new_fn', r.name));
    if f is null then raise exception 'ROLLBACK_DRIFT: % is missing; nothing was changed', r.name; end if;
    d := pg_get_functiondef(f); m := md5(d);
    if m <> r.after_md5 then raise exception 'ROLLBACK_DRIFT: % has changed since this migration (%); nothing was changed', r.name, m; end if;
    for x in select v from jsonb_array_elements(r.edits) with ordinality as a(v, i) order by i desc loop
      d := replace(d, x ->> 1, x ->> 0);
    end loop;
    if r.saved ? 'new_fn' then   -- the earlier signature comes back with the grants the new one had
      select proacl into acl from pg_proc where oid = f;
      execute format('drop function %s', f);
      execute d;
      g := to_regprocedure(r.name);
      if g is null then raise exception 'ROLLBACK_DRIFT: % was not made again', r.name; end if;
      -- the earlier signature: its grants exactly as they were (a new function may get default grants first, so all are revoked)
      execute format('revoke all on function %s from public, anon, authenticated, service_role', g);
      for a in select (aclexplode(acl)).* loop
        if a.grantee <> (select proowner from pg_proc where oid = g) then
          execute format('grant %s on function %s to %s', a.privilege_type, g, case when a.grantee = 0 then 'public' else quote_ident(a.grantee::regrole::text) end);
        end if;
      end loop;
    else
      execute d; g := f;
    end if;
    if md5(pg_get_functiondef(g)) <> r.before_md5 then raise exception 'ROLLBACK_DRIFT: % did not come back exactly', r.name; end if;
    delete from public.zella_call_answered_readers_record where seq = r.seq;
  end loop;
end $unpatch$;
$u$;
end $w$;
do $w$ begin
  if to_regclass('public.zella_call_answered_readers_record') is null then return; end if;
  execute $u$do $v$
declare r public.zella_call_answered_readers_record; m text; vopts text[]; vacl aclitem[]; vcomment text; rowdef text; rowacl aclitem[]; a record;
begin
  perform set_config('search_path', 'public', true);
  select * into r from public.zella_call_answered_readers_record where name = 'public.calls_view';
  if not found then return; end if;
  m := md5(pg_get_viewdef('public.calls_view'::regclass));
  if m <> r.after_md5 then raise exception 'ROLLBACK_DRIFT: calls_view has changed since this migration (%); nothing was changed', m; end if;
  -- a view can't lose a column in place: it is made again with its earlier text, keeping its options, grants and comment,
  -- and zella_call_row (the one function whose argument is the view's row) is made again exactly, with its grants
  if exists (select 1 from pg_depend d where d.refobjid in ('public.calls_view'::regclass, (select reltype from pg_class where oid = 'public.calls_view'::regclass))
               and d.deptype = 'n' and not (d.classid = 'pg_proc'::regclass and d.objid = to_regprocedure('public.zella_call_row(calls_view)'))
               and d.classid <> 'pg_rewrite'::regclass) then
    raise exception 'ROLLBACK_DRIFT: something other than zella_call_row depends on calls_view now; nothing was changed';
  end if;
  select reloptions, relacl, obj_description(oid, 'pg_class') into vopts, vacl, vcomment from pg_class where oid = 'public.calls_view'::regclass;
  rowdef := pg_get_functiondef('public.zella_call_row(calls_view)'::regprocedure);
  select proacl into rowacl from pg_proc where oid = 'public.zella_call_row(calls_view)'::regprocedure;
  if md5(rowdef) <> '04c28e5f32a1c63229128c7116b07be2' then raise exception 'ROLLBACK_DRIFT: zella_call_row has changed; nothing was changed'; end if;
  drop function public.zella_call_row(calls_view);
  drop view public.calls_view;
  execute 'create view public.calls_view as ' || (r.saved ->> 'before');
  if vopts is not null then execute format('alter view public.calls_view set (%s)', array_to_string(vopts, ', ')); end if;
  revoke all on public.calls_view from public, anon, authenticated, service_role;
  for a in select (aclexplode(vacl)).* loop
    if a.grantee <> (select relowner from pg_class where oid = 'public.calls_view'::regclass) then
      execute format('grant %s on public.calls_view to %s', a.privilege_type, case when a.grantee = 0 then 'public' else quote_ident(a.grantee::regrole::text) end);
    end if;
  end loop;
  if vcomment is not null then execute format('comment on view public.calls_view is %L', vcomment); end if;
  execute rowdef;
  revoke all on function public.zella_call_row(calls_view) from public, anon, authenticated, service_role;
  for a in select (aclexplode(rowacl)).* loop
    if a.grantee <> (select proowner from pg_proc where oid = 'public.zella_call_row(calls_view)'::regprocedure) then
      execute format('grant %s on function public.zella_call_row(calls_view) to %s', a.privilege_type, case when a.grantee = 0 then 'public' else quote_ident(a.grantee::regrole::text) end);
    end if;
  end loop;
  if md5(pg_get_viewdef('public.calls_view'::regclass)) <> r.before_md5 or md5(pg_get_functiondef('public.zella_call_row(calls_view)'::regprocedure)) <> '04c28e5f32a1c63229128c7116b07be2'
     or (select relacl from pg_class where oid = 'public.calls_view'::regclass) is distinct from vacl
     or (select reloptions from pg_class where oid = 'public.calls_view'::regclass) is distinct from vopts
     or (select proacl from pg_proc where oid = 'public.zella_call_row(calls_view)'::regprocedure) is distinct from rowacl then
    raise exception 'ROLLBACK_DRIFT: calls_view or zella_call_row did not come back exactly';
  end if;
  delete from public.zella_call_answered_readers_record where seq = r.seq;
end $v$;
$u$;
end $w$;
do $$ begin
  if to_regprocedure('public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,boolean,integer)') is not null then
    revoke execute on function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, boolean, integer) from authenticated;
  end if;
  if to_regprocedure('public.zella_call_answered_min_seconds()') is not null then
    revoke execute on function public.zella_call_answered_min_seconds() from authenticated;
  end if;
end $$;
drop table if exists public.zella_call_answered_readers_record;
commit;
