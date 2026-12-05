-- Rollback of sql/zella_dispatch_destination.sql (tenant isolation audit F-05): drops the guard zella_dispatch_destination
-- on sms_messages and email_messages and the three functions that file made, exactly. Changes no rows. After it, the
-- log functions record the destination the worker passes in again (F-05 open). Refuses (ROLLBACK_DRIFT) and changes
-- nothing if a function that file made has changed since. Read committed, under the zella_schema_change lock; the
-- trigger drop waits at most 10 s for its lock (LOCK_BUSY, nothing changes). Safe to run twice. Needs the owner's
-- approval in production (NN-4).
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
    "public.zella_dispatch_destination_guard()": "4f212ddbbd84ed4cf6c923a84843f47e"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_dispatch_destination.sql made; nothing changed', s;
    end if;
  end loop;
end $$;
-- Dropping the triggers needs a lock no reader may hold (access exclusive). NOWAIT in a loop, so a long read never
-- leaves this file waiting while it blocks message writes; after 10 s it stops (LOCK_BUSY) and nothing changes.
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.sms_messages, public.email_messages in access exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: sms_messages or email_messages stayed in use for 10 seconds. Nothing was changed; run this file again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;
drop trigger if exists zella_dispatch_destination on public.sms_messages;
drop trigger if exists zella_dispatch_destination on public.email_messages;
drop function if exists public.zella_dispatch_destination_guard();
drop function if exists public.zella_dispatch_destination_ok(uuid, uuid, text, text);
drop function if exists public.zella_sms_destination(text);
commit;
