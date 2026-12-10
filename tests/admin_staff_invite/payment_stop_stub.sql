-- Test stand-in for the failed payment stop check of sql/zella_payment_stop.sql (#671, R12a, not on this branch), the
-- same contract: zella_payment_stop(business) answers { stopped, enforced, reason, since } (stopped: the subscription
-- is past_due or paused_nonpayment; enforced: stopped and payment_stop_live is true), and zella_payment_stop_note
-- answers the same and records the area. Isolated test databases only (QA-1); never applied anywhere else.
create table if not exists public.zr_test_payment_stop_notes (business_id uuid, area text, at timestamptz default now());
create or replace function public.zella_payment_stop(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_stopped boolean := coalesce((select s.status in ('past_due', 'paused_nonpayment') from public.subscriptions s where s.business_id = p_business), false);
begin
  return jsonb_build_object('stopped', v_stopped,
    'enforced', v_stopped and coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'payment_stop_live'), false));
end $$;
create or replace function public.zella_payment_stop_note(p_business uuid, p_area text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb := public.zella_payment_stop(p_business);
begin
  if (v ->> 'stopped')::boolean then insert into public.zr_test_payment_stop_notes (business_id, area) values (p_business, p_area); end if;
  return v;
end $$;
