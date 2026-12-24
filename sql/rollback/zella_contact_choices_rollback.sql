-- Exact rollback of sql/zella_contact_choices.sql: drops the one function it made, which holds no data. Roll the web app back first: its Call, Text
-- and Email links ask it, and without an answer they aren't shown.
-- Refuses, changing nothing: ROLLBACK_DRIFT when the function isn't that file's version. Read committed only, under the zella_schema_change
-- lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$ begin
  if to_regprocedure('public.zella_contact_choices(uuid,uuid[],text[])') is null then return; end if;
  if md5(pg_get_functiondef('public.zella_contact_choices(uuid,uuid[],text[])'::regprocedure)) <> '97cfe8b87d1180a50101dc2b8f2ebf21' then raise exception 'ROLLBACK_DRIFT: zella_contact_choices is not the version this file made'; end if;
  drop function public.zella_contact_choices(uuid,uuid[],text[]);
end $$;
commit;
