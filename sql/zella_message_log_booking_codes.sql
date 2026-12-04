-- Mask phone booking authorization codes in member-readable outbound message history.
-- Apply after zella_caller_verification. The new triggers cover the SMS/email logger inserts
-- and email retry updates without replacing any logger version or changing its response.
-- The senders use the original prepared payload, so customers still receive their codes.
-- Verify with tests/security_fixes/message_log_booking_codes.sh on the isolated database.
-- Production: obtain owner approval and a restricted backup of affected rows before applying
-- the historical cleanup (DB-5). See sql/rollback/zella_message_log_booking_codes_rollback.sql.
begin;

create or replace function public.zella_mask_message_booking_code(p_text text)
returns text language sql immutable strict set search_path = '' as $$
  -- The code alphabet and wording come from zella_confirmation_code_line. Also match a
  -- suffix cut short by the logger's length limits. Six GSM characters keep full SMS codes
  -- the same length for segment counting.
  select pg_catalog.left(
    pg_catalog.regexp_replace(p_text, '(Your confirmation code is )([A-HJKMNP-Z2-9]{6}(?=\.)|[A-HJKMNP-Z2-9]{1,6}$)', '\1******', 'g'),
    pg_catalog.length(p_text))
$$;

create or replace function public.zella_mask_outbound_booking_code_trg()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'sms_messages' then
    new.message_body := public.zella_mask_message_booking_code(new.message_body);
  else
    new.subject := public.zella_mask_message_booking_code(new.subject);
    new.body_text := public.zella_mask_message_booking_code(new.body_text);
    new.body_html := public.zella_mask_message_booking_code(new.body_html);
  end if;
  return new;
end
$$;

revoke all on function public.zella_mask_message_booking_code(text), public.zella_mask_outbound_booking_code_trg()
  from public, anon, authenticated, service_role;

create or replace trigger zella_mask_outbound_booking_code
before insert or update of direction, message_body on public.sms_messages
for each row when (new.direction = 'outbound')
execute function public.zella_mask_outbound_booking_code_trg();

create or replace trigger zella_mask_outbound_booking_code
before insert or update of direction, subject, body_text, body_html on public.email_messages
for each row when (new.direction = 'outbound')
execute function public.zella_mask_outbound_booking_code_trg();

-- Rewrite only affected content. These updates don't touch status, so they don't book usage.
-- Read-time previews and customer timeline excerpts read the same masked rows.
update public.sms_messages
   set message_body = public.zella_mask_message_booking_code(message_body)
 where direction = 'outbound'
   and message_body is distinct from public.zella_mask_message_booking_code(message_body);

update public.email_messages
   set subject = public.zella_mask_message_booking_code(subject),
       body_text = public.zella_mask_message_booking_code(body_text),
       body_html = public.zella_mask_message_booking_code(body_html)
 where direction = 'outbound'
   and (subject is distinct from public.zella_mask_message_booking_code(subject)
     or body_text is distinct from public.zella_mask_message_booking_code(body_text)
     or body_html is distinct from public.zella_mask_message_booking_code(body_html));

commit;
