-- Zella Voice: undoes sql/zella_erase_customer_everything.sql (D-139) exactly. zella_erase_customer goes back to the
-- PR #684 version that file patched (or #728's version of it), zella_fulfil_data_rights_request and
-- zella_meta_record_send to production's versions, zella_receive_inbound_email to the version the file found, with their
-- owners and grants (CREATE OR REPLACE keeps both); zella_erase_customer_records, zella_conversation_erased,
-- zella_customer_erased, zella_meta_send_token, zella_erased_customer_guard, zella_erased_customer_link_guard and their
-- triggers are dropped. No row changes. Refuses (ROLLBACK_DRIFT) if any of them changed since; safe to run twice. Runs
-- at read committed only and takes the schema change lock first.
-- REFUSED WHILE AN ERASED CUSTOMER EXISTS (ROLLBACK_BLOCKED, naming the count; nothing changes): an erased customer has
-- the erasure's 'customer_erased' audit record, which only the server writes (members can't set or clear it), and only
-- the file's guards keep late details for them out (D-232: a message or Meta reply on their conversation, a row linked
-- to them, a claimed Meta reply sent after the erasure). Rolling back would put the unguarded writers back while those
-- customers exist, so deleted personal data could come back. Roll forward instead. Chosen over leaving a fence in place:
-- a partial rollback would leave objects no file owns. The count includes customers erased before the file (production's
-- erasure writes the same record), so this rollback may be unavailable from the day the file is applied: check the count
-- read-only before deploying (docs/admin/DEPLOY_ORDER.md).
-- LOCKS: every lock waits at most 2 seconds (AI-12); on a timeout nothing changes, run it again. The customers table is
-- locked in exclusive mode first, for the whole (short) transaction: plain reads go on, but row locks on customers wait,
-- among them the foreign key checks of writers that link a customer (calls on the voice path among them), so run it at
-- a quiet time. It is taken first, before any trigger is dropped, so the rollback waits for an erasure under way at that
-- one lock and never holds a table that erasure still has to write: an erasure locks its customer row before its first
-- write, so one already running finishes before the check and is counted, and one that starts later waits and then finds
-- this file's functions gone, so it fails and marks nobody.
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
-- every lock below waits at most 2 seconds (AI-12): dropping a trigger locks its table, and a pending lock would hold
-- every later reader up behind it; on a timeout nothing changes, run it again
set local lock_timeout = '2s';
-- no erased customer (see above); the lock keeps an erasure from writing its record before the commit
lock table public.customers in exclusive mode;
do $$
declare n bigint;
begin
  select count(distinct a.entity_id) into n from public.audit_logs a where a.entity_type = 'customer' and a.action = 'customer_erased';
  if n > 0 then
    raise exception 'ROLLBACK_BLOCKED: % customer(s) were erased; the guards of sql/zella_erase_customer_everything.sql keep late details for them out (D-232), so it is not rolled back: roll forward instead', n;
  end if;
end $$;

-- zella_erase_customer back to the version before the file (#684's, or #684's after #728): both text changes undone
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  h constant regprocedure := to_regprocedure('public.zella_erase_customer_records(uuid,uuid)');
  old_lock constant text := $o$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
  -- zella_erase_customer_everything (D-139, D-232): the customer row is locked before the first write, so a row that
  -- names the customer while the erasure runs waits for it and is then refused (zella_erased_customer_link_guard)
  perform 1 from public.customers where id = p_customer_id and business_id = p_business_id for update;
$o$;
  new_lock constant text := $n$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;
$n$;
  old_text constant text := $o$  -- zella_erase_customer_everything (D-139): everything else about the customer, in every table
  perform public.zella_erase_customer_records(p_business_id, p_customer_id);
  -- a Meta reply a worker has already claimed (sending) is cancelled and marked: the worker's send is refused (D-232)
  update public.meta_outbox set status = 'cancelled', last_error = 'erased'
   where business_id = p_business_id and status = 'sending'
     and conversation_id in (select id from public.conversations where customer_id = p_customer_id and business_id = p_business_id);
  update public.customers set first_name = 'Deleted',$o$;
  new_text constant text := $n$  update public.customers set first_name = 'Deleted',$n$;
  -- this file's version -> the version before it
  known constant jsonb := jsonb_build_object(
    '739c8cb28ece4783e2048bf53dc67b2b', '10a0c8c72a742121f30d39cdeede5c35',
    '68810614a965fd3270d863e66170431f', '2970037ddd43de9697b76db73e8f5d44',
    '93b5948fd34fcdf9bb288c5038f629a3', '580c04d202388b9e9f4e1b01f8e0730c',
    '972a3f6cad165091985dcca399d6e217', '6448460379d947aa784efe481b965caa',
    '9dac5579d80c192714ec0284a8985207', '200f4bc1b16c31dba0101a8eda00f6b0',
    '40f24df75c483ade4edc19b9d1e17b71', '518480900aeb90306250cd9e569e0ce4',
    'dbbba4c11318d0391333a0b27d52ba75', 'bcdbfecaa2d47d0e899a3b8f6335cdfa',
    '12710692940f06df240ac99b6936c802', '173b9f8328dd2509098020c691c4ba22');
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
    d := replace(replace(d, old_lock, new_lock), old_text, new_text);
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
     and md5(pg_get_functiondef(to_regprocedure('public.zella_conversation_erased(uuid)'))) <> 'f5d1c21b3e06066ed30955662f81940b' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_conversation_erased(uuid) definition';
  end if;
  if to_regprocedure('public.zella_customer_erased(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_erased(uuid)'))) <> 'a26330aad53481e351ded44dd99ff0fb' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_customer_erased(uuid) definition';
  end if;
  if to_regprocedure('public.zella_erased_customer_link_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_customer_link_guard()'))) <> '7785935bceb1a106b93a402a9d4a4f26' then
    raise exception 'ROLLBACK_DRIFT: unexpected public.zella_erased_customer_link_guard() definition';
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
-- zella_receive_inbound_email back to the version the file found
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_receive_inbound_email(text,jsonb)');
  old_text constant text := $o$  -- zella_erase_customer_everything (D-232): a reply to an erased customer's conversation is never attached to it; it
  -- starts a new conversation, as a stranger's email does
  if v_prev is not null and public.zella_conversation_erased(v_prev) then v_prev := null; end if;
  v_conv := v_prev;
$o$;
  new_text constant text := $n$  v_conv := v_prev;
$n$;
  known constant jsonb := jsonb_build_object(
    'd973c3497143a789fb12f26b3c9de270', '1f3faa7e6a9fe868b8fd87c4cf22c880',
    'd9ab498e48124d06b0f899c1959e1459', '6a50df0218c690b415494d843fbacdcc',
    'e57768c05626257a21cc961a2cf7db2b', 'acfa29914d10ac61f4bda3bfb8cd5f21',
    'a9e56fe215d8ddda76723dc4382a93c6', 'dbadd571114e05e76bb6dcb08c351f0f');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_receive_inbound_email(text,jsonb) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already restored
  if not known ? v then raise exception 'ROLLBACK_DRIFT: unexpected public.zella_receive_inbound_email(text,jsonb) definition'; end if;
  d := replace(d, old_text, new_text);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected restored zella_receive_inbound_email definition'; end if;
  execute d;
end $$;
set local client_min_messages = warning;
drop trigger if exists zella_erased_customer_guard on public.conversation_messages;
drop trigger if exists zella_erased_customer_guard on public.meta_outbox;
-- the voice path's tables last (each drop keeps its table lock until the commit)
drop trigger if exists zella_erased_customer_link_guard on public.appointments;
drop trigger if exists zella_erased_customer_link_guard on public.conversations;
drop trigger if exists zella_erased_customer_link_guard on public.crm_records;
drop trigger if exists zella_erased_customer_link_guard on public.crm_tasks;
drop trigger if exists zella_erased_customer_link_guard on public.customer_charges;
drop trigger if exists zella_erased_customer_link_guard on public.customer_consents;
drop trigger if exists zella_erased_customer_link_guard on public.customer_pending_changes;
drop trigger if exists zella_erased_customer_link_guard on public.customer_relationships;
drop trigger if exists zella_erased_customer_link_guard on public.customer_requests;
drop trigger if exists zella_erased_customer_link_guard on public.duplicate_reviews;
drop trigger if exists zella_erased_customer_link_guard on public.email_messages;
drop trigger if exists zella_erased_customer_link_guard on public.followup_tasks;
drop trigger if exists zella_erased_customer_link_guard on public.message_drafts;
drop trigger if exists zella_erased_customer_link_guard on public.meta_contacts;
drop trigger if exists zella_erased_customer_link_guard on public.quotes;
drop trigger if exists zella_erased_customer_link_guard on public.recurring_plans;
drop trigger if exists zella_erased_customer_link_guard on public.sms_messages;
drop trigger if exists zella_erased_customer_link_guard on public.spam_incidents;
drop trigger if exists zella_erased_customer_link_guard on public.waitlist_entries;
drop trigger if exists zella_erased_customer_link_guard on public.call_messages;
drop trigger if exists zella_erased_customer_link_guard on public.callbacks;
drop trigger if exists zella_erased_customer_link_guard on public.calls;
drop function if exists public.zella_erased_customer_guard();
drop function if exists public.zella_erased_customer_link_guard();
drop function if exists public.zella_meta_send_token(uuid);
drop function if exists public.zella_conversation_erased(uuid);
drop function if exists public.zella_customer_erased(uuid);
drop function if exists public.zella_erase_customer_records(uuid, uuid);
commit;
