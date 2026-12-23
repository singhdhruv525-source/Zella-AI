-- Zella Voice: undo sql/zella_admin_no_caller_numbers.sql exactly (DB-4, NN-10): every edited function goes back byte for
-- byte (its edits reversed, then checked against the md5 it had before), then the two helpers and the record table go.
-- No data changes. Refuses, changing nothing (ROLLBACK_DRIFT), when a function this file changed has changed since, or
-- when anything else now uses a helper. Safe to run twice. Read committed, under the zella_schema_change lock.
-- Run before sql/rollback/zella_call_answered_readers_rollback.sql.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $w$ begin
  if to_regclass('public.zella_admin_no_caller_numbers_record') is null then return; end if;
  execute $u$do $unpatch$
declare r public.zella_admin_no_caller_numbers_record; f regprocedure; d text; m text; x jsonb;
begin
  for r in select * from public.zella_admin_no_caller_numbers_record order by seq desc loop
    f := to_regprocedure(r.name);
    if f is null then raise exception 'ROLLBACK_DRIFT: % is missing; nothing was changed', r.name; end if;
    d := pg_get_functiondef(f); m := md5(d);
    if m <> r.after_md5 then raise exception 'ROLLBACK_DRIFT: % has changed since this migration (%); nothing was changed', r.name, m; end if;
    for x in select v from jsonb_array_elements(r.edits) with ordinality as a(v, i) order by i desc loop
      d := replace(d, x ->> 1, x ->> 0);
    end loop;
    if md5(d) <> r.before_md5 then raise exception 'ROLLBACK_DRIFT: % would not come back exactly; nothing was changed', r.name; end if;
    execute d;
    delete from public.zella_admin_no_caller_numbers_record where seq = r.seq;
  end loop;
end $unpatch$;
$u$;
end $w$;

-- the helpers go only when nothing else uses them (a function body naming them is found by its text)
do $h$ begin
  if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
               and p.proname not in ('zella_hide_phone_numbers', 'zella_hide_phone_numbers_json')
               and pg_get_functiondef(p.oid) ~ 'zella_hide_phone_numbers') then
    raise exception 'ROLLBACK_DRIFT: another function now uses zella_hide_phone_numbers; nothing was changed';
  end if;
end $h$;
drop function if exists public.zella_hide_phone_numbers_json(jsonb);
drop function if exists public.zella_hide_phone_numbers(text);
drop table if exists public.zella_admin_no_caller_numbers_record;

commit;
