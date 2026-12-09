-- Fixture (release rehearsal): written against the DRAFT version of zrrfx_greeting. Its md5 guard accepts only the
-- draft body (or its own, so it is safe to run twice), so after the reviewed version it refuses: the late
-- VERSION_MISMATCH that PR #277 fixed.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $g$
declare v_src text := (select prosrc from pg_proc where oid = to_regprocedure('public.zrrfx_greeting()'));
begin
  if v_src is null or md5(v_src) not in (md5($b$ select 'draft'::text $b$), md5($b$ select 'built on the draft'::text $b$)) then
    raise exception 'VERSION_MISMATCH: zrrfx_greeting is not the version this file was written against (the draft)';
  end if;
end $g$;
create or replace function public.zrrfx_greeting() returns text language sql as $b$ select 'built on the draft'::text $b$;
commit;
