-- Rollback of sql/zella_support_access.sql: drops the four functions, support_access_grants and the unique index it
-- added on support_tickets (id, business_id). Refuses (ROLLBACK_BLOCKED) once any grant exists: grants are the record
-- of support access the business was shown; roll forward instead. Refuses (ROLLBACK_DRIFT) if a function that file made
-- has changed since. Queued M13 emails are kept. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_support_access_open(uuid,uuid,text[],text)": "0f847ad186f4c9a6c67357b0e8c72d6d",
    "public.zella_support_access_read(uuid,text,integer,integer)": "5cbb085c944643888cf14931070fd6c0",
    "public.zella_support_access_close(uuid,text)": "1f112ec512d282404da599ea39f82bba",
    "public.zella_support_access_list(uuid)": "0197b510efe95e4da168773ecc62603c"
  }';
begin
  if to_regclass('public.support_access_grants') is null then return; end if;
  -- no row can be added between this check and the drop: writers wait until this transaction ends
  lock table public.support_access_grants in access exclusive mode;
  if exists (select 1 from public.support_access_grants) then
    raise exception 'ROLLBACK_BLOCKED: support access grants are recorded; roll forward instead';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_support_access.sql made', s;
    end if;
  end loop;
end $$;
drop function if exists public.zella_support_access_open(uuid, uuid, text[], text);
drop function if exists public.zella_support_access_read(uuid, text, integer, integer);
drop function if exists public.zella_support_access_close(uuid, text);
drop function if exists public.zella_support_access_list(uuid);
drop table if exists public.support_access_grants;
drop index if exists public.support_tickets_id_business_key;
commit;
