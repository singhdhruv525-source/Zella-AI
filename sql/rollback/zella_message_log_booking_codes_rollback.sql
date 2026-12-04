-- Revert the schema additions in sql/zella_message_log_booking_codes.sql. Previously masked
-- history remains masked. An exact data restore requires the restricted pre-apply backup
-- and explicit owner approval because restoring those fields reopens the code exposure.
begin;

drop trigger if exists zella_mask_outbound_booking_code on public.sms_messages;
drop trigger if exists zella_mask_outbound_booking_code on public.email_messages;
drop function if exists public.zella_mask_outbound_booking_code_trg();
drop function if exists public.zella_mask_message_booking_code(text);

commit;
