-- Rollback of sql/zella_dispatch_destination.sql (tenant isolation audit F-05): drops the guard zella_dispatch_destination
-- on sms_messages and email_messages and the three functions that file made, exactly. Changes no rows. After it, the
-- log functions record the destination the worker passes in again (F-05 open). Refuses (ROLLBACK_DRIFT) and changes
-- nothing if a function that file made has changed since. Read committed, under the zella_schema_change lock. Safe to
-- run twice. Needs the owner's approval in production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_sms_destination(text)": "0b8f40ab34fb826c9e231c59169c18f1",
    "public.zella_dispatch_destination_ok(uuid,uuid,text,text)": "7cbefabbb16b2faf013b3413bd3d7ef9",
    "public.zella_dispatch_destination_guard()": "076e1c91cd768e1b325ff17b159cc4ef"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_dispatch_destination.sql made; nothing changed', s;
    end if;
  end loop;
end $$;
drop trigger if exists zella_dispatch_destination on public.sms_messages;
drop trigger if exists zella_dispatch_destination on public.email_messages;
drop function if exists public.zella_dispatch_destination_guard();
drop function if exists public.zella_dispatch_destination_ok(uuid, uuid, text, text);
drop function if exists public.zella_sms_destination(text);
commit;
