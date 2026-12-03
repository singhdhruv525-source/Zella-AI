-- Zella Voice: the read only stage for nonpayment (owner decision A3, 1 Dec 2026, docs/admin/OWNER_DECISIONS.md; BIL-6:
-- warnings, then read only, then suspension).
-- Purpose: a business that hasn't paid becomes read only for its own people before service is suspended. Worked out
-- from billing data alone, every time it is asked: nothing switches it on or off by hand or by a job, and paying (the
-- subscription leaving past due) ends it at once. While payments are off no Stripe subscription goes past due, so it
-- only reaches businesses whose stored subscription is already past due.
--   zella_billing_read_only_at(business) -> timestamptz or null (internal): the business's latest subscription is
--     past_due, grace_period or paused_nonpayment with past_due_since set; then read only starts at
--       Stripe: past_due_since + billing_rules.read_only_after_days (platform setting; default 3), never later than
--         the receptionist pause at billing_rules.pause_after_days (default 5; zella_billing_nonpayment_sweep);
--       other providers: past_due_since + payment_grace_days (default 7; zella_apply_payment_policy), before suspension
--         at payment_suspend_after_days (14).
--   zella_billing_read_only(business) -> boolean (internal): that moment has come.
--   zella_read_only_guard (trigger, before insert, update or delete) on the main CRM tables: customers, appointments,
--     crm_records, crm_tasks, callbacks, quotes, blocked_times, knowledge_items. A signed in person who isn't an active
--     Zella Voice admin, writing to a read only business, is refused with READ_ONLY_NONPAYMENT. An update that moves a
--     row to another business is refused when either the old or the new business is read only. Not refused:
--       - reads and exports (no write);
--       - writes with no signed in person: the AI receptionist, provider webhooks, workers, customer links (REL-3,
--         BIL-5: calls keep being answered and booked);
--       - opt-outs (NN-8, TEN-3): an update of a customer that only turns on do_not_call, do_not_sms, do_not_email,
--         do_not_contact or email suppression; consent tables are not guarded at all;
--       - Zella Voice admins.
--     Not guarded yet (follow-up): the other tenant tables the business app writes, such as automations, message
--     templates, staff, resources, records' child tables, conversations and settings.
-- Codes: READ_ONLY_NONPAYMENT. Version guard (DB-3): each function absent or this file's version, otherwise
-- VERSION_MISMATCH. Nothing existing is replaced. Safe to run twice.
-- Before applying, count the businesses it reaches at once (this query needs only what exists before the file; it
-- gives the same count as select count(*) from businesses b where public.zella_billing_read_only(b.id) after it):
--   select count(*) from (select distinct on (business_id) business_id, status, provider, past_due_since
--       from public.subscriptions order by business_id, created_at desc, id desc) s
--    where s.status in ('past_due', 'grace_period', 'paused_nonpayment') and s.past_due_since is not null
--      and s.past_due_since + make_interval(days => case when s.provider = 'stripe'
--            then least(greatest(coalesce((public.zella_setting('billing_rules', '{}'::jsonb) ->> 'read_only_after_days')::int, 3), 0),
--                       coalesce((public.zella_setting('billing_rules', '{}'::jsonb) ->> 'pause_after_days')::int, 5))
--            else (public.zella_setting('payment_grace_days', '7'))::text::integer end) <= now();
-- Verify: tests/billing_read_only/run.sh. Rollback: sql/rollback/zella_billing_read_only_rollback.sql (drops the
-- triggers and functions; no data is touched). Needs the owner's approval before it is applied to production.
begin;

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_billing_read_only_at(uuid)": "b4fbf0ac5f88e89113a1d31f005c2e65",
    "public.zella_billing_read_only(uuid)": "bbc760b4b1f2b69463e48b625b5546a5",
    "public.zella_read_only_guard()": "7095db7d0be07632ec9105f48723375c"
  }';
begin
  if to_regprocedure('public.zella_setting(text,jsonb)') is null or to_regclass('public.subscriptions') is null
     or to_regclass('public.platform_admins') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_billing_read_only_at(p_business_id uuid)
returns timestamptz language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; v_rules jsonb; v_pause int; v_after int;
begin
  select * into s from public.subscriptions where business_id = p_business_id order by created_at desc, id desc limit 1;
  if s.id is null or s.past_due_since is null or s.status not in ('past_due', 'grace_period', 'paused_nonpayment') then return null; end if;
  if s.provider = 'stripe' then
    v_rules := coalesce(public.zella_setting('billing_rules', '{}'::jsonb), '{}'::jsonb);
    v_pause := coalesce((v_rules ->> 'pause_after_days')::int, 5);
    v_after := least(greatest(coalesce((v_rules ->> 'read_only_after_days')::int, 3), 0), v_pause);
  else
    v_after := (public.zella_setting('payment_grace_days', '7'))::text::integer;
  end if;
  return s.past_due_since + make_interval(days => v_after);
end $$;

create or replace function public.zella_billing_read_only(p_business_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.zella_billing_read_only_at(p_business_id) <= now(), false);
$$;

create or replace function public.zella_read_only_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_biz uuid; o jsonb; n jsonb;
begin
  -- no signed in person: the AI receptionist, webhooks, workers and customer links keep working (REL-3, BIL-5)
  if auth.uid() is null then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'DELETE' then v_biz := old.business_id; else v_biz := new.business_id; end if;
  -- an update that moves a row to another business changes the old business's data too: both are checked
  if not public.zella_billing_read_only(v_biz)
     and not (tg_op = 'UPDATE' and old.business_id is distinct from new.business_id and public.zella_billing_read_only(old.business_id)) then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if exists (select 1 from public.platform_admins pa where pa.user_id = auth.uid() and pa.is_active) then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  -- opt-outs are always recorded (NN-8): an update that only turns opt-outs on
  if tg_table_name = 'customers' and tg_op = 'UPDATE' then
    o := to_jsonb(old); n := to_jsonb(new);
    if not exists (select 1 from jsonb_each(n) e
                    where e.key not in ('updated_at', 'do_not_call', 'do_not_sms', 'do_not_email', 'do_not_contact', 'email_suppressed_at', 'email_suppressed_reason')
                      and e.value is distinct from o -> e.key)
       and not exists (select 1 from unnest(array['do_not_call', 'do_not_sms', 'do_not_email', 'do_not_contact']) k
                        where coalesce((o ->> k)::boolean, false) and not coalesce((n ->> k)::boolean, false))
       and not (o ->> 'email_suppressed_at' is not null and n ->> 'email_suppressed_at' is null) then
      return new;
    end if;
  end if;
  raise exception 'READ_ONLY_NONPAYMENT' using hint = 'This business is read only until its overdue payment is made.';
end $$;

do $$
declare t text;
begin
  foreach t in array array['customers', 'appointments', 'crm_records', 'crm_tasks', 'callbacks', 'quotes', 'blocked_times', 'knowledge_items'] loop
    execute format('drop trigger if exists zella_read_only_guard on public.%I', t);
    execute format('create trigger zella_read_only_guard before insert or update or delete on public.%I for each row execute function public.zella_read_only_guard()', t);
  end loop;
end $$;

revoke all on function public.zella_billing_read_only_at(uuid), public.zella_billing_read_only(uuid), public.zella_read_only_guard()
  from public, anon, authenticated;
grant execute on function public.zella_billing_read_only_at(uuid), public.zella_billing_read_only(uuid) to service_role;

commit;
