-- Zella Voice: the payment stop says calls are forwarded only when they are (owner decisions D-76 and D-126;
-- docs/PAYMENTS_ARCHITECTURE.md A17 G-37; rules NN-11, ARC-7, TEN-3, TEN-14, UX-1).
-- Purpose: while a business is stopped for payment, its calls are forwarded to its own fallback number (D-76). With no
-- valid number the call ends politely and Zella Voice gets an urgent alert (D-126). The paused words ("Calls go to your
-- own phone", "Calls are being forwarded to your own phone") were said in both cases, which is untrue without a number.
--   1. zella_payment_stop_state(business) (sql/zella_payment_stop_renewal.sql's version, archived first) also answers
--      has_fallback_number while paused: true when the call gate (zella_call_gate, sql/zella_payment_stop_calls.sql)
--      forwards the business's calls, false when they end politely; null when not paused (or a dry run). It is the
--      gate's own answer, not a second copy of the lookup (ARC-7): a valid E.164 number that is not a Zella Voice number
--      and not the business line that forwards to Zella Voice. Locations (TEN-14): the gate decides per business and
--      no call routing reads a location yet (sql/zella_locations.sql, LO14), so every call to every location's numbers
--      gets the same answer; a fallback number changed at one location only is not used by the stop, so it is not
--      counted. When call routing starts to read locations, this answer must become "every active location forwards".
--   2. zella_payment_stop_notify_due (the same file's version, archived first): the urgent notice's title says calls
--      are forwarded only when the gate forwards them; otherwise "Your AI receptionist is not answering calls." (draft
--      words, for the screen team's UX writer, conduct 27). Everything else is unchanged.
-- Who can do what after it: unchanged. zella_payment_stop_state stays for the business's active members and Zella Voice
-- admins (TEN-3); the job stays server only (SEC-7). No grants change (same signatures).
-- Dependencies: sql/zella_payment_stop_calls.sql (R12c) and sql/zella_payment_stop_renewal.sql (R12f), built, not
-- applied. Version guard (DB-3): each function is exactly the version R12f makes (archived first) or this file's,
-- otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock and then the
-- zella_billing_chain lock. Safe to run twice.
-- Verify: tests/payment_stop_fallback/run.sh. Rollback: sql/rollback/zella_payment_stop_fallback_rollback.sql (exact; it
-- goes before R12f's rollback, which refuses while this file is applied).
-- Needs the owner's approval before it is applied to production (NN-4); payment_stop_live stays off (D-125).
begin;
do $$ begin   -- read committed only: a statement after the locks below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_payment_stop_notify_due(integer)": ["b5b60ebef9ca75f380451c7299e61814", "25a0e7ec185928cdc6111045f5d3312e"],
    "public.zella_payment_stop_state(uuid)": ["5c18e5d16c84b5208e9823b8166c86a9", "03249354dd2563a3d79a6b7f3eec03c8"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_call_gate(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_payment_stop_calls.sql and sql/zella_payment_stop_renewal.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_payment_stop_renewal.sql first)', s;
    end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_payment_stop_fallback', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
end $$;

-- 2. the notice job: "forwarded" only when the calls are (D-126, NN-11)
create or replace function public.zella_payment_stop_notify_due(p_limit integer default 50) returns integer
language plpgsql security definer set search_path = public as $$
declare
  r record; v jsonb; v_mode text; v_since timestamptz; v_done boolean; m record; v_told integer; n integer := 0; v_renewal boolean;
  v_fwd boolean;   -- zella_payment_stop_fallback: calls really go to the business's own number (G-37)
  -- the switch, read once for choosing candidates; each business is then decided by the one check
  v_live boolean := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'payment_stop_live'), false);
begin
  for r in select c.business_id from (
             -- the start as the one check gives it (an unpaid renewal with auto pay off keeps the renewal moment)
             select s.business_id, case when s.provider = 'stripe' and s.metadata ->> 'collection_method' = 'send_invoice'
                                             and s.current_period_end is not null and now() >= s.current_period_end
                                        then s.current_period_end else coalesce(s.past_due_since, s.status_changed_at) end as since
               from public.subscriptions s
              where s.status in ('past_due', 'paused_nonpayment')
             union all   -- zella_payment_stop_renewal: automatic payment off, the renewal moment passed (D-137)
             select s.business_id, s.current_period_end from public.subscriptions s
              where s.provider = 'stripe' and s.status in ('active', 'renewal_due') and (s.metadata ->> 'collection_method') = 'send_invoice'
                and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)   -- the check rejects these
                and s.current_period_end <= now()) c
            where not exists (select 1 from public.payment_stop_notices x
                               where x.business_id = c.business_id and x.stop_since = c.since
                                 and x.mode = case when v_live then 'sent' else 'dry_run' end)
            order by c.since, c.business_id
            limit greatest(1, least(coalesce(p_limit, 50), 200)) loop
    v := public.zella_payment_stop(r.business_id);
    continue when not coalesce((v ->> 'stopped')::boolean, false) or v ->> 'since' is null;
    v_mode := case when (v ->> 'enforced')::boolean then 'sent' else 'dry_run' end;
    v_since := (v ->> 'since')::timestamptz;
    v_renewal := v ->> 'reason' = 'renewal_unpaid';
    -- zella_payment_stop_fallback: the call gate's own number (ARC-7), so the words say forwarded only when calls are
    v_fwd := (public.zella_call_gate(r.business_id) ->> 'number') is not null;
    insert into public.payment_stop_notices (business_id, stop_since, mode) values (r.business_id, v_since, v_mode)
      on conflict do nothing returning true into v_done;
    continue when v_done is null;   -- already recorded (another run): never told twice (AUT-3)
    n := n + 1;
    if v_mode = 'sent' then
      v_told := 0;
      for m in select bm.user_id, bm.role from public.business_members bm
                where bm.business_id = r.business_id and bm.status = 'active' and bm.role in ('owner', 'admin') loop
        -- one row per person: in the app, and the existing urgent email and text alerts (no amounts or personal data);
        -- an unpaid renewal bill never says a payment failed (NN-11)
        perform public.zella_notify(r.business_id, 'payment_stopped',
          -- zella_payment_stop_fallback: with no number to forward to, the call ends politely (D-126), never "forwarded"
          case when v_renewal then 'Your plan bill is unpaid. ' else 'Your plan payment failed. ' end
            || case when v_fwd then 'Calls are being forwarded to your own phone.' else 'Your AI receptionist is not answering calls.' end,
          case when v_renewal then 'Your AI receptionist stopped answering on your renewal date and automations are paused until the bill is paid. '
               else 'Your AI receptionist has stopped answering and automations are paused until the payment is made. ' end
            || case when m.role = 'owner' then 'Pay now on the Billing page to turn everything back on.'
                    else 'An owner can pay on the Billing page to turn everything back on.' end,
          'urgent', case when m.role = 'owner' then 'settings/billing/invoices' end, null, m.user_id);
        v_told := v_told + 1;
      end loop;
      update public.payment_stop_notices set recipients = v_told
       where business_id = r.business_id and stop_since = v_since and mode = 'sent';
    end if;
  end loop;
  return n;
end $$;

-- 1. the state members read: has_fallback_number while paused (G-37)
create or replace function public.zella_payment_stop_state(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  if auth.uid() is null or not (public.zella_is_member(p_business)
       or exists (select 1 from public.platform_admins pa where pa.user_id = auth.uid() and pa.is_active)) then
    raise exception 'NOT_ALLOWED';
  end if;
  v := public.zella_payment_stop(p_business);
  return jsonb_build_object('paused', coalesce((v ->> 'enforced')::boolean, false),
                            'since', case when (v ->> 'enforced')::boolean then v -> 'since' end,
                            -- zella_payment_stop_renewal: renewal_unpaid, past_due or paused_nonpayment, while paused
                            'reason', case when (v ->> 'enforced')::boolean then v -> 'reason' end,
                            -- zella_payment_stop_fallback (G-37, D-76, D-126): while paused, whether the business's calls
                            -- are forwarded to its own number, from the call gate's own answer (ARC-7: a valid number that
                            -- never rings back into Zella Voice). The gate decides per business, so one answer covers the
                            -- calls to every location's numbers (TEN-14). Null when not paused: nothing is claimed.
                            'has_fallback_number', case when (v ->> 'enforced')::boolean
                                                        then (public.zella_call_gate(p_business) ->> 'number') is not null end);
end $$;
commit;
