-- Rollback of sql/zella_email_purge_notice.sql: drops the trigger, the three functions and business_purge_notices.
-- Refuses (ROLLBACK_BLOCKED) while any notice row exists, finished ones included (a finished notice is the record that
-- the deletion notice went, or why not; it is never dropped). Refuses (ROLLBACK_DRIFT) if a function that file made
-- has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d boolean;
  owned constant jsonb := '{
    "public.zella_purge_notice_claim(integer)": "d178b0831afcff38dd3419ff9a74ce99",
    "public.zella_purge_notice_finish(uuid,uuid,boolean,text,text)": "1fb2b89571ace7ab8c5ea495102e4aa5",
    "public.zella_purge_notice_trg()": "15dd2703b553cc40189873fbad623af8"
  }';
  known constant jsonb := '{

  }';
begin
  if to_regclass('public.business_purge_notices') is not null then
    -- writers first, held until commit: no purge can start (its trigger queues the notice) and no notice can be added
    -- between this check and the drop
    lock table public.retention_purge_runs in share row exclusive mode;
    lock table public.business_purge_notices in access exclusive mode;
    -- any notice, finished ones included: a finished notice is the record that the deletion notice went (or why it
    -- didn't), so it is never dropped (DB-4)
    execute 'select exists (select 1 from public.business_purge_notices)' into d;
    if d then raise exception 'ROLLBACK_BLOCKED: data deletion notices exist (waiting or finished); roll forward instead'; end if;
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_purge_notice.sql made', s;
    end if;
  end loop;
  drop trigger if exists zella_purge_notice on public.retention_purge_runs;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
  drop table if exists public.business_purge_notices;
end $$;
commit;
