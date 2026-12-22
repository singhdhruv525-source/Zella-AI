-- Rollback of sql/zella_send_unknown.sql, exact except for one table that stays when it was used: drops the seven
-- functions it made, brings the five it replaced back from zella_function_archive, restores meta_outbox_status_check,
-- and drops outbound_call_attempts when it is empty (its rows are the record of calls asked for, so a used table stays,
-- server only and with its two step policy: DB-4). Refuses, changing nothing: SEND_UNKNOWN while a call attempt is open
-- or a reply is unknown (a call could be dialled twice); ROLLBACK_DRIFT when a function or the check is neither that
-- file's version nor the one before, or the table's policy changed; ROLLBACK_ARCHIVE when an archived original is
-- missing or altered. Roll the Outbound Calls and Meta Sender workflows back first. Before
-- sql/rollback/zella_text_unknown_rollback.sql. Read committed only, under the zella_schema_change lock. Safe to run
-- twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare e record; a record; v_live text; v_open boolean; v_con text;
begin
  v_con := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.meta_outbox'::regclass and conname = 'meta_outbox_status_check');
  if v_con is null or v_con not in (
       'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text])))',
       'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''sent''::text, ''failed''::text, ''cancelled''::text, ''unknown''::text])))') then
    raise exception 'ROLLBACK_DRIFT: meta_outbox_status_check changed since';
  end if;
  lock table public.meta_outbox in share row exclusive mode;
  if exists (select 1 from public.meta_outbox where status = 'unknown') then
    raise exception 'SEND_UNKNOWN: a social reply may or may not have been sent; someone says which on Sending failed first';
  end if;
  if to_regclass('public.outbound_call_attempts') is not null then   -- locked too: no call starts between the check and the end
    execute 'lock table public.outbound_call_attempts in share row exclusive mode';
    if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'outbound_call_attempts' and policyname = 'zella_mfa_required'
         and permissive = 'RESTRICTIVE' and cmd = 'ALL' and roles = '{authenticated}' and with_check is not distinct from qual
         and replace(qual, 'public.', '') = '( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)') then
      raise exception 'ROLLBACK_DRIFT: zella_mfa_required on outbound_call_attempts changed since';
    end if;
    execute $q$select exists (select 1 from public.outbound_call_attempts where status in ('placing', 'placed', 'unknown'))$q$ into v_open;
    if v_open then raise exception 'SEND_UNKNOWN: a call attempt is open; wait until it is settled'; end if;
  end if;
  for e in select * from (values
      ('public.zella_call_attempt_begin(text,uuid,text,text)', '2c63fe4aa7e96bf16ef2b46f59919f24'),
      ('public.zella_call_attempt_result(uuid,text,text,text)', '261b66041a1ab4b8f7be211de6472f79'),
      ('public.zella_call_attempts_to_check(integer)', '4b288de2330413bf6e5cc192341bff04'),
      ('public.zella_call_attempt_checked(uuid,integer,boolean,boolean,text,text,text)', 'de3f3c4d895c9ff7705274e624b30b5a'),
      ('public.zella_call_checks_due()', '69c13eb5c3a4f92b6ee21d736817a1db'),
      ('public.zella_meta_send_unknown(uuid,text)', '1c52fefd9e842046416276d749510d57'),
      ('public.zella_social_mark_sent(uuid,uuid)', '3f52f05fff00410fd2ab95cb3d0a26b7')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', e.sig;
    end if;
  end loop;
  for e in select * from (values
      ('public.zella_followup_reconcile(uuid,boolean,text)', '83db0d3b723e73aeacc2d401ecf5a28e', '32d26876e524ecee6be864e24aaf5941'),
      ('public.zella_meta_claim_outbox(integer)', 'fdacfd8900136bf224b172d82ee1e97f', '0ac41e31fa6e7f32eab3a8251805ff00'),
      ('public.zella_failed_work(uuid)', '405c08a02310544499d9d84f95cf6c9d', '098e5cd7dc227005063bf6e8ad4da881'),
      ('public.zella_retry_failed(uuid,text,uuid)', 'c561eae947474b14b90463d3898353ad', '8509ee5bd69794024f00b851e7ee2c5a'),
      ('public.zella_dispatch_n8n()', '49cd9b0019e88305b523db2b32414c9f', '0dd15c8cd70e2c0c316402ac5d06cabb')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_send_unknown' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  if v_con like '%''unknown''%' then
    alter table public.meta_outbox drop constraint meta_outbox_status_check;
    alter table public.meta_outbox add constraint meta_outbox_status_check check (status = any (array['queued', 'sending', 'sent', 'failed', 'cancelled']));
  end if;
  delete from public.zella_function_archive where migration = 'zella_send_unknown';
  if to_regclass('public.outbound_call_attempts') is not null then
    execute 'select exists (select 1 from public.outbound_call_attempts)' into v_open;
    if not v_open then execute 'drop table public.outbound_call_attempts'; end if;
  end if;
end $$;
drop function if exists public.zella_call_attempt_begin(text,uuid,text,text);
drop function if exists public.zella_call_attempt_result(uuid,text,text,text);
drop function if exists public.zella_call_attempts_to_check(integer);
drop function if exists public.zella_call_attempt_checked(uuid,integer,boolean,boolean,text,text,text);
drop function if exists public.zella_call_checks_due();
drop function if exists public.zella_meta_send_unknown(uuid,text);
drop function if exists public.zella_social_mark_sent(uuid,uuid);
commit;
