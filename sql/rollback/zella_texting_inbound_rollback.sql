-- Undoes sql/zella_texting_inbound.sql exactly: drops zella_receive_inbound_sms. Refuses (ROLLBACK_DRIFT) if it isn't
-- exactly that file's version. Opt-outs it recorded stay recorded (an opt-out is never undone by a rollback, NN-8);
-- its alerts stay in platform_alerts. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f regprocedure := to_regprocedure('public.zella_receive_inbound_sms(text,text,text,text)');
begin
  if f is not null and md5(pg_get_functiondef(f)) <> 'bebfccdb3557921a25fd7c8b78aa89f1' then
    raise exception 'ROLLBACK_DRIFT: public.zella_receive_inbound_sms has changed since this migration';
  end if;
end $$;
drop function if exists public.zella_receive_inbound_sms(text, text, text, text);
commit;
