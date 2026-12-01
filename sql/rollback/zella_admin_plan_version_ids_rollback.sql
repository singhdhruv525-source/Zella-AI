-- Undoes sql/zella_admin_plan_version_ids.sql: removes `id` from zella_admin_plan_get's versions by the reverse text
-- replacement, restoring production's body (0211787b…) or the plan guard's (f4411466…) exactly. Any other version stops
-- with ROLLBACK_DRIFT and nothing changes. No data is touched. Safe to run twice. Roll this back before the plan guard.
begin;
do $$
declare sig constant regprocedure := 'public.zella_admin_plan_get(uuid)'::regprocedure; h text;
  old_text constant text := $o$jsonb_agg(jsonb_build_object('version', v.version, 'tier', v.tier, 'price_cents', v.price_cents,$o$;
  new_text constant text := $n$jsonb_agg(jsonb_build_object('id', v.id, 'version', v.version, 'tier', v.tier, 'price_cents', v.price_cents,$n$;
begin
  select md5(prosrc) into h from pg_proc where oid = sig;
  if h in ('0211787ba6c74cef30979ea8d440d452', 'f44114661c9f159b53b7d2ef44335212') then return; end if;   -- already rolled back
  if h not in ('ada4803ba6249547c878149fe1b12dba', '6c67f345d70ad005bc37a40ef17c5c1d') then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', sig; end if;
  execute replace(pg_get_functiondef(sig), new_text, old_text);
  select md5(prosrc) into h from pg_proc where oid = sig;
  if h not in ('0211787ba6c74cef30979ea8d440d452', 'f44114661c9f159b53b7d2ef44335212') then raise exception 'ROLLBACK_FAILED: %', sig; end if;
end $$;
commit;
