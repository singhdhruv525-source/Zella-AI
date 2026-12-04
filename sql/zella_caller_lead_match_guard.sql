-- Zella Voice: spoken contact details from an unrecognized caller cannot authorize customer updates.
-- Keep new leads and the existing duplicate review queue; leave matched customer records and call links alone.
-- Apply after zella_caller_verification.sql. Rollback: sql/rollback/zella_caller_lead_match_guard_rollback.sql.
begin;
do $$
declare
  sig constant text := 'public.zella_ai_tool(text,uuid,text,jsonb,text)';
  before_md5 constant text := '292cb59edd14074f69b90a74572ac16b';
  after_md5 constant text := 'd15295ffc36bc0773fea77c6a7aedee0';
  d text := pg_get_functiondef(to_regprocedure(sig));
  patched text;
begin
  if md5(d) = after_md5 then return; end if;
  if md5(d) is distinct from before_md5 then
    raise exception 'VERSION_MISMATCH: % is not the tested version', sig;
  end if;
  patched := replace(d, $before$            v_cust := nullif(public.zella_capture_lead(v_biz, v_first, v_last, coalesce(nullif(v_args ->> 'phone', ''), v_caller), v_email, 'phone_call', 'Saved by the phone assistant', null) ->> 'customer_id', '')::uuid;
            if v_cust is not null then
              update public.customers set preferred_contact_method = coalesce(v_pref, preferred_contact_method),
                     preferred_channel = case when v_pref in ('sms', 'email') then v_pref else preferred_channel end, updated_at = now()
               where id = v_cust and business_id = v_biz;
              update public.calls set customer_id = v_cust, updated_at = now()
               where external_call_id = p_provider_call_id and business_id = v_biz and customer_id is null;
            end if;
            v_res := jsonb_build_object('ok', true, 'status', 'saved', 'say', 'Saved. Carry on helping the caller.');$before$,
$after$            -- Lead deduplication identifies candidates; it does not verify the caller owns them.
            begin
              v_hit := public.zella_capture_lead(v_biz, v_first, v_last, coalesce(nullif(v_args ->> 'phone', ''), v_caller), v_email, 'phone_call', 'Saved by the phone assistant', null);
              if v_hit ->> 'result' = 'matched' then
                -- Undo the existing customer's note and any other writes made by lead capture.
                raise sqlstate 'ZC001' using message = 'Unverified caller matched an existing customer';
              elsif v_hit ->> 'result' = 'created' then
                v_cust := nullif(v_hit ->> 'customer_id', '')::uuid;
                if v_cust is null then raise exception 'New lead is missing its customer ID'; end if;
              elsif (v_hit ->> 'result') is distinct from 'needs_review' then
                raise exception 'Unexpected lead capture result';
              end if;
            exception when sqlstate 'ZC001' then
              v_cust := null;
            end;
            if v_cust is not null then
              update public.customers set preferred_contact_method = coalesce(v_pref, preferred_contact_method),
                     preferred_channel = case when v_pref in ('sms', 'email') then v_pref else preferred_channel end, updated_at = now()
               where id = v_cust and business_id = v_biz;
              update public.calls set customer_id = v_cust, updated_at = now()
               where external_call_id = p_provider_call_id and business_id = v_biz and customer_id is null;
              v_res := jsonb_build_object('ok', true, 'status', 'saved', 'say', 'Saved. Carry on helping the caller.');
            else
              v_res := jsonb_build_object('ok', true, 'status', 'needs_follow_up', 'say', 'Do not say the contact details were saved. Offer to take a message for the team.');
            end if;$after$);
  if md5(patched) is distinct from after_md5 then
    raise exception 'VERSION_MISMATCH: unexpected patched definition for %', sig;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_caller_lead_match_guard', sig, d, before_md5);
  execute patched;
end $$;
commit;
