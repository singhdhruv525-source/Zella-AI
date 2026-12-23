-- Zella Voice: M1, "Your account is read only until {amount} is paid", queued once when an unpaid business reaches the
-- read only stage (owner decisions A3, P2 and C8: "Read only after 3 days unpaid", "Answering paused after 5 days
-- unpaid"; rules BIL-6, BIL-5, NN-11, ARC-5, AUT-3, SCL-2).
-- Purpose: the read only stage exists on claude/business-manage-backend (sql/zella_billing_read_only.sql). It is worked
--   out from billing data every time it is asked (zella_billing_read_only_at: past_due_since + billing_rules
--   .read_only_after_days, default 3, never after the pause), so no row changes at the moment it starts. The email
--   therefore comes from a database scheduled sweep (ARC-5):
--   zella_email_read_only_sweep(): Stripe subscriptions that are the business's latest, still past_due, whose read only
--     moment (the source's own zella_billing_read_only_at) has come and whose pause (past_due_since +
--     billing_rules.pause_after_days, default 5, as zella_billing_nonpayment_sweep reads it) has not. At most 200 a
--     run (SCL-2), those with their unpaid invoice on file first, then oldest first, skipping locked rows. For each, in
--     one transaction: one M1 intent (key email:M1:<subscription>:<past_due_since epoch>, so a later unpaid spell is a
--     new email) to the business's active owners (the billing rule), and one audit row billing.read_only_started
--     (DB-13). Facts: the unpaid invoice's number and amount due (an invoice of that subscription, never another
--     invoice of the business), the day it became read only and the pause moment, on the business's own clock in
--     American style with the zone named (AA21, AA27). Calls are still answered (BIL-5, REL-3), as the email says.
--     No unpaid invoice of that subscription with a number on file: nothing is queued (the email would have to make the
--     amount up, NN-11); a platform alert asks a person to look, and the next run tries again.
--   The pg_cron job zella_email_read_only_sweep, every 15 minutes. Nothing leaves the outbox while email_live is off.
--   Only Stripe subscriptions: the decided timings (3 and 5 days) are Stripe's. Other providers' grace (7 and 14 days)
--   gets no M1 until the owner decides its wording.
-- Dependencies, in apply order: sql/zella_email_must.sql (this branch), then sql/zella_billing_read_only.sql from
--   claude/business-manage-backend (ed54cc14). Absent or a different version: VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users. The sweep is server only (revoked from public, anon and
--   authenticated; granted to service_role).
-- Version guard (DB-3): the source function and the email call point must be the versions this file was written
--   against; the new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M1 section).
-- Rollback: sql/rollback/zella_email_read_only_rollback.sql (exact; queued emails and audit rows are kept).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here (email_live, NN-3).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $zlock$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $zlock$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  needs constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": ["f9d61af903511d6b1ba281d578fde579", "sql/zella_email_must.sql"],
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": ["f0f484ff5d3feca4811281b9ac7a1171", "sql/zella_location_number_billing.sql"],
    "public.zella_usd_text(bigint)": ["fcb6c7625eb245c5908a6345fac9aa6f", "sql/zella_stripe_emails.sql"],
    "public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)": ["5621f2af7308bd91ebba81e5052fd570", "the live platform alerts"],
    "public.zella_billing_read_only_at(uuid)": ["b4fbf0ac5f88e89113a1d31f005c2e65", "sql/zella_billing_read_only.sql (claude/business-manage-backend)"]
  }';
  owned constant jsonb := '{
    "public.zella_email_read_only_sweep()": "3241a76194b448b48e3b9c4631b7c092"
  }';
begin
  if to_regclass('public.billing_invoices') is null or to_regclass('public.subscriptions') is null then
    raise exception 'VERSION_MISMATCH: billing_invoices or subscriptions is missing';
  end if;
  for s in select jsonb_object_keys(needs) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) <> needs -> s ->> 0 then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against: apply % first', s, needs -> s ->> 1;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

create index if not exists subscriptions_past_due_since_idx on public.subscriptions (past_due_since) where status = 'past_due';

-- M1: once per unpaid spell, when the read only moment has come and the pause has not
create or replace function public.zella_email_read_only_sweep() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; inv record; v_pause_days int; v_pause timestamptz; v_ro timestamptz; v_key text; v_id uuid; n integer := 0;
begin
  v_pause_days := greatest(coalesce((coalesce(public.zella_setting('billing_rules', '{}'::jsonb), '{}'::jsonb) ->> 'pause_after_days')::int, 5), 0);
  for r in select s.id, s.business_id, s.past_due_since, s.external_subscription_id from public.subscriptions s
            where s.status = 'past_due' and s.provider = 'stripe' and s.past_due_since is not null
              and s.past_due_since > now() - make_interval(days => v_pause_days)
              and not exists (select 1 from public.subscriptions l where l.business_id = s.business_id and (l.created_at, l.id) > (s.created_at, s.id))
              and not exists (select 1 from public.billing_email_intents i where i.dedupe_key = 'email:M1:' || s.id || ':' || extract(epoch from s.past_due_since)::bigint)
            -- the ones with their unpaid invoice on file first, so held ones (alerted, retried each run) never crowd them out
            order by exists (select 1 from public.billing_invoices i where i.business_id = s.business_id and i.stripe_subscription_id = s.external_subscription_id
                               and i.status in ('open', 'payment_failed') and i.number is not null and coalesce(nullif(i.amount_due_minor, 0), i.total_minor) > 0) desc,
                     s.past_due_since, s.id
            limit 200 for update of s skip locked loop
    v_ro := public.zella_billing_read_only_at(r.business_id);
    v_pause := r.past_due_since + make_interval(days => v_pause_days);
    continue when v_ro is null or v_ro > now() or v_pause <= now();
    select i.number, coalesce(nullif(i.amount_due_minor, 0), i.total_minor) as due into inv from public.billing_invoices i
     where i.business_id = r.business_id and i.stripe_subscription_id = r.external_subscription_id   -- this subscription's own debt
       and i.status in ('open', 'payment_failed') and i.number is not null
     order by i.created_at desc, i.id desc limit 1;
    if inv.number is null or inv.due is null or inv.due <= 0 then
      perform public.zella_platform_alert('business_email_held', 'A read only email was not sent',
        'M1: the business is read only for an unpaid invoice, but no unpaid invoice with a number and an amount is on file.',
        'warning', r.business_id, 'm1:' || r.id || ':' || extract(epoch from r.past_due_since)::bigint, '{}'::jsonb);
      continue;
    end if;
    v_key := r.id || ':' || extract(epoch from r.past_due_since)::bigint;
    v_id := public.zella_business_email(r.business_id, 'M1', v_key, jsonb_build_object(
      'amount', public.zella_usd_text(inv.due), 'invoice', inv.number,
      'readOnlyAt', public.zella_business_time_text(r.business_id, v_ro, false),
      'pauseAt', public.zella_business_time_text(r.business_id, v_pause, true)), null);
    if v_id is not null then
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (r.business_id, null, 'billing.read_only_started', 'subscription', r.id, null,
              jsonb_build_object('read_only_at', v_ro, 'pause_at', v_pause, 'invoice', inv.number, 'email', v_id));
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.zella_email_read_only_sweep() from public, anon, authenticated;
grant execute on function public.zella_email_read_only_sweep() to service_role;

do $$ begin
  if exists (select 1 from pg_namespace where nspname = 'cron') and not exists (select 1 from cron.job where jobname = 'zella_email_read_only_sweep') then
    perform cron.schedule('zella_email_read_only_sweep', '*/15 * * * *', 'select public.zella_email_read_only_sweep()');
  end if;
end $$;

commit;
