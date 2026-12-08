-- Rollback of sql/zella_ownership_transfer.sql: unschedules zella_ownership_transfer_complete_due, drops the eight
-- functions and ownership_transfers. Refuses (ROLLBACK_BLOCKED) once any transfer exists: it is the record of who asked,
-- who accepted and what changed; roll forward instead. Refuses (ROLLBACK_DRIFT) if a function that file made has
-- changed since. Queued M12 emails are kept. Safe to run twice.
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
    "public.zella_ownership_transfer_mask(text)": "096de83f7d53ef38582dc0b95306b214",
    "public.zella_ownership_transfer_email(public.ownership_transfers,text,text,jsonb)": "430d8aa8633a1213b7fa78e47dd4fea6",
    "public.zella_ownership_transfer_new_code(uuid)": "06f0e94aec9f2bc43ece0c5a91d09286",
    "public.zella_ownership_transfer_request(uuid,uuid)": "f50e2ffa85973c803ffdf4479d59fc2b",
    "public.zella_ownership_transfer_confirm(uuid,text)": "ce061758090e24524b9f427aba570c2c",
    "public.zella_ownership_transfer_accept(uuid)": "e52d414647d725be08c0a999533fbb82",
    "public.zella_ownership_transfer_cancel(uuid,text)": "9ea38701e776264a5d9d481447137858",
    "public.zella_ownership_transfer_complete_due(integer)": "d048fd66f55575fbe49b928dab5c9c47"
  }';
begin
  if to_regclass('public.ownership_transfers') is null then return; end if;
  -- no row can be added between this check and the drop: writers wait until this transaction ends
  lock table public.ownership_transfers in access exclusive mode;
  if exists (select 1 from public.ownership_transfers) then
    raise exception 'ROLLBACK_BLOCKED: ownership transfers are recorded; roll forward instead';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_ownership_transfer.sql made', s;
    end if;
  end loop;
  if exists (select 1 from pg_namespace where nspname = 'cron') and exists (select 1 from cron.job where jobname = 'zella_ownership_transfer_complete_due') then
    perform cron.unschedule('zella_ownership_transfer_complete_due');
  end if;
  drop function if exists public.zella_ownership_transfer_complete_due(integer);
  drop function if exists public.zella_ownership_transfer_cancel(uuid, text);
  drop function if exists public.zella_ownership_transfer_accept(uuid);
  drop function if exists public.zella_ownership_transfer_confirm(uuid, text);
  drop function if exists public.zella_ownership_transfer_request(uuid, uuid);
  drop function if exists public.zella_ownership_transfer_new_code(uuid);
  drop function if exists public.zella_ownership_transfer_email(public.ownership_transfers, text, text, jsonb);
  drop function if exists public.zella_ownership_transfer_mask(text);
  drop table public.ownership_transfers;
end $$;
commit;
