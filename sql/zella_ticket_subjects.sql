-- Zella Voice: what a support ticket says reaches only an admin with Support access (support.manage), and a callback's reason is read like its outcome (D-292).
-- Audit of 25 Dec 2026 (TEN-6, SUP-1). A ticket's subject is the business's own words; Support shows a ticket only with support.manage.
-- WHY, the database's part:
--   1. zella_support_ticket_alert_trg wrote "<business>: <the first 160 characters of the subject>" into the platform alert of an urgent, a cancellation or a plan change
--      request. An alert's detail is read by every Zella Voice admin (the bell reads platform_alerts itself; the policy asks only for an admin role), is listed with
--      businesses.view (alerts_list) and is put into the alert email to the active admins (zella_claim_admin_alert_email).
--   2. zella_admin_call_detail sent a callback's reason as stored, beside an outcome that goes through zella_hide_phone_numbers. The reason is one of nine fixed words
--      today (callbacks_reason_check), so no number was in it: this keeps it so if that list is ever opened.
-- WHAT:
--   zella_support_ticket_alert_trg()        replaced: the alert says the business and the ticket's reference ("ZV" and 8 characters, as the business's emails write it), never
--                                           the subject, and marks itself meta.words = 'none'. The kind, title, severity, dedupe key and meta.ticket_id are as before.
--   zella_alert_ticket_words(text, jsonb)   new, no data: true for an alert of those three kinds that is not marked so, that is, one written before this file. The one rule
--                                           for every reader below and for owner-provision-business (ticket_words.ts).
--   policy zella_ticket_alert_words         new, restrictive, on platform_alerts for select: such an alert is read directly only with support.manage. Every other alert,
--                                           and every alert written from now on, is read as before. Server code is not affected.
--   zella_admin_alerts_left_out()           new: how many open alerts that policy keeps from the signed in admin (0 with support.manage), so the bell can say so instead of
--                                           "all calm". A number only.
--   zella_claim_admin_alert_email(integer)  one edit: the detail of such an alert is not handed to the email. Who gets the email, the order and the claims are as before.
--   zella_admin_call_detail(uuid, boolean)  one edit: callbacks[].reason through zella_hide_phone_numbers.
-- WHAT IS THERE: no row is changed or deleted. An alert written before this file keeps its detail in the table; it is hidden on reading.
-- NOT HERE, on purpose: zella_business_request still writes the subject into the audit record (audit_logs.new_data.subject). No audit row is rewritten; the subject is
--   left out on reading in owner-provision-business, and row security lets no admin read audit_logs directly. Whether a new row should hold the subject at all is the
--   owner's to decide (docs/memory.d/2026-12-25-ticket-subjects.md); that function is also what sql/zella_integrations_page.sql (pending) is built on, by its md5.
-- VERSION GUARD (DB-3): each replaced function is production's version (md5 of pg_get_functiondef, kept in zella_function_archive) or this file's; each new one is absent or
--   this file's; each edit matches exactly once. Otherwise VERSION_MISMATCH and nothing changes. No other pending file replaces these functions (checked 25 Dec 2026).
-- Safe to run twice (DB-2). TESTS: tests/ticket_subjects/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_ticket_subjects_rollback.sql (exact).
-- DEPLOY: with the owner's approval (NN-4), before owner-provision-business and the web app of the same change (docs/admin/deploy-steps/202612261400-ticket-subjects.md).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

-- replaced (sig, production's md5, this file's md5) and new (sig, this file's md5)
create or replace function pg_temp.zts_replaced() returns table (sig text, old text, new text) language sql as $$ select * from (values
  ('public.zella_support_ticket_alert_trg()', '7c1e68b078a07f8f175eaf593ec52eb2', 'd514cb683156b026123b1a2e61cbd6df'),
  ('public.zella_claim_admin_alert_email(integer)', '224ecd27748d6316b3902750ef74b8f6', '87e07a45f0e4b1fd806c62ca612c32db'),
  ('public.zella_admin_call_detail(uuid,boolean)', '46b664673910a9f7a5af58ec6bd34b79', 'c3c58e29eac01c24169d0ae36c32f464')) x $$;
create or replace function pg_temp.zts_new() returns table (sig text, new text) language sql as $$ select * from (values
  ('public.zella_alert_ticket_words(text,jsonb)', '6bc2edaf22a1bd97238e46abe6d9370f'),
  ('public.zella_admin_alerts_left_out()', 'e19060f981fa7d9e5573be7e76cde3cc')) x $$;
-- one edit of a function's own text: the old words must be there exactly once
create or replace function pg_temp.zts_edit(p_sig text, p_old text, p_new text) returns void language plpgsql as $$
declare d text := pg_get_functiondef(to_regprocedure(p_sig));
begin
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % does not hold the words this file edits exactly once', p_sig; end if;
  execute replace(d, p_old, p_new);
end $$;

do $do$
declare r record; v text; v_gone text;
begin
  select string_agg(x, ', ') into v_gone from unnest(array['public.zella_hide_phone_numbers(text)', 'public.zella_admin_can(text)', 'public.zella_admin_role()', 'public.zella_mfa_satisfied()',
    'public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)']) x where to_regprocedure(x) is null;
  if to_regclass('public.zella_function_archive') is null or v_gone is not null then raise exception 'VERSION_MISMATCH: zella_function_archive or % is missing', coalesce(v_gone, 'nothing else'); end if;
  select string_agg(x.c, ', ') into v_gone from (values ('kind'), ('meta'), ('detail'), ('status')) x(c)
   where not exists (select 1 from pg_attribute a where a.attrelid = to_regclass('public.platform_alerts') and a.attname = x.c and not a.attisdropped);
  if v_gone is not null then raise exception 'VERSION_MISMATCH: platform_alerts.% is not there', v_gone; end if;
  if not (select c.relrowsecurity from pg_class c where c.oid = 'public.platform_alerts'::regclass) then raise exception 'VERSION_MISMATCH: platform_alerts has no row security'; end if;
  if not exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.support_tickets') and g.tgname = 'zella_support_ticket_alert' and not g.tgisinternal and g.tgenabled = 'O'
                    and g.tgfoid = to_regprocedure('public.zella_support_ticket_alert_trg()')) then
    raise exception 'VERSION_MISMATCH: the alert trigger is not on support_tickets';
  end if;
  for r in select * from pg_temp.zts_replaced() loop
    v := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if v is null or v not in (r.old, r.new) then raise exception 'VERSION_MISMATCH: % is not the version this file replaces', r.sig; end if;
    if v = r.new and not exists (select 1 from public.zella_function_archive where migration = 'zella_ticket_subjects' and signature = r.sig and definition_md5 = r.old) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its original is missing', r.sig; end if;
    if v = r.old then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_ticket_subjects', r.sig, pg_get_functiondef(to_regprocedure(r.sig)), v) on conflict do nothing;
      if not exists (select 1 from public.zella_function_archive where migration = 'zella_ticket_subjects' and signature = r.sig and definition_md5 = r.old) then raise exception 'VERSION_MISMATCH: the archive holds another original of %', r.sig; end if;
    end if;
  end loop;
  for r in select * from pg_temp.zts_new() loop
    if to_regprocedure(r.sig) is not null and md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.new then raise exception 'VERSION_MISMATCH: % is there in another version', r.sig; end if;
  end loop;
end $do$;

---------------------------------------------------------------------------------------------------------------------
-- 1. Which alerts may hold a ticket's words: the three kinds the ticket trigger raises, unless the alert says it holds none. An alert without a kind counts as one
-- that may (it fails closed). Immutable, no data: row security calls it as the person reading.
create or replace function public.zella_alert_ticket_words(p_kind text, p_meta jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select p_kind is null or (p_kind in ('support_urgent_ticket', 'support_cancellation_request', 'support_plan_change_request') and coalesce(p_meta ->> 'words', '') <> 'none')
$$;
revoke all on function public.zella_alert_ticket_words(text, jsonb) from public, anon, authenticated, service_role;
grant execute on function public.zella_alert_ticket_words(text, jsonb) to authenticated, service_role;

---------------------------------------------------------------------------------------------------------------------
-- 2. The alert of an urgent, a cancellation or a plan change request: which business and which ticket, never what the ticket says.
create or replace function public.zella_support_ticket_alert_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_kind text := new.metadata ->> 'kind'; v_alert text; v_title text; v_name text;
begin
  if coalesce(new.metadata ->> 'source', '') <> 'business_settings' then return new; end if;
  select name into v_name from public.businesses where id = new.business_id;
  if v_kind = 'cancellation' then v_alert := 'support_cancellation_request'; v_title := 'A business asked to cancel';
  elsif v_kind = 'plan_change' then v_alert := 'support_plan_change_request'; v_title := 'A business asked for a plan change';
  elsif new.priority = 'urgent' then v_alert := 'support_urgent_ticket'; v_title := 'Urgent support request';
  else return new; end if;
  -- zella_ticket_subjects: the subject is the business's own words, which Support shows only with support.manage, and an alert is read by every admin. So the
  -- alert names the business and the ticket (its reference as the business's emails write it; meta.ticket_id opens it) and says it holds no words
  perform public.zella_platform_alert(v_alert, v_title, coalesce(v_name, 'A business') || '. Ticket ZV ' || upper(left(replace(new.id::text, '-', ''), 8)) || ', in Support.',
    case when v_alert = 'support_plan_change_request' then 'info' else 'urgent' end, new.business_id, new.id::text, jsonb_build_object('ticket_id', new.id, 'words', 'none'));
  return new;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 3. The two edits, each on production's version only (this file's version is left as it is).
do $do$
begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_claim_admin_alert_email(integer)'))) = (select old from pg_temp.zts_replaced() where sig = 'public.zella_claim_admin_alert_email(integer)') then
    -- an alert written before this file may hold a ticket's subject: its detail is not handed to the email, which goes to every active admin
    perform pg_temp.zts_edit('public.zella_claim_admin_alert_email(integer)',
      'returning a.id, a.kind, a.severity, a.title, a.detail, a.occurrences,',
      'returning a.id, a.kind, a.severity, a.title, case when public.zella_alert_ticket_words(a.kind, a.meta) then null else a.detail end as detail /* zella_ticket_subjects */, a.occurrences,');
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_call_detail(uuid,boolean)'))) = (select old from pg_temp.zts_replaced() where sig = 'public.zella_admin_call_detail(uuid,boolean)') then
    perform pg_temp.zts_edit('public.zella_admin_call_detail(uuid,boolean)',
      '''status'', k.status, ''reason'', k.reason, ''due_at'', k.due_at,',
      '''status'', k.status, ''reason'', public.zella_hide_phone_numbers(k.reason) /* D-292, zella_ticket_subjects */, ''due_at'', k.due_at,');
  end if;
end $do$;

---------------------------------------------------------------------------------------------------------------------
-- 4. How many open alerts row security keeps from the admin who asks: a number, so the bell never says "all calm" over an alert it may not list.
create or replace function public.zella_admin_alerts_left_out() returns integer
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or public.zella_admin_role() is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if coalesce(public.zella_admin_can('support.manage'), false) then return 0; end if;
  return (select count(*) from public.platform_alerts a where a.status = 'open' and public.zella_alert_ticket_words(a.kind, a.meta));
end $$;
revoke all on function public.zella_admin_alerts_left_out() from public, anon, authenticated, service_role;
grant execute on function public.zella_admin_alerts_left_out() to authenticated;

---------------------------------------------------------------------------------------------------------------------
-- 5. Reading platform_alerts directly (the bell): an alert that may hold a ticket's words only with support.manage. Restrictive, so it only narrows what the
-- admin policy and the second step already allow; the permission is asked once for the statement, not for each row.
drop policy if exists zella_ticket_alert_words on public.platform_alerts;
create policy zella_ticket_alert_words on public.platform_alerts as restrictive for select to authenticated
  using (not public.zella_alert_ticket_words(kind, meta) or (select public.zella_admin_can('support.manage')));

do $do$ declare r record; begin
  for r in select sig, new from pg_temp.zts_replaced() union all select sig, new from pg_temp.zts_new() loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.new then raise exception 'VERSION_MISMATCH: % is not this file''s version', r.sig; end if;
  end loop;
  if not exists (select 1 from pg_trigger g where g.tgrelid = 'public.support_tickets'::regclass and g.tgname = 'zella_support_ticket_alert' and g.tgfoid = to_regprocedure('public.zella_support_ticket_alert_trg()')) then
    raise exception 'VERSION_MISMATCH: the alert trigger is not on support_tickets';
  end if;
end $do$;
commit;
