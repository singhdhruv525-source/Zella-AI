-- Zella Voice: undoes sql/zella_erase_customer_everything.sql (D-139) exactly. zella_erase_customer goes back to the
-- PR #684 version that file patched, zella_fulfil_data_rights_request and zella_meta_record_send to production's
-- versions, with their owners and grants (CREATE OR REPLACE keeps both); zella_erase_customer_records,
-- zella_conversation_erased, zella_meta_send_token, zella_erased_customer_guard and its two triggers are dropped. No row
-- changes. Refuses (ROLLBACK_DRIFT) if any of them changed since; safe to run twice. Runs at read committed only and
-- takes the schema change lock first.
-- REFUSED WHILE A CUSTOMER WAS ERASED UNDER THE FILE (ROLLBACK_BLOCKED, naming the count; nothing changes): a customer
-- the file erased carries metadata {"erased": true}, and only the file's guards keep late details for them out (D-232: a
-- message or Meta reply on their conversation, a claimed Meta reply sent after the erasure). Rolling back would put the
-- unguarded writers back while those customers exist, so deleted personal data could come back. Roll forward instead.
-- Chosen over leaving a fence in place: a partial rollback would leave objects no file owns. The customers table is
-- locked in exclusive mode for the check (plain reads go on; at most 5 seconds' wait, AI-12): an erasure locks its
-- customer row first, so one already running finishes before the check and is counted, and one that starts later waits
-- and then finds this file's functions gone, so it fails and marks nobody.
-- ORDER: first put the Meta Sender workflow back on zella_meta_token (n8n/workflows/zella-meta-sender.json before this
-- pull request), since this drops zella_meta_send_token; then this file; then
-- sql/rollback/zella_erase_customer_lost_reason_rollback.sql. With the owner's approval (NN-4, NN-10). Rules: DB-4, NN-10.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- every lock below waits at most 5 seconds (AI-12): dropping a trigger locks its table, and a pending lock would hold
-- every later reader up behind it; on a timeout nothing changes, run it again
set local lock_timeout = '5s';
-- no customer erased under the file (see above); the lock keeps an erasure from marking one before the commit
lock table public.customers in exclusive mode;
do $$
declare n bigint;
begin
  select count(*) into n from public.customers where metadata ->> 'erased' = 'true';
  if n > 0 then
    raise exception 'ROLLBACK_BLOCKED: % customer(s) were erased under sql/zella_erase_customer_everything.sql; its guards keep late details for them out (D-232), so it is not rolled back: roll forward instead', n;
  end if;
end $$;

do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  h constant regprocedure := to_regprocedure('public.zella_erase_customer_records(uuid,uuid)');
  old_text constant text := $o$  -- zella_erase_customer_everything (D-139): everything else about the customer, in every table
  perform public.zella_erase_customer_records(p_business_id, p_customer_id);
  -- a Meta reply a worker has already claimed (sending) is cancelled and marked: the worker's send is refused (D-232)
  update public.meta_outbox set status = 'cancelled', last_error = 'erased'
   where business_id = p_business_id and status = 'sending'
     and conversation_id in (select id from public.conversations where customer_id = p_customer_id and business_id = p_business_id);
  update public.customers set first_name = 'Deleted',$o$;
  new_text constant text := $n$  update public.customers set first_name = 'Deleted',$n$;
  old_mark constant text := $o$metadata = '{"erased": true}'::jsonb, qualification = '{}'::jsonb,$o$;
  new_mark constant text := $n$metadata = '{}'::jsonb, qualification = '{}'::jsonb,$n$;
  -- this file's version -> the version before it
  known constant jsonb := jsonb_build_object(
    '362cee7b72d23a4a4a094d8b3a4eb5bc', '10a0c8c72a742121f30d39cdeede5c35',
    '60431401cbf06b4109a480359f58a202', '2970037ddd43de9697b76db73e8f5d44',
    '01aa3a222348d4e00bb29e853151bb37', '580c04d202388b9e9f4e1b01f8e0730c',
    '90914265f389d48ccfe63932befee835', '6448460379d947aa784efe481b965caa');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if h is not null and md5(pg_get_functiondef(h)) <> 'c63e4a461987dc90c41edd5f0e09f75f' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erase_customer_records(uuid,uuid) definition';
  end if;
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then
    null;   -- already restored
  elsif known ? v then
    d := replace(replace(d, old_text, new_text), old_mark, new_mark);
    if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_erase_customer definition'; end if;
    execute d;
  else
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erase_customer(uuid,uuid) definition';
  end if;
end $$;
-- zella_fulfil_data_rights_request back to production's version
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_fulfil_data_rights_request(uuid,text)');
  old_text constant text := $o$note = case when r.kind = 'erase' then null else coalesce(left(p_note, 1000), note) end where id = r.id;$o$;
  new_text constant text := $n$note = coalesce(left(p_note, 1000), note) where id = r.id;$n$;
  known constant jsonb := jsonb_build_object('1c641c8d8181871e4cbf6755f1c378c0', 'ba75daeee40c586aa63d36f6a0ed57a6');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_fulfil_data_rights_request(uuid,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already restored
  if not known ? v then raise exception 'ROLLBACK_DRIFT: unexpected public.zella_fulfil_data_rights_request(uuid,text) definition'; end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_fulfil_data_rights_request definition'; end if;
  execute d;
end $$;
-- zella_meta_record_send back to production's version; the guard, the send token and the helper only when they are
-- this file's versions
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)');
  old_text constant text := $o$  -- zella_erase_customer_everything (D-232): the conversation first, under its lock, then the reply under its own
  if public.zella_conversation_erased(o.conversation_id) then
    update public.meta_outbox set status = case when p_ok then 'sent' else 'cancelled' end,
           external_id = case when p_ok then left(p_external_id, 200) else external_id end,
           last_error = case when p_ok then null else 'erased' end
     where id = p_id;
    return;
  end if;
  select * into o from public.meta_outbox where id = p_id for update;
  if o.status is distinct from 'sending' then return; end if;   -- a late or second report never queues a reply again
$o$;
  known constant jsonb := jsonb_build_object('80c578ebe51f115fe37042140eaf88fc', 'fdc05765913a274029e84f0498b9aa21');
  d text; v text;
begin
  if to_regprocedure('public.zella_conversation_erased(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_conversation_erased(uuid)'))) <> '87ba612d399cb0a83029630b17a5795a' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_conversation_erased(uuid) definition';
  end if;
  if to_regprocedure('public.zella_erased_customer_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_customer_guard()'))) <> '1b73e0f517fa38103f6b362087017413' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erased_customer_guard() definition';
  end if;
  if to_regprocedure('public.zella_meta_send_token(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_meta_send_token(uuid)'))) <> 'e3302a77e0cb66d5af86a45064a8c626' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_meta_send_token(uuid) definition';
  end if;
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_meta_record_send is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already restored
  if not known ? v then raise exception 'ROLLBACK_DRIFT: unexpected public.zella_meta_record_send definition'; end if;
  d := replace(d, old_text, '');
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_meta_record_send definition'; end if;
  execute d;
end $$;
set local client_min_messages = warning;
drop trigger if exists zella_erased_customer_guard on public.conversation_messages;
drop trigger if exists zella_erased_customer_guard on public.meta_outbox;
drop function if exists public.zella_erased_customer_guard();
drop function if exists public.zella_meta_send_token(uuid);
drop function if exists public.zella_conversation_erased(uuid);
drop function if exists public.zella_erase_customer_records(uuid, uuid);
commit;
