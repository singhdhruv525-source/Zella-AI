-- Zella Voice: booking confirmation codes are masked when message history is read, never rewritten where it is stored
-- (owner decision, 4 Dec 2026; replaces CodeRabbit PR #222; owner decision of 18 Nov 2026, §23.1b).
--
-- WHY: confirmation and reminder texts and emails carry "Your confirmation code is K7Q2MP." The code lets a caller
-- cancel or move a booking by phone. Owners, admins, managers and staff see it on the booking (the CRM booking view,
-- appointment_confirmation_codes); viewers don't. But the stored message history showed it to anyone who reads
-- messages: the Inbox, the Spam page's source message, the customer timeline, the customer data export and the admin
-- message detail. The owner decided: never rewrite the stored history (it is the record of what was sent); mask the
-- code when it is read, in the database.
-- WHAT:
--   1. zella_mask_booking_codes(text): "Your confirmation code is " followed by the code (or the start of one cut off
--      at the end of a stored text) becomes "Your confirmation code is ••••••". Nothing else in the text changes.
--   2. Views sms_message_log and email_message_log (the way the app reads messages, like calls_view for calls): every
--      column of sms_messages / email_messages, with message_body, subject, body_text and body_html masked and the body
--      copies in metadata (body, text, html, body_text, body_html) left out. They run with the view owner's rights and
--      apply the tables' own read rules inside (active member of the business, two step sign in when required), so a
--      member sees only their business's rows. Signed in users only (anon has no access).
--   3. zella_customer_timeline, zella_export_customer_data and zella_admin_message_detail mask the code in what they
--      return (archived first; only the expressions that return message text change).
--   Stored rows are never changed: what was sent stays on record, and senders keep using the prepared message.
--   Direct reads of the tables themselves are unchanged here; closing them is a separate decision (docs/MEMORY.md).
-- VERSION GUARD (DB-3): each patched function must be production's version (md5s below) or this file's; the helper
-- and the two views absent or exactly this file's (md5 of their definitions). Otherwise VERSION_MISMATCH and nothing changes.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: as before; reads show the code masked.
-- VERIFY: select public.zella_mask_booking_codes('Your confirmation code is K7Q2MP.');  -- Your confirmation code is ••••••.
-- TESTS: tests/message_code_mask/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_message_code_mask_rollback.sql restores the three functions exactly and
-- drops the views and the helper; roll the web app back first (it reads the views).
-- DEPLOY: database first, then the web app (Inbox and Spam page read the views), with the owner's approval (NN-4).
-- Rules: ARC-2, NN-6, NN-11, PRV-2, PRV-3, TEN-2, TEN-3, SEC-10, SUP-3, DB-1 to DB-4, DB-6, QA-3.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record; h text;
begin
  if to_regclass('public.sms_messages') is null or to_regclass('public.email_messages') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.is_business_member(uuid)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_customer_timeline(uuid,uuid,integer)', '9bf10c8f87ed904f4cd783bbb2cd7939', '50474c644843f99f009704c922a482e5'),
      ('public.zella_export_customer_data(uuid,uuid)', '9cd0f01fcb8d814394d3070d76001c5c', '7a8465080a749ac93b98bfbe361a3cd7'),
      ('public.zella_admin_message_detail(text,uuid,boolean)', 'b50368af28d43198d519f69799705596', 'cab55531a0d6e395d60a19393008930b')) v(sig, prod, mine) loop
    h := md5(pg_get_functiondef(to_regprocedure(f.sig)));
    if h is null or h not in (f.prod, f.mine) then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', f.sig, h; end if;
    if h = f.prod then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_message_code_mask', f.sig, pg_get_functiondef(to_regprocedure(f.sig)), h) on conflict (migration, signature) do nothing;
    end if;
  end loop;
  if to_regprocedure('public.zella_mask_booking_codes(text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_mask_booking_codes(text)'))) <> '17a155436fe200aa38e027c2cc234942' then
    raise exception 'VERSION_MISMATCH: a different zella_mask_booking_codes(text) already exists';
  end if;
  -- the two views: absent, or exactly this file's (a changed view is never replaced silently)
  if to_regclass('public.sms_message_log') is not null
     and md5(pg_get_viewdef(to_regclass('public.sms_message_log'))) <> '22f06197821d72b35baa56b361b04a39' then
    raise exception 'VERSION_MISMATCH: a different sms_message_log already exists';
  end if;
  if to_regclass('public.email_message_log') is not null
     and md5(pg_get_viewdef(to_regclass('public.email_message_log'))) <> '8c76271bef53bd1ae30d1810cdbd6ba8' then
    raise exception 'VERSION_MISMATCH: a different email_message_log already exists';
  end if;
end $$;

create or replace function public.zella_mask_booking_codes(p_text text) returns text
language sql immutable parallel safe set search_path = '' as $$
  -- the sentence zella_confirmation_code_line writes; the code is 6 characters of A-H J K M N P-Z 2-9, or fewer when a
  -- stored text was cut off right after it
  select pg_catalog.regexp_replace(p_text, '(Your confirmation code is )[A-HJKMNP-Z2-9]{1,6}', '\1••••••', 'g')
$$;
revoke all on function public.zella_mask_booking_codes(text) from public, anon;
grant execute on function public.zella_mask_booking_codes(text) to authenticated, service_role;

create or replace view public.sms_message_log with (security_invoker = false, security_barrier = true) as
  select s.id, s.business_id, s.customer_id, s.conversation_id, s.direction, s.status, s.from_number, s.to_number,
         public.zella_mask_booking_codes(s.message_body) as message_body, s.external_message_id, s.sent_at, s.delivered_at,
         s.metadata - 'body' - 'text' - 'html' - 'body_text' - 'body_html' as metadata, s.created_at, s.updated_at
    from public.sms_messages s
   where public.is_business_member(s.business_id) and public.zella_mfa_satisfied();
create or replace view public.email_message_log with (security_invoker = false, security_barrier = true) as
  select e.id, e.business_id, e.customer_id, e.conversation_id, e.direction, e.status, e.from_email, e.to_email, e.cc, e.bcc,
         public.zella_mask_booking_codes(e.subject) as subject, public.zella_mask_booking_codes(e.body_text) as body_text,
         public.zella_mask_booking_codes(e.body_html) as body_html, e.external_message_id, e.sent_at, e.delivered_at,
         e.metadata - 'body' - 'text' - 'html' - 'body_text' - 'body_html' as metadata, e.created_at, e.updated_at
    from public.email_messages e
   where public.is_business_member(e.business_id) and public.zella_mfa_satisfied();
revoke all on public.sms_message_log, public.email_message_log from public, anon;
grant select on public.sms_message_log, public.email_message_log to authenticated, service_role;

-- the three readers: only the expressions that return message text change, each found exactly once
do $$
declare f record; d text; r record;
begin
  for f in select * from (values
      ('public.zella_customer_timeline(uuid,uuid,integer)', '50474c644843f99f009704c922a482e5', jsonb_build_array(
         jsonb_build_array($a$'detail', left(coalesce(message_body, ''), 200)$a$, $b$'detail', left(public.zella_mask_booking_codes(coalesce(message_body, '')), 200)$b$),
         jsonb_build_array($a$'detail', left(coalesce(subject, ''), 200)$a$, $b$'detail', left(public.zella_mask_booking_codes(coalesce(subject, '')), 200)$b$))),
      ('public.zella_export_customer_data(uuid,uuid)', '7a8465080a749ac93b98bfbe361a3cd7', jsonb_build_array(
         jsonb_build_array($a$'body', m.message_body,$a$, $b$'body', public.zella_mask_booking_codes(m.message_body),$b$),
         jsonb_build_array($a$'subject', m.subject, 'body', m.body_text,$a$, $b$'subject', public.zella_mask_booking_codes(m.subject), 'body', public.zella_mask_booking_codes(m.body_text),$b$))),
      ('public.zella_admin_message_detail(text,uuid,boolean)', 'cab55531a0d6e395d60a19393008930b', jsonb_build_array(
         jsonb_build_array($a$jsonb_build_object('body', s.message_body)$a$, $b$jsonb_build_object('body', public.zella_mask_booking_codes(s.message_body))$b$),
         jsonb_build_array($a$'subject', e.subject,$a$, $b$'subject', public.zella_mask_booking_codes(e.subject),$b$),
         jsonb_build_array($a$jsonb_build_object('body', e.body_text)$a$, $b$jsonb_build_object('body', public.zella_mask_booking_codes(e.body_text))$b$)))
    ) v(sig, mine, reps) loop
    d := pg_get_functiondef(to_regprocedure(f.sig));
    if md5(d) = f.mine then continue; end if;
    for r in select x ->> 0 as old, x ->> 1 as new from jsonb_array_elements(f.reps) x loop
      if (length(d) - length(replace(d, r.old, ''))) / length(r.old) <> 1 then
        raise exception 'VERSION_MISMATCH: % does not have % exactly once', f.sig, r.old;
      end if;
      d := replace(d, r.old, r.new);
    end loop;
    execute d;
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then raise exception 'PATCH_FAILED: % is not this file''s version', f.sig; end if;
  end loop;
end $$;

commit;
