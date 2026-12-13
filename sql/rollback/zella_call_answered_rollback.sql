-- Zella Voice: undo sql/zella_call_answered.sql exactly (DB-4, NN-10). zella_reconcile_call and
-- zella_admin_industry_summary go back byte for byte from zella_call_answered_record (each checked against the md5 it
-- had before); the four new functions and the record table are dropped. calls.caller_spoke is KEPT on purpose: a
-- rollback never deletes recorded data (DB-4); unread, it changes nothing. Roll back
-- sql/zella_call_answered_readers.sql first. Refuses, changing nothing (ROLLBACK_DRIFT), when anything this file made or
-- changed has changed since, or another function still uses the definition. Safe to run twice. Read committed, under
-- the zella_schema_change lock. Verify: tests/call_answered/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare known constant jsonb := '{
    "public.zella_caller_spoke(jsonb)": "cc33639a6bcb82227456f8b78293b8a9",
    "public.zella_record_inbound_call(text,text,text,text,timestamp with time zone,timestamp with time zone,integer,text,text,text,text,boolean,boolean)": "d6eb6d396e2a2eda31ece25ec75a4afe",
    "public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,boolean,integer)": "d3aef629b704edd9e2f21718293c748f",
    "public.zella_call_answered_min_seconds()": "28c87da5228f78047a9130fa3fa6e655"
  }'; s text; users text;
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration; nothing was changed', s;
    end if;
  end loop;
  -- nothing but this file's own functions may still call the new ones (sql/zella_call_answered_readers.sql goes back first)
  select string_agg(p.oid::regprocedure::text, ', ') into users from pg_proc p
   where p.prosrc ~ '(zella_call_answered|zella_caller_spoke)' and p.pronamespace = 'public'::regnamespace
     and p.oid not in (select to_regprocedure(k) from jsonb_object_keys(known) k where to_regprocedure(k) is not null)
     and p.oid not in ('public.zella_reconcile_call(text,integer,jsonb)'::regprocedure, 'public.zella_admin_industry_summary()'::regprocedure);
  if users is not null then
    raise exception 'ROLLBACK_DRIFT: other functions still call the shared definition (%); roll them back first; nothing was changed', users;
  end if;
  if to_regclass('public.zella_call_answered_readers_record') is not null then
    raise exception 'ROLLBACK_DRIFT: roll back sql/zella_call_answered_readers.sql first; nothing was changed';
  end if;
end $$;

-- the reconcile path and the summary go back to their exact earlier versions (only if this file changed them)
do $w$ begin
  if to_regclass('public.zella_call_answered_record') is null then return; end if;
  execute $u$do $unpatch$
declare r public.zella_call_answered_record; f regprocedure; g regprocedure; d text; x jsonb; m text; acl aclitem[]; a record;
begin
  for r in select * from public.zella_call_answered_record where kind = 'function' order by seq desc loop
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
    delete from public.zella_call_answered_record where seq = r.seq;
  end loop;
end $unpatch$;
$u$;
end $w$;

drop function if exists public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, boolean, integer);
drop function if exists public.zella_call_answered_min_seconds();
drop function if exists public.zella_record_inbound_call(text, text, text, text, timestamptz, timestamptz, integer, text, text, text, text, boolean, boolean);
drop function if exists public.zella_caller_spoke(jsonb);
drop table if exists public.zella_call_answered_record;
-- calls.caller_spoke is KEPT on purpose (DB-4: a rollback never deletes recorded data; DB-6: the column is harmless
-- unread). Drop it later, separately, with the owner's approval, if the feature is abandoned.

do $$ begin
  if md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure)) <> '771fb8fa8101544c0bf7605a1ceef6a0'
     or md5(pg_get_functiondef('public.zella_reconcile_call(text,integer,jsonb)'::regprocedure)) <> '3ce8361c504180cd05c1def66c7914a1' then
    raise exception 'ROLLBACK_DRIFT: the summary or zella_reconcile_call did not come back exactly';
  end if;
end $$;
commit;
