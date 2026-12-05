-- F-05 under the other versions of the log functions (sql/zella_texting_sender.sql, sql/zella_texting_range_guard.sql,
-- sql/zella_business_email_send.sql): a dry run to another business's customer is refused, one to the business's own
-- customer is logged, and a retry under the same key can't change the destination. One transaction, rolled back. Fake values only.
\set ON_ERROR_STOP on
begin;
insert into public.industries (id, name, slug) values ('7e000000-0000-4000-8000-000000000001', 'Dispatch test industry', 'zt5-dispatch') on conflict do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('7e000000-0000-4000-8000-00000000000a', 'Business A', 'UTC', true, 'active', '7e000000-0000-4000-8000-000000000001'),
 ('7e000000-0000-4000-8000-00000000000b', 'Business B', 'UTC', true, 'active', '7e000000-0000-4000-8000-000000000001');
insert into public.customers (id, business_id, first_name, phone, email) values
 ('7e000000-0000-4000-8000-0000000000ca', '7e000000-0000-4000-8000-00000000000a', 'Ann', '(555) 555-0101', 'ann@example.com'),
 ('7e000000-0000-4000-8000-0000000000cb', '7e000000-0000-4000-8000-00000000000b', 'Bea', '+15555550102', 'bea@example.com');
set local role service_role;
do $$ declare r jsonb; begin
  begin
    r := public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', '+15555550102', null, 'zt5', 'zt5-chain-sms-mix', 'dry_run', '{}');
    raise exception 'Assert sms to B''s customer was accepted: %', r;
  exception when others then if sqlerrm not like 'DESTINATION_MISMATCH%' then raise; end if; end;
  begin
    r := public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'bea@example.com', null, 's', 't', null, 'zt5-chain-email-mix', 'dry_run', '{}');
    raise exception 'Assert email to B''s customer was accepted: %', r;
  exception when others then if sqlerrm not like 'DESTINATION_MISMATCH%' then raise; end if; end;
  r := public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', '+15555550101', null, 'zt5', 'zt5-chain-sms-ok', 'dry_run', '{}');
  if r ->> 'duplicate' is distinct from 'false' then raise exception 'Assert sms to A''s customer: %', r; end if;
  r := public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'ann@example.com', null, 's', 't', null, 'zt5-chain-email-ok', 'dry_run', '{}');
  if r ->> 'duplicate' is distinct from 'false' then raise exception 'Assert email to A''s customer: %', r; end if;
  -- a failed email tried again under the same key, naming B's customer: refused; naming A's customer: requeued
  update public.email_messages set status = 'failed' where metadata ->> 'dedupe_key' = 'zt5-chain-email-ok';
  begin
    r := public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'bea@example.com', null, 's', 't', null, 'zt5-chain-email-ok', 'queued', '{}');
    raise exception 'Assert retry to B''s customer was accepted: %', r;
  exception when others then if sqlerrm not like 'DESTINATION_MISMATCH%' then raise; end if; end;
  r := public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'ann@example.com', null, 's', 't', null, 'zt5-chain-email-ok', 'queued', '{}');
  if r ->> 'status' is distinct from 'queued' then raise exception 'Assert retry to A''s customer: %', r; end if;
  if (select to_email from public.email_messages where metadata ->> 'dedupe_key' = 'zt5-chain-email-ok') is distinct from 'ann@example.com' then raise exception 'Assert stored destination'; end if;
end $$;
select 'PASS chain';
rollback;
