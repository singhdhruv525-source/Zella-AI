-- Exact rollback of sql/zella_typed_sends.sql: brings zella_sms_queue_reply, zella_failed_work and zella_messages_failed back from zella_function_archive and
-- drops what it made. Messages already sent, failed or held keep their status and reason. After it nothing sends typed messages: switch sms_live and
-- email_live off first, and unpublish the n8n workflow Message Sender. Refuses, changing nothing: ROLLBACK_BUSY while a worker has a message;
-- ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an original is missing or altered. Read committed only. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $$
declare a public.zella_function_archive; r record; olds constant jsonb := '{"public.zella_sms_queue_reply(uuid,uuid,uuid,text)": "411ce017d690e0b3a632e1e0c4aa5de5", "public.zella_failed_work(uuid)": "757f9b58abc740f4609d27b812177f86", "public.zella_messages_failed(uuid)": "6a37f362c1de808057fe75cb2378bbba"}';
begin
  if not exists (select 1 from jsonb_each_text(olds) o where md5(pg_get_functiondef(to_regprocedure(o.key))) is distinct from o.value)
     and to_regprocedure('public.zella_typed_claim(integer)') is null then return; end if;
  for r in select * from (values
  ('public.zella_sms_queue_reply(uuid,uuid,uuid,text)', '6285d497cfcd6401466a719c0470010a'),
  ('public.zella_failed_work(uuid)', '944f30c329732a27763e08f7920157eb'),
  ('public.zella_messages_failed(uuid)', '2f30267b16e73e644e081ac5fb621f2b'),
  ('public.zella_typed_due_at(jsonb,timestamptz)', '8e8d0a4a90fb2b5137488d9d7ae6fb5a'),
  ('public.zella_typed_live(text)', 'ef9587fb2914d2fba3ceb1f6a41fe592'),
  ('public.zella_typed_set(text,uuid,text,jsonb,jsonb)', 'cfb24fb66004c1b22dfb4d31e65ac113'),
  ('public.zella_typed_hold(text,uuid,uuid,text)', 'ed2e0b2292ea304be3faa6c0d423828a'),
  ('public.zella_typed_settle()', '9762c864e1b84a8448c80a5921450479'),
  ('public.zella_typed_claim(integer)', '73d9d902c150b273e9d1b51f2a7da6ef'),
  ('public.zella_typed_begin(text,uuid,uuid,text)', '758713687615e83199e76f7f3f7a75b8'),
  ('public.zella_typed_finish(text,uuid,uuid,text,text,text,text,integer)', '2c2c8717bceb5c7d2ef6a2e19f5184cc'),
  ('public.zella_dispatch_typed_messages()', '48ed270711a3dd8d6de4dc49c4497d8a'),
  ('public.zella_kick_typed_messages()', 'd6cfb386cc948c2e3c8ef8119bffcbe0'),
  ('public.zella_typed_decide(uuid,uuid,boolean)', 'efa2f9aef0916e51091022f972c40716')) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the version this file made', r.sig; end if;
  end loop;
  if to_regclass('public.zella_typed_waiting') is null or md5(pg_get_viewdef('public.zella_typed_waiting'::regclass)) <> '1644793f307dadda58b1afde7e19843d' then raise exception 'ROLLBACK_DRIFT: zella_typed_waiting is not the version this file made'; end if;
  lock table public.sms_messages, public.email_messages in share row exclusive mode;
  if exists (select 1 from public.zella_typed_waiting where lease is not null) then raise exception 'ROLLBACK_BUSY: a message is with the worker; try again in 15 minutes'; end if;
  if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'zella_typed_messages') then perform cron.unschedule('zella_typed_messages'); end if;
  drop trigger zella_kick_typed_messages on public.sms_messages; drop trigger zella_kick_typed_messages on public.email_messages;
  for r in select key sig, value want from jsonb_each_text(olds) loop
    select * into a from public.zella_function_archive z where z.migration = 'zella_typed_sends' and z.signature = r.sig;
    if not found or a.definition_md5 <> r.want or md5(a.definition) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  drop function public.zella_typed_decide(uuid,uuid,boolean);
  drop function public.zella_kick_typed_messages();
  drop function public.zella_dispatch_typed_messages();
  drop function public.zella_typed_finish(text,uuid,uuid,text,text,text,text,integer);
  drop function public.zella_typed_begin(text,uuid,uuid,text);
  drop function public.zella_typed_claim(integer);
  drop function public.zella_typed_settle();
  drop function public.zella_typed_hold(text,uuid,uuid,text);
  drop function public.zella_typed_set(text,uuid,text,jsonb,jsonb);
  drop function public.zella_typed_live(text);
  drop view public.zella_typed_waiting;
  drop function public.zella_typed_due_at(jsonb, timestamptz);
  drop index public.sms_messages_typed_waiting_idx; drop index public.email_messages_typed_waiting_idx;
  delete from public.zella_function_archive where migration = 'zella_typed_sends';
end $$;
commit;
