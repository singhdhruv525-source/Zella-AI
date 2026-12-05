-- Zella Voice: contact details spoken by a caller the phone assistant did not recognize never change, annotate or
-- link an existing customer (TEN-3, SEC-21, NN-6).
-- WHY (CodeRabbit Deep Scan, medium, PR #241): in zella_ai_tool's update_caller, a caller not recognized by caller ID
-- is saved through zella_capture_lead. When the phone number or email they say matches an existing customer
-- ('matched'), lead capture appended a note to that customer, and the tool then changed that customer's preferred
-- contact method and channel and linked the call to them. When the details matched two customers ('needs_review'),
-- the tool did the same to the first candidate. Anyone who knows a customer's phone number or email could change how
-- the business contacts that customer and attach their own call to that customer's history.
-- WHAT: one block of update_caller changes. Lead capture runs inside a savepoint: 'created' (a new lead) is saved,
-- its preference set and the call linked, as before; 'matched' is undone (no note, no change, no link);
-- 'needs_review' keeps its duplicate review, task and notice, but nothing is changed or linked. In both of those cases
-- the assistant is told not to say the details were saved and to offer to take a message. Callers recognized by
-- caller ID are unchanged (their new details already go to the team for approval, zella_caller_verification.sql).
-- No extra query on the voice path: the same lead capture call as before (AI-12).
-- WHO CAN DO WHAT AFTER: unchanged grants (service_role).
-- NEEDS: zella_caller_verification.sql (production).
-- VERSION GUARD (DB-3): md5(pg_get_functiondef) must be production's (292cb59edd14074f69b90a74572ac16b) or the
-- version of sql/zella_tool_policy_shared.sql (PR #235, built, not applied: 37fffd49bbc55c118fd5afd38aa9d464), or this
-- file's edit of either (21a2b3204066d002304eb282cdccea10, 6de80e5f1af8537c9192fdf2290735e2); anything else stops with VERSION_MISMATCH. The original is kept in
-- zella_function_archive. Safe to run twice (DB-2). Run at read committed under the zella_schema_change lock.
-- VERIFY: tests/caller_lead_match_guard/run.sh on an isolated database; in production the md5 below.
-- ROLLBACK: sql/rollback/zella_caller_lead_match_guard_rollback.sql (restores the archived definition exactly).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- original definitions replaced by a migration, kept for its exact rollback; no tenant data
create table if not exists public.zella_function_archive (
  migration text not null,
  signature text not null,
  definition text not null,
  definition_md5 text not null,
  saved_at timestamptz not null default now(),
  primary key (migration, signature)
);
alter table public.zella_function_archive enable row level security;
revoke all on table public.zella_function_archive from public, anon, authenticated;

do $$
declare
  s constant text := 'public.zella_ai_tool(text,uuid,text,jsonb,text)';
  d text; v_new text; v_target text;
begin
  if to_regprocedure(s) is null or to_regprocedure('public.zella_capture_lead(uuid,text,text,text,text,text,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(s::regprocedure);
  -- already applied: this file's edit of production's version, or of PR #235's
  if md5(d) in ('21a2b3204066d002304eb282cdccea10', '6de80e5f1af8537c9192fdf2290735e2') then return; end if;
  v_target := case md5(d) when '292cb59edd14074f69b90a74572ac16b' then '21a2b3204066d002304eb282cdccea10'
                          when '37fffd49bbc55c118fd5afd38aa9d464' then '6de80e5f1af8537c9192fdf2290735e2' end;
  if v_target is null then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
  end if;
  v_new := replace(d,
$o$            v_cust := nullif(public.zella_capture_lead(v_biz, v_first, v_last, coalesce(nullif(v_args ->> 'phone', ''), v_caller), v_email, 'phone_call', 'Saved by the phone assistant', null) ->> 'customer_id', '')::uuid;
            if v_cust is not null then
              update public.customers set preferred_contact_method = coalesce(v_pref, preferred_contact_method),
                     preferred_channel = case when v_pref in ('sms', 'email') then v_pref else preferred_channel end, updated_at = now()
               where id = v_cust and business_id = v_biz;
              update public.calls set customer_id = v_cust, updated_at = now()
               where external_call_id = p_provider_call_id and business_id = v_biz and customer_id is null;
            end if;
            v_res := jsonb_build_object('ok', true, 'status', 'saved', 'say', 'Saved. Carry on helping the caller.');$o$,
$n$            /* zella_caller_lead_match_guard: details an unrecognized caller says only create a new lead. A match is not
               proof the caller is that customer: an existing customer is never changed, annotated or linked here. */
            v_cust := null;
            begin
              v_hit := public.zella_capture_lead(v_biz, v_first, v_last, coalesce(nullif(v_args ->> 'phone', ''), v_caller), v_email, 'phone_call', 'Saved by the phone assistant', null);
              if v_hit ->> 'result' = 'created' then
                v_cust := nullif(v_hit ->> 'customer_id', '')::uuid;
              elsif v_hit ->> 'result' = 'matched' then
                raise exception using errcode = 'ZC001';   -- undo lead capture's note on the existing customer
              end if;   -- needs_review: its duplicate review, task and notice stay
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
              v_res := jsonb_build_object('ok', true, 'status', 'needs_follow_up', 'say', 'Do not say the details were saved. Offer to take a message so the team can follow up.');
            end if;$n$);
  if v_new = d or md5(v_new) <> v_target then
    raise exception 'VERSION_MISMATCH: % did not edit to this file''s version', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_caller_lead_match_guard', s, d, md5(d))
  on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
  execute v_new;
end $$;
commit;
