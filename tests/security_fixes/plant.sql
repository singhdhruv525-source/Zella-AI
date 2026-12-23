-- planted faults for tests/lib/plant.sh (isolated copies only), one for each script of this suite that looks at production now
create function pg_temp.swap(f regprocedure, a text, b text) returns void language plpgsql as $$ declare d text := pg_get_functiondef(f); begin
  execute replace(d, a, b); if pg_get_functiondef(f) = d then raise exception 'the rule was not found in %', f; end if; end $$;
do $$ begin
  -- account_deletion, privacy_retention: a legal hold is forgotten
  perform pg_temp.swap('public.zella_business_deletion_purge_due()', 'when public.zella_retention_on_hold(b.id) then ''LEGAL_HOLD''', '');
  perform pg_temp.swap(p.oid, 'not public.zella_retention_on_hold(c.business_id)', 'true') from pg_proc p where p.proname = 'zella_retention_candidates';
  -- customer_erasure_hold: the same for one customer
  perform pg_temp.swap('public.zella_erase_customer(uuid,uuid)', 'raise exception ''LEGAL_HOLD''', 'raise debug ''LEGAL_HOLD''');
  -- call_disclosure: a greeting without the AI sentence is used as it is
  perform pg_temp.swap('public.zella_call_greeting(uuid,text)', 'if v_g !~* (v_d ->> ''marker'') then', 'if false then');
  -- call_limits: calls go on being answered when the minutes are used up
  perform pg_temp.swap('public.zella_call_gate(uuid)', 'else v_stop := true; v_reason := case when v_reload', 'else v_stop := false; v_reason := case when v_reload');
  -- caller_verification: a call is never locked after wrong codes
  perform pg_temp.swap(p.oid, 'if coalesce(v_fails, 0) >= c_max then', 'if false then') from pg_proc p where p.proname = 'zella_ai_manage_booking';
  -- invitation_limits: an invitation can be sent again at once
  perform pg_temp.swap('public.zella_staff_invite_resend(uuid,uuid,jsonb)', 'then return ''RESEND_TOO_SOON''', 'then null');
  -- oauth_states: a used sign in works again
  perform pg_temp.swap(p.oid, 'and used_at is null', '') from pg_proc p where p.proname = 'zella_oauth_state_consume';
  -- website_fetch_guard: names that answer with any address are accepted
  perform pg_temp.swap('public.zella_website_url_ok(text)', 'nip\.io|', '');
end $$;
-- admin_pause: an automation Zella Voice paused can be turned on again by any update
drop trigger zella_automations_admin_pause_guard_trg on public.automations;
-- create_business: signed in people can make a business
grant execute on function public.create_business(text,uuid,text,text,text,text,text,text) to authenticated;
