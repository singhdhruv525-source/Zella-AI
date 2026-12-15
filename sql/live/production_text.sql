-- Zella Voice, TEST BUILD ONLY (tests/lib/build_live.sh): production's exact text of 11 functions (comments removed)
-- and of zella_admin_scheduler_health (a copying slip, fixed later in the manifest; see its block at the end).
-- Production holds the 11 with their comments removed (same logic, checked 12 Dec 2026: removing the comments from the
-- repository's text gives production's md5 exactly). sql/live/fingerprint.sql ignores comments, so the build matched the
-- fingerprint without this, but files whose version guard checks an exact md5 (04c, zella_business_clock) passed here
-- and would refuse in production. Each block swaps in production's text only when the function is exactly the
-- repository's version, and checks the result. Never applied to production.
do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_accept_my_invitations()'))) = 'd7649fe0f057b69d8643c4f84ff8dbef' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_accept_my_invitations()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_user uuid := auth.uid(); v_email text; v_count integer;
begin
  if v_user is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_session_proved_email() then return 0; end if;
  select lower(u.email) into v_email from auth.users u where u.id = v_user;
  with activated as (
    update business_members m set status = 'active'
      from businesses b
     where m.business_id = b.id and m.user_id = v_user and m.status = 'invited' and b.cancelled_at is null
       and (not exists (select 1 from business_invitations i where i.business_id = m.business_id and i.auth_user_id = v_user and i.role = 'owner')
            or exists (select 1 from business_invitations i where i.business_id = m.business_id and i.auth_user_id = v_user and i.role = 'owner'
                         and i.status in ('pending', 'sent') and (i.expires_at is null or i.expires_at > now()) and lower(i.email) = v_email))
    returning m.business_id),
  accepted as (
    update business_invitations i set status = 'accepted', accepted_at = now(), updated_at = now()
     where i.auth_user_id = v_user and i.status in ('pending', 'sent') and i.business_id in (select business_id from activated)
    returning i.business_id, i.email),
  logged as (
    insert into audit_logs (user_id, action, business_id, entity_type, new_data)
    select v_user, 'invitation.accepted', a.business_id, 'business_invitation', jsonb_build_object('email', a.email) from accepted a
    returning 1)
  select count(*) into v_count from activated;
  return v_count;
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_accept_my_invitations()'))) <> '13e7b4a7af6cadb5b897d7bb74ac297b' then
      raise exception 'production text of zella_accept_my_invitations did not come out as 13e7b4a7af6cadb5b897d7bb74ac297b';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_accept_staff_invitations_v2()'))) = '3f72c3b4acbe1033233f804cdf380285' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_accept_staff_invitations_v2()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := auth.uid(); v_email text; v_proved boolean := public.zella_session_proved_email();
  i record; n_ok integer := 0; n_wait integer := 0; n_exp integer := 0; v_errors jsonb := '[]'::jsonb;
begin
  if v_user is null then raise exception 'NOT_SIGNED_IN'; end if;
  select lower(u.email) into v_email from auth.users u where u.id = v_user;
  with x as (
    update public.business_invitations set status = 'expired', updated_at = now()
     where auth_user_id = v_user and status in ('pending', 'sent') and role <> 'owner' and expires_at is not null and expires_at <= now()
    returning 1)
  select count(*) into n_exp from x;
  for i in select * from public.business_invitations
            where auth_user_id = v_user and status in ('pending', 'sent') and role <> 'owner'
              and (expires_at is null or expires_at > now())
            order by created_at for update loop
    if v_email is null or v_email <> lower(i.email) then
      v_errors := v_errors || jsonb_build_object('invitation_id', i.id, 'reason', 'EMAIL_CHANGED');
      continue;
    end if;
    if exists (select 1 from public.businesses where id = i.business_id and cancelled_at is not null) then
      v_errors := v_errors || jsonb_build_object('invitation_id', i.id, 'reason', 'BUSINESS_CLOSED');
      continue;
    end if;
    if not v_proved then n_wait := n_wait + 1; continue; end if;
    begin
      insert into public.business_members (business_id, user_id, role, status) values (i.business_id, v_user, i.role, 'active')
      on conflict (business_id, user_id) do update set status = 'active', role = excluded.role
        where public.business_members.status <> 'active';
      update public.business_invitations set status = 'accepted', accepted_at = now(), updated_at = now() where id = i.id;
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
      values (i.business_id, v_user, 'invitation.accepted', 'business_invitation', i.id, jsonb_build_object('email', i.email, 'role', i.role));
      if i.invited_by is not null then
        perform public.zella_notify(i.business_id, 'staff_joined', i.owner_name || ' joined your team', 'They signed in as ' || i.role || '.', 'info', 'settings', null, i.invited_by);
      end if;
      n_ok := n_ok + 1;
    exception when others then
      v_errors := v_errors || jsonb_build_object('invitation_id', i.id, 'reason', left(sqlerrm, 120));
    end;
  end loop;
  if not v_proved then
    n_wait := n_wait + (select count(*) from public.business_members m join public.businesses b on b.id = m.business_id
                         where m.user_id = v_user and m.status = 'invited' and b.cancelled_at is null);
  end if;
  return jsonb_build_object('accepted', n_ok, 'needs_email_link', n_wait, 'expired', n_exp, 'errors', v_errors);
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_accept_staff_invitations_v2()'))) <> 'c448d01ee3f05993abc1bb5473594b1e' then
      raise exception 'production text of zella_accept_staff_invitations_v2 did not come out as c448d01ee3f05993abc1bb5473594b1e';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_apply_billing_event(uuid)'))) = '5830d2af1e220689023242374187a0d5' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_apply_billing_event(p_event_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  e public.billing_events; a jsonb; s record; v_biz uuid; v_plan uuid; v_res text := 'processed';
  v_type text; v_sub_ext text; v_pay text; v_cur text; v_minor bigint; v_at timestamptz; v_newer boolean; v_pay_row record;
begin
  select * into e from public.billing_events where id = p_event_id for update;
  if not found then return 'ignored'; end if;
  if e.status in ('processed', 'ignored') then return 'duplicate'; end if;
  a := coalesce(e.args, '{}'::jsonb);
  v_type := e.type; v_sub_ext := nullif(a ->> 'external_subscription_id', ''); v_pay := nullif(a ->> 'external_payment_id', '');
  v_cur := lower(nullif(a ->> 'currency', '')); v_minor := nullif(a ->> 'amount_minor', '')::bigint; v_at := e.event_created_at;

  begin
    v_biz := nullif(a ->> 'business_id', '')::uuid;
    if v_sub_ext is null and v_biz is null and v_pay is not null then
      select pm.business_id into v_biz from public.payments pm where pm.provider = e.provider and pm.external_payment_id = v_pay;
    end if;
    select * into s from public.subscriptions
     where (v_sub_ext is not null and external_subscription_id = v_sub_ext)
        or (v_sub_ext is null and v_biz is not null and business_id = v_biz)
     order by created_at desc limit 1 for update;
    if s.id is null then
      update public.billing_events set status = 'pending', attempts = attempts + 1, error = 'no_matching_subscription',
             next_attempt_at = now() + least(interval '6 hours', interval '1 minute' * power(2, least(attempts, 9)))
       where id = e.id;
      return 'pending';
    end if;
    v_biz := s.business_id;
    v_newer := v_at is null or s.billing_event_at is null or v_at >= s.billing_event_at;

    if v_type in ('payment_succeeded', 'payment_failed') then
      if v_minor is null or v_minor < 0 or v_cur is null or v_cur !~ '^[a-z]{3}$' then raise exception 'BAD_AMOUNT'; end if;
      if not (upper(v_cur) = any (array['USD','CAD','GBP','EUR','AUD'])) then
        perform public.zella_platform_alert('billing_currency', 'A payment arrived in an unsupported currency', upper(v_cur), 'warning', v_biz, 'billing_currency:' || v_cur);
      end if;
      select * into v_pay_row from public.payments where provider = e.provider and external_payment_id = v_pay for update;
      if v_type = 'payment_succeeded' then
        if v_pay_row.id is null then
          insert into public.payments (business_id, subscription_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at)
          values (v_biz, s.id, public.zella_minor_to_amount(v_minor, v_cur), v_minor, v_cur, 'succeeded', e.provider, v_pay, coalesce(v_at, now()));
        elsif v_pay_row.status in ('pending', 'processing', 'failed') then
          update public.payments set status = 'succeeded', amount = public.zella_minor_to_amount(v_minor, v_cur), amount_minor = v_minor, currency = v_cur,
                 failure_reason = null, paid_at = coalesce(v_at, now()), updated_at = now() where id = v_pay_row.id;
        end if;
        if v_newer then
          perform public.zella_record_payment_result(v_biz, true, v_pay, null);
          update public.subscriptions set billing_event_at = coalesce(v_at, billing_event_at),
                 current_period_start = coalesce(nullif(a ->> 'period_start', '')::timestamptz, current_period_start),
                 current_period_end = coalesce(nullif(a ->> 'period_end', '')::timestamptz, current_period_end) where id = s.id;
          perform public.zella_notify_owners(v_biz, 'payment_received', 'Payment received', 'Thank you. Your payment went through and your account is up to date.', 'info', 'settings');
        end if;
      else
        if v_pay_row.id is null then
          insert into public.payments (business_id, subscription_id, amount, amount_minor, currency, status, provider, external_payment_id, failure_reason)
          values (v_biz, s.id, public.zella_minor_to_amount(v_minor, v_cur), v_minor, v_cur, 'failed', e.provider, v_pay, left(a ->> 'reason', 300));
        elsif v_pay_row.status in ('pending', 'processing', 'failed') then
          update public.payments set failure_reason = left(a ->> 'reason', 300), updated_at = now() where id = v_pay_row.id;
        end if;
        if v_newer and coalesce(v_pay_row.status, 'failed') not in ('succeeded', 'refunded') then
          perform public.zella_record_payment_result(v_biz, false, v_pay, coalesce(a ->> 'reason', 'Payment failed'));
          update public.subscriptions set billing_event_at = coalesce(v_at, billing_event_at) where id = s.id;
          perform public.zella_notify_owners(v_biz, 'payment_failed', 'Your payment did not go through', 'Please update your billing details so your service is not interrupted.', 'urgent', 'settings');
        end if;
      end if;

    elsif v_type = 'subscription_renewed' then
      if v_newer then
        update public.subscriptions set status = 'active', billing_event_at = coalesce(v_at, billing_event_at),
               current_period_start = coalesce(nullif(a ->> 'period_start', '')::timestamptz, current_period_start),
               current_period_end = coalesce(nullif(a ->> 'period_end', '')::timestamptz, current_period_end) where id = s.id;
      else
        update public.billing_events set error = 'older_than_current_state' where id = e.id;
      end if;

    elsif v_type = 'subscription_cancelled' then
      if v_newer then
        update public.subscriptions set status = 'cancelled', cancelled_at = coalesce(cancelled_at, now()), billing_event_at = coalesce(v_at, billing_event_at)
         where id = s.id and status <> 'cancelled';
        if found then
          perform public.zella_notify_owners(v_biz, 'subscription_cancelled', 'Your subscription was cancelled', 'Your plan has been cancelled. Contact support if this is a mistake.', 'warning', 'settings');
        end if;
      else
        update public.billing_events set error = 'older_than_current_state' where id = e.id;
      end if;

    elsif v_type in ('payment_reversed', 'payment_refunded_partial', 'payment_disputed', 'dispute_won') then
      select * into v_pay_row from public.payments where provider = e.provider and external_payment_id = v_pay and business_id = v_biz for update;
      if v_pay_row.id is null then
        update public.billing_events set status = 'pending', attempts = attempts + 1, error = 'no_matching_payment',
               next_attempt_at = now() + least(interval '6 hours', interval '1 minute' * power(2, least(attempts, 9))) where id = e.id;
        return 'pending';
      end if;
      if v_type = 'payment_reversed' then
        update public.payments set status = 'refunded', updated_at = now(),
               metadata = metadata || jsonb_build_object('reversal', left(a ->> 'reason', 120), 'refunded_minor', coalesce(nullif(a ->> 'refund_minor', '')::bigint, v_pay_row.amount_minor))
         where id = v_pay_row.id and status = 'succeeded';
        perform public.zella_platform_alert('payment_reversed', 'A payment was refunded or a dispute was lost', left(a ->> 'reason', 300), 'warning', v_biz, 'payment_reversed:' || coalesce(v_pay, ''));
      elsif v_type = 'payment_refunded_partial' then
        update public.payments set updated_at = now(), metadata = metadata || jsonb_build_object('refunded_minor', nullif(a ->> 'refund_minor', '')::bigint)
         where id = v_pay_row.id;
        perform public.zella_platform_alert('payment_partial_refund', 'Part of a payment was refunded', left(a ->> 'reason', 300), 'info', v_biz, 'payment_partial_refund:' || coalesce(v_pay, ''));
      elsif v_type = 'payment_disputed' then
        update public.payments set updated_at = now(), metadata = metadata || jsonb_build_object('disputed', true) where id = v_pay_row.id;
        perform public.zella_platform_alert('payment_disputed', 'A payment is disputed', left(a ->> 'reason', 300), 'warning', v_biz, 'payment_disputed:' || coalesce(v_pay, ''));
      else
        update public.payments set updated_at = now(), metadata = metadata - 'disputed' || jsonb_build_object('dispute', 'won') where id = v_pay_row.id;
      end if;

    elsif v_type = 'plan_changed' then
      select id into v_plan from public.plans where slug = a ->> 'plan' and is_active;
      if v_plan is null then v_res := 'ignored'; update public.billing_events set error = 'unknown_plan' where id = e.id;
      elsif v_newer then update public.subscriptions set plan_id = v_plan, billing_event_at = coalesce(v_at, billing_event_at) where id = s.id;
      end if;
    else
      v_res := 'ignored'; update public.billing_events set error = 'unknown_type' where id = e.id;
    end if;

    update public.billing_events set status = v_res, business_id = v_biz, subscription_id = s.id, processed_at = now(),
           error = case when v_res = 'processed' and error in ('no_matching_subscription', 'no_matching_payment') then null else error end
     where id = e.id;
    return v_res;
  exception when others then
    update public.billing_events set status = 'failed', attempts = attempts + 1, error = left(sqlerrm, 300),
           next_attempt_at = now() + least(interval '6 hours', interval '1 minute' * power(2, least(attempts, 9))) where id = e.id;
    perform public.zella_platform_alert('billing_event_failed', 'A billing event could not be applied', left(sqlerrm, 200), 'urgent', v_biz, 'billing_event_failed');
    return 'failed';
  end;
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_apply_billing_event(uuid)'))) <> '297fc891f36b5d1b7df661ebd43b5d4a' then
      raise exception 'production text of zella_apply_billing_event did not come out as 297fc891f36b5d1b7df661ebd43b5d4a';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_approval_decide(uuid,text,text,uuid,text,uuid)'))) = '18bcf034b8fb1210c0b2db3d6627dca2' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_approval_decide(p_id uuid, p_decision text, p_method text, p_approver_customer_id uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_file_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a public.record_approvals; r public.crm_records; ty public.crm_record_types; rel uuid; moved boolean := false;
begin
  select * into a from public.record_approvals where id = p_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  r := public.zella_workflow_record(a.record_id, a.kind = 'refund');
  select * into a from public.record_approvals where id = p_id for update;
  if a.status <> 'requested' then raise exception 'CHANGED'; end if;
  if p_decision not in ('approved', 'declined') then raise exception 'NOT_VALID'; end if;
  if a.expires_on is not null and a.expires_on < current_date then raise exception 'EXPIRED'; end if;
  if p_file_id is not null and not exists (select 1 from public.crm_record_files f where f.id = p_file_id and f.record_id = r.id and f.removed_at is null) then raise exception 'NOT_VALID'; end if;
  if a.kind = 'refund' then
    if p_method is distinct from 'internal' or p_approver_customer_id is not null then raise exception 'NOT_VALID'; end if;
  else
    if p_method is null or p_method = 'internal' then raise exception 'NOT_VALID'; end if;
    rel := public.zella_approval_approver(r, p_approver_customer_id);
  end if;
  update public.record_approvals set status = p_decision, method = p_method, approver_customer_id = p_approver_customer_id, approver_relationship_id = rel,
    file_id = p_file_id, decided_by = auth.uid(), decided_at = now(), note = coalesce(nullif(btrim(p_note), ''), note), updated_at = now() where id = a.id;
  if a.charge_id is not null then
    update public.customer_charges set status = case p_decision when 'approved' then 'accepted' else 'declined' end, updated_at = now()
     where id = a.charge_id and kind = 'estimate' and status in ('proposed', 'accepted', 'declined');
    if not found then raise exception 'CHANGED'; end if;
  end if;
  select * into ty from public.crm_record_types where business_id = r.business_id and key = r.type_key;
  if a.kind in ('estimate', 'contract', 'engagement', 'treatment_plan', 'endorsement') then
    moved := public.zella_workflow_move(r, ty.workflow ->> case p_decision when 'approved' then 'approved_status' else 'declined_status' end, 'approval ' || p_decision);
  end if;
  perform public.zella_workflow_log(r.business_id, r.id, 'approval', initcap(p_decision) || ': ' || a.title, 'record_approval', a.id,
    jsonb_build_object('decision', p_decision, 'method', p_method, 'approver_customer_id', p_approver_customer_id, 'relationship_id', rel, 'charge_id', a.charge_id));
  return jsonb_build_object('id', a.id, 'status', p_decision, 'record_moved', moved);
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_approval_decide(uuid,text,text,uuid,text,uuid)'))) <> '7e735319abb625bc1969d29d48809a9b' then
      raise exception 'production text of zella_approval_decide did not come out as 7e735319abb625bc1969d29d48809a9b';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_approval_request(uuid,text,text,bigint,text,date,uuid,text)'))) = '1e4c04ec4fb1d5b0c163335ff4139d5c' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_approval_request(p_record_id uuid, p_kind text, p_title text, p_amount_minor bigint DEFAULT NULL::bigint, p_currency text DEFAULT NULL::text, p_expires_on date DEFAULT NULL::date, p_charge_id uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.crm_records; c public.customer_charges; v uuid;
begin
  r := public.zella_workflow_record(p_record_id, p_kind = 'refund');
  if p_expires_on is not null and p_expires_on < current_date then raise exception 'BAD_DATE'; end if;
  if p_charge_id is not null then
    select * into c from public.customer_charges where id = p_charge_id;
    if not found or c.business_id <> r.business_id or c.kind <> 'estimate' or c.status <> 'proposed' or p_kind <> 'estimate' then raise exception 'NOT_VALID'; end if;
    if p_amount_minor is null then p_amount_minor := c.amount_minor; p_currency := c.currency; end if;
  end if;
  insert into public.record_approvals (business_id, record_id, charge_id, kind, title, amount_minor, currency, expires_on, requested_by, note)
  values (r.business_id, r.id, p_charge_id, p_kind, btrim(p_title), p_amount_minor, upper(nullif(btrim(p_currency), '')), p_expires_on, auth.uid(), nullif(btrim(p_note), ''))
  returning id into v;
  perform public.zella_workflow_log(r.business_id, r.id, 'approval', 'Approval asked for: ' || btrim(p_title), 'record_approval', v,
    jsonb_build_object('kind', p_kind, 'amount_minor', p_amount_minor, 'currency', p_currency, 'charge_id', p_charge_id));
  if p_kind in ('estimate', 'contract', 'engagement', 'treatment_plan', 'endorsement') then
    perform public.zella_workflow_move(r, (select t.workflow ->> 'requested_status' from public.crm_record_types t where t.business_id = r.business_id and t.key = r.type_key), 'approval asked for');
  end if;
  return v;
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_approval_request(uuid,text,text,bigint,text,date,uuid,text)'))) <> 'e9a54167e4039e511d0825b759279df4' then
      raise exception 'production text of zella_approval_request did not come out as e9a54167e4039e511d0825b759279df4';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_child_business_id_trg()'))) = '5a2cc73e9d561b8e38b1dab7199dbf33' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_child_business_id_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_parent text := tg_argv[0]; v_key text := tg_argv[1]; v_ref uuid; v_biz uuid;
begin
  v_ref := nullif(to_jsonb(new) ->> v_key, '')::uuid;
  execute format('select business_id from public.%I where id = $1 for no key update', v_parent) into v_biz using v_ref;
  if v_biz is null then
    raise exception 'TENANT_MISMATCH: %.% does not point to an existing %', tg_table_name, v_key, v_parent using errcode = '23503';
  end if;
  if new.business_id is not null and new.business_id <> v_biz then
    raise exception 'TENANT_MISMATCH: %.business_id is not the business of its %', tg_table_name, v_parent using errcode = '23514';
  end if;
  new.business_id := v_biz;
  return new;
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_child_business_id_trg()'))) <> '6348aa796986012cdaaf9a3baa6c3920' then
      raise exception 'production text of zella_child_business_id_trg did not come out as 6348aa796986012cdaaf9a3baa6c3920';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_credit_add(uuid,text,integer,uuid,text,integer)'))) = '82fbeb4ac7f8500b00a8cd7aa8a574a9' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_credit_add(p_record_id uuid, p_kind text, p_units integer, p_appointment_id uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_expected_balance integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.crm_records; ty public.crm_record_types; bal int; v uuid; moved boolean := false;
begin
  if p_kind not in ('grant', 'use', 'refund', 'expire') then raise exception 'NOT_VALID'; end if;
  r := public.zella_workflow_record(p_record_id, p_kind in ('grant', 'expire'));
  select * into ty from public.crm_record_types where business_id = r.business_id and key = r.type_key;
  if ty.workflow -> 'credits' is null then raise exception 'NOT_VALID'; end if;
  bal := public.zella_credit_balance(r.id);
  if p_expected_balance is not null and p_expected_balance <> bal then raise exception 'CHANGED'; end if;
  if p_kind = 'use' and r.status = any (ty.closed_statuses) then raise exception 'NOT_OPEN'; end if;
  if p_kind in ('use', 'expire') and coalesce(p_units, 0) > bal then raise exception 'NO_CREDITS'; end if;
  if p_kind = 'refund' and coalesce(p_units, 0) > (select coalesce(sum(case kind when 'use' then units when 'refund' then -units else 0 end), 0)
                                                     from public.record_credits where record_id = r.id) then raise exception 'MORE_THAN_USED'; end if;
  if p_appointment_id is not null and not exists (select 1 from public.appointments ap where ap.id = p_appointment_id and ap.business_id = r.business_id) then raise exception 'NOT_VALID'; end if;
  begin
    insert into public.record_credits (business_id, record_id, kind, units, appointment_id, note, actor)
    values (r.business_id, r.id, p_kind, p_units, p_appointment_id, nullif(btrim(p_note), ''), auth.uid()) returning id into v;
  exception when unique_violation then raise exception 'ALREADY_USED';
  end;
  bal := public.zella_credit_balance(r.id);
  if bal = 0 and p_kind in ('use', 'expire') then moved := public.zella_workflow_move(r, ty.workflow #>> '{credits,used_up_status}', 'no credits left'); end if;
  perform public.zella_workflow_log(r.business_id, r.id, 'credit', initcap(p_kind) || ' ' || p_units || ' ' || coalesce(ty.workflow #>> '{credits,unit}', 'credits') || ' · ' || bal || ' left',
    'record_credit', v, jsonb_build_object('kind', p_kind, 'units', p_units, 'balance', bal, 'appointment_id', p_appointment_id));
  return jsonb_build_object('id', v, 'balance', bal, 'record_moved', moved);
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_credit_add(uuid,text,integer,uuid,text,integer)'))) <> '745e6067a901529e8e568b6c52d2dd59' then
      raise exception 'production text of zella_credit_add did not come out as 745e6067a901529e8e568b6c52d2dd59';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_exception_open(uuid,text,text,date)'))) = '54ec82e2cec09b530b1a49aff02bdd61' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_exception_open(p_record_id uuid, p_kind text, p_detail text DEFAULT NULL::text, p_expected_by date DEFAULT NULL::date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.crm_records; v uuid;
begin
  r := public.zella_workflow_record(p_record_id);
  if p_kind = 'inspection_failed' then raise exception 'NOT_VALID'; end if;
  insert into public.record_exceptions (business_id, record_id, kind, detail, expected_by, opened_by)
  values (r.business_id, r.id, p_kind, nullif(btrim(p_detail), ''), p_expected_by, auth.uid())
  on conflict (record_id, kind) where resolved_at is null do nothing returning id into v;
  if v is null then raise exception 'ALREADY_OPEN'; end if;
  perform public.zella_workflow_log(r.business_id, r.id, 'exception', 'Opened: ' || replace(p_kind, '_', ' '), 'record_exception', v, jsonb_build_object('kind', p_kind, 'expected_by', p_expected_by));
  return v;
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_exception_open(uuid,text,text,date)'))) <> '0198e8f7d5756daf5e7a014182449de5' then
      raise exception 'production text of zella_exception_open did not come out as 0198e8f7d5756daf5e7a014182449de5';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_inspection_save(uuid,uuid,text,jsonb,boolean,uuid,uuid,timestamp with time zone)'))) = '97fd441ab56806056847a53d5b68c79f' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_inspection_save(p_record_id uuid, p_id uuid, p_title text, p_items jsonb, p_finish boolean DEFAULT false, p_staff_id uuid DEFAULT NULL::uuid, p_appointment_id uuid DEFAULT NULL::uuid, p_expected_updated_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.crm_records; x public.record_inspections; v_items jsonb; v_failed int := 0; v_outcome text := 'in_progress'; exc uuid;
begin
  r := public.zella_workflow_record(p_record_id);
  v_items := public.zella_inspection_clean(p_items);
  if p_staff_id is not null and not exists (select 1 from public.staff_members s where s.id = p_staff_id and s.business_id = r.business_id) then raise exception 'NOT_VALID'; end if;
  if p_appointment_id is not null and not exists (select 1 from public.appointments ap where ap.id = p_appointment_id and ap.business_id = r.business_id) then raise exception 'NOT_VALID'; end if;
  if p_finish then
    if exists (select 1 from jsonb_array_elements(v_items) i where i ->> 'result' is null) then raise exception 'CHECKLIST_INCOMPLETE'; end if;
    v_failed := (select count(*) from jsonb_array_elements(v_items) i where i ->> 'result' = 'fail');
    v_outcome := case when v_failed > 0 then 'failed' else 'passed' end;
  end if;
  if p_id is null then
    insert into public.record_inspections (business_id, record_id, appointment_id, title, items, outcome, staff_id, started_by, finished_by, finished_at)
    values (r.business_id, r.id, p_appointment_id, btrim(p_title), v_items, v_outcome, p_staff_id, auth.uid(),
            case when p_finish then auth.uid() end, case when p_finish then now() end) returning * into x;
  else
    select * into x from public.record_inspections where id = p_id and record_id = r.id for update;
    if not found then raise exception 'NOT_FOUND'; end if;
    if x.outcome <> 'in_progress' or (p_expected_updated_at is not null and x.updated_at is distinct from p_expected_updated_at) then raise exception 'CHANGED'; end if;
    update public.record_inspections set title = btrim(p_title), items = v_items, outcome = v_outcome, staff_id = p_staff_id, appointment_id = p_appointment_id,
      finished_by = case when p_finish then auth.uid() end, finished_at = case when p_finish then now() end, updated_at = now()
     where id = p_id returning * into x;
  end if;
  if p_finish then
    perform public.zella_workflow_log(r.business_id, r.id, 'inspection', initcap(v_outcome) || ': ' || x.title, 'record_inspection', x.id, jsonb_build_object('outcome', v_outcome, 'failed', v_failed));
    if v_outcome = 'failed' then
      insert into public.record_exceptions (business_id, record_id, kind, detail, inspection_id, opened_by)
      values (r.business_id, r.id, 'inspection_failed', left(x.title || ': ' || (select string_agg(i ->> 'label', ', ') from jsonb_array_elements(v_items) i where i ->> 'result' = 'fail'), 300), x.id, auth.uid())
      on conflict (record_id, kind) where resolved_at is null do nothing returning id into exc;
      if exc is not null then perform public.zella_workflow_log(r.business_id, r.id, 'exception', 'Opened: inspection failed', 'record_exception', exc, jsonb_build_object('kind', 'inspection_failed')); end if;
    end if;
  end if;
  return jsonb_build_object('id', x.id, 'outcome', v_outcome, 'updated_at', x.updated_at, 'exception_id', exc);
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_inspection_save(uuid,uuid,text,jsonb,boolean,uuid,uuid,timestamp with time zone)'))) <> '51ef6003eb0a743c3f786f4b658428c0' then
      raise exception 'production text of zella_inspection_save did not come out as 51ef6003eb0a743c3f786f4b658428c0';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_process_billing_event(text,text,text,text,uuid,bigint,text,text,timestamp with time zone,timestamp with time zone,text,text,timestamp with time zone,bigint)'))) = '428fef6871e8ff659fd3878b6a71cf04' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_process_billing_event(p_provider text, p_event_id text, p_type text, p_external_subscription_id text DEFAULT NULL::text, p_business_id uuid DEFAULT NULL::uuid, p_amount_minor bigint DEFAULT NULL::bigint, p_currency text DEFAULT NULL::text, p_external_payment_id text DEFAULT NULL::text, p_period_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_period_end timestamp with time zone DEFAULT NULL::timestamp with time zone, p_plan_slug text DEFAULT NULL::text, p_reason text DEFAULT NULL::text, p_event_created timestamp with time zone DEFAULT NULL::timestamp with time zone, p_refund_minor bigint DEFAULT NULL::bigint)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_status text; v_res text; v_sub text; v_pay text;
begin
  insert into public.billing_events (provider, external_event_id, type, business_id, status, event_created_at, data, args)
  values (left(p_provider, 40), left(p_event_id, 200), left(p_type, 60), p_business_id, 'received', p_event_created,
          jsonb_build_object('external_subscription_id', p_external_subscription_id, 'external_payment_id', p_external_payment_id,
                             'amount_minor', p_amount_minor, 'currency', lower(p_currency), 'plan', p_plan_slug),
          jsonb_strip_nulls(jsonb_build_object('external_subscription_id', p_external_subscription_id, 'business_id', p_business_id,
                             'amount_minor', p_amount_minor, 'currency', lower(p_currency), 'external_payment_id', p_external_payment_id,
                             'period_start', p_period_start, 'period_end', p_period_end, 'plan', p_plan_slug, 'reason', left(p_reason, 300),
                             'refund_minor', p_refund_minor)))
  on conflict (provider, external_event_id) do nothing returning id into v_id;
  if v_id is null then
    select id, status into v_id, v_status from public.billing_events where provider = left(p_provider, 40) and external_event_id = left(p_event_id, 200) for update;
    if v_status not in ('pending', 'failed', 'received') then return 'duplicate'; end if;
  end if;
  v_res := public.zella_apply_billing_event(v_id);
  if v_res = 'processed' then
    select args ->> 'external_subscription_id', args ->> 'external_payment_id' into v_sub, v_pay from public.billing_events where id = v_id;
    perform public.zella_apply_waiting_billing_events(left(p_provider, 40), v_sub, v_pay);
  end if;
  return v_res;
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_process_billing_event(text,text,text,text,uuid,bigint,text,text,timestamp with time zone,timestamp with time zone,text,text,timestamp with time zone,bigint)'))) <> '67d6c03e1bb6523dd4bea58f8dcc3b72' then
      raise exception 'production text of zella_process_billing_event did not come out as 67d6c03e1bb6523dd4bea58f8dcc3b72';
    end if;
  end if;
end $zdo$;

do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_record_workflow_save(uuid,text,jsonb)'))) = 'fb16fd22c67ea105d3e1bff78ddef093' then
    execute $zpt$CREATE OR REPLACE FUNCTION public.zella_record_workflow_save(p_business_id uuid, p_type_key text, p_workflow jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare ty public.crm_record_types; w jsonb; k text;
begin
  if not public.zella_schedule_can_manage(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  select * into ty from public.crm_record_types where business_id = p_business_id and key = p_type_key for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  w := public.zella_workflow_clean(p_workflow);
  foreach k in array array['requested_status', 'approved_status', 'declined_status'] loop
    if w ->> k is not null and not exists (select 1 from jsonb_array_elements(ty.statuses) s where s ->> 'key' = w ->> k) then raise exception 'NOT_VALID'; end if;
  end loop;
  if w #>> '{credits,used_up_status}' is not null and not exists (select 1 from jsonb_array_elements(ty.statuses) s where s ->> 'key' = w #>> '{credits,used_up_status}') then raise exception 'NOT_VALID'; end if;
  if w = '{}'::jsonb then w := '{"custom": true}'::jsonb; else w := w || '{"custom": true}'::jsonb; end if;
  update public.crm_record_types set workflow = w, updated_at = now() where id = ty.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, auth.uid(), 'record_workflow_saved', 'crm_record_type', ty.id, jsonb_build_object('workflow', ty.workflow), jsonb_build_object('workflow', w));
  return w;
end $function$
$zpt$;
    if md5(pg_get_functiondef(to_regprocedure('public.zella_record_workflow_save(uuid,text,jsonb)'))) <> '25839423c0adfd5861e6d66ca0997ee4' then
      raise exception 'production text of zella_record_workflow_save did not come out as 25839423c0adfd5861e6d66ca0997ee4';
    end if;
  end if;
end $zdo$;
-- zella_admin_scheduler_health(): not a comment difference. A copying slip when zella_business_clock.sql was applied
-- through the Supabase connection (15 Dec 2026, migration log 20261215152054): production's intent_only line reads
-- jsonb_each(v_jobs) e(k, v) where the file has jsonb_each(v_intents) e(k, v). Made here exactly, right after that file,
-- so the build follows production's history: sql/zella_scheduler_health_fix.sql (in sql/MANIFEST, applied 15 Dec 2026)
-- then puts the tested text back and archives the slipped one, as it did on production. Keep it: without it the fix
-- would change nothing here and write no archive row.
do $zdo$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_scheduler_health()'))) = 'd48abcf888e7fcc35e387969d1891c11' then
    -- once: never after the fix (its archive row), checked only here, where zella_function_archive exists
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_scheduler_health_fix') then
      execute replace(pg_get_functiondef(to_regprocedure('public.zella_admin_scheduler_health()')), 'jsonb_each(v_intents) e(k, v)', 'jsonb_each(v_jobs) e(k, v)');
      if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_scheduler_health()'))) <> '1cda0f9aa2e5e4718f5874f39ccfe583' then
        raise exception 'production text of zella_admin_scheduler_health did not come out as 1cda0f9aa2e5e4718f5874f39ccfe583';
      end if;
    end if;
  end if;
end $zdo$;
