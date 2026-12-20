-- Zella Voice: the knowledge base cap per plan (owner, 9 Dec 2026: "plus there is a capping of knowledge base according
-- to different plans"; D-276, spec docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md §5.6; C-1 to C-3
-- "Accept all (Recommended)"; NN-6, NN-11, ARC-7, DB-12, TEN-8, TEN-9).
-- WHY: the price list v11 (sql/zella_pricing_v11.sql) sets knowledge_words per plan (Core 5,000, Nova 20,000, Apex
-- 50,000) and nothing counted words: an owner could publish any amount.
-- WHAT:
--   zella_word_count(text)            the one word rule: runs of non-space characters after trimming (null, blank: 0)
--   zella_knowledge_words(business)   server only: the words of the title, question and answer (C-2) of each item that
--                                     is processing or ready, its current version only; drafts, failed and archived
--                                     items, old versions, gaps and the business's settings never count (C-3)
--   zella_knowledge_limit(business)   server only: { limit, plan, source } from the plan in force (read as
--                                     zella_plan_limits and zella_concurrent_call_limit read it): core, nova, apex take
--                                     the price list's knowledge_words (source 'plan'); custom takes the contract value a
--                                     Zella Voice owner set (businesses.knowledge_words_limit, 'contract'), else 50,000,
--                                     Apex's (C-1, 'custom_default'); any other tier (base and pro today), no plan or no
--                                     price list: no cap (limit null, 'none'), as today
--   zella_knowledge_usage(business)   owners, admins and managers of that business only: { used, limit, plan, over,
--                                     near }, the same numbers the check uses
--   zella_knowledge_cap()             a BEFORE trigger, zella_knowledge_zcap_trg, after zella_knowledge_guard has set
--                                     the status (trigger order by name) and before zella_knowledge_check_trg makes an
--                                     item ready. A member's change that puts words into the counted set:
--                                       - only an owner, admin or manager may make it (NOT_ALLOWED; spec §5.5, §5.6);
--                                       - when it adds words and the count after it would be above the limit, it is
--                                         refused with KNOWLEDGE_LIMIT (detail: words_after, limit, plan) and nothing is
--                                         saved. Under a per-business lock, so two approvals at once can't both pass.
--                                     A change that keeps or lowers the count, archiving and deleting are always allowed;
--                                     the server key's own writes (the processing job) are never refused. Nothing is
--                                     deleted, archived or hidden when a business is over (a downgrade): every ready
--                                     item stays searchable. Custom without a contract value raises one admin alert
--                                     (knowledge_limit_contract_missing) when a member approves an answer.
--   zella_admin_set_knowledge_words(business, limit, reason)
--                                     a Zella Voice owner (either of the two owners, D-80, once
--                                     sql/zella_platform_approvers.sql is applied; before it, role zella_owner) with two
--                                     step sign in sets or clears a Custom business's contract value (1 to 10,000,000),
--                                     with a reason; one audit row (knowledge.words_limit_set: before, after,
--                                     reason_given) that members can read, so the reason's words are not stored in it
--                                     (TEN-9); resolves the alert. NOT_ALLOWED, MFA_REQUIRED, NOT_CUSTOM, BAD_INPUT,
--                                     REASON_REQUIRED, NOT_FOUND.
-- Nothing existing is replaced (zella_knowledge_guard is unchanged: the check is its own trigger). Works before or
-- after sql/zella_pricing_v11.sql; until it is applied no business has a cap. Read committed only, under the
-- zella_schema_change lock; 3 second lock wait. Version guard: every function absent or exactly this file's, otherwise
-- VERSION_MISMATCH. Safe to run twice. Needs the owner's approval before it is applied (NN-4).
-- Verify: tests/knowledge_cap/run.sh. Rollback: sql/rollback/zella_knowledge_cap_rollback.sql.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_word_count(text)', '1d3bde8fafeee821dee2ec5ef618fc17'),
      ('public.zella_knowledge_words(uuid)', '5f4c1b4b3dacd4809f3c4ba1a5aa796e'),
      ('public.zella_knowledge_limit(uuid)', '4bb7f8a5c581ca69e0dd7f4f0737a81a'),
      ('public.zella_knowledge_usage(uuid)', 'a5bb2b6e7d985799891921f407bbc5fb'),
      ('public.zella_knowledge_cap()', 'ecfa9eea11b909364b5eb4d72d53ba2d'),
      ('public.zella_admin_set_knowledge_words(uuid,integer,text)', '1fad3259aca4367f1493d39910e294a0')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % already exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if to_regclass('public.knowledge_items') is null or to_regprocedure('public.zella_knowledge_guard()') is null
     or to_regprocedure('public.zella_billing_plan_current(uuid)') is null or to_regprocedure('public.zella_billing_period_bounds(uuid,timestamptz)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: knowledge_items, zella_knowledge_guard, the billing plan readers or zella_platform_alert is missing';
  end if;
end $$;

alter table public.businesses add column if not exists knowledge_words_limit integer
  constraint businesses_knowledge_words_limit_check check (knowledge_words_limit between 1 and 10000000);
comment on column public.businesses.knowledge_words_limit is
  'Custom plans only: the knowledge base words in the contract, set by a Zella Voice owner (zella_admin_set_knowledge_words)';

CREATE OR REPLACE FUNCTION public.zella_word_count(p_text text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case when p_text is null or p_text ~ '^\s*$' then 0
              else coalesce(array_length(regexp_split_to_array(regexp_replace(p_text, '^\s+|\s+$', '', 'g'), '\s+'), 1), 0) end
$function$;
grant execute on function public.zella_word_count(text) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.zella_knowledge_words(p_business_id uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(sum(public.zella_word_count(k.title) + public.zella_word_count(k.question) + public.zella_word_count(k.answer)), 0)::integer
    from public.knowledge_items k
   where k.business_id = p_business_id and k.status in ('processing', 'ready')
$function$;
revoke all on function public.zella_knowledge_words(uuid) from public, anon, authenticated;
grant execute on function public.zella_knowledge_words(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_knowledge_limit(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  ZELLA_CUSTOM_DEFAULT constant int := 50000;   -- Apex's, until a Zella Voice owner enters the contract value (C-1)
  p public.business_plans; bnd jsonb; v_cv text; v_lim bigint; v_unl boolean; v_own integer;
begin
  -- the plan in force: the version the current billing period started with, before any period the latest saved one
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business_id) end;
  if p.tier = 'custom' then
    select b.knowledge_words_limit into v_own from public.businesses b where b.id = p_business_id;
    return case when v_own is not null then jsonb_build_object('limit', v_own, 'plan', 'custom', 'source', 'contract')
                else jsonb_build_object('limit', ZELLA_CUSTOM_DEFAULT, 'plan', 'custom', 'source', 'custom_default') end;
  end if;
  if p.tier in ('core', 'nova', 'apex') and to_regclass('public.pricing_plan_limits') is not null then
    v_cv := coalesce(to_jsonb(p) ->> 'catalog_version', (select c.version from public.pricing_catalog_versions c where c.is_current));
    select l.value, l.unlimited into v_lim, v_unl from public.pricing_plan_limits l
     where l.catalog_version = v_cv and l.plan_code = 'plan_' || p.tier and l.limit_key = 'knowledge_words';
    if found then
      return jsonb_build_object('limit', case when v_unl then null else v_lim end, 'plan', p.tier, 'source', 'plan');
    end if;
  end if;
  return jsonb_build_object('limit', null, 'plan', p.tier, 'source', 'none');
end $function$;
revoke all on function public.zella_knowledge_limit(uuid) from public, anon, authenticated;
grant execute on function public.zella_knowledge_limit(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_knowledge_usage(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_used int; l jsonb; v_lim bigint;
begin
  -- the business's owners, admins and managers (TEN-9); the server key too
  if not (coalesce(auth.role(), '') = 'service_role'
          or (auth.uid() is not null and public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']))) then
    raise exception 'NOT_ALLOWED' using errcode = '42501';
  end if;
  v_used := public.zella_knowledge_words(p_business_id);
  l := public.zella_knowledge_limit(p_business_id);
  v_lim := (l ->> 'limit')::bigint;
  return jsonb_build_object('used', v_used, 'limit', v_lim, 'plan', l ->> 'plan',
    'over', v_lim is not null and v_used > v_lim, 'near', v_lim is not null and v_used <= v_lim and v_used * 10 >= v_lim * 9);
end $function$;
revoke all on function public.zella_knowledge_usage(uuid) from public, anon;
grant execute on function public.zella_knowledge_usage(uuid) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.zella_knowledge_cap()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  -- the same test as zella_knowledge_guard: the server key's own writes (the processing job) are never refused
  v_service boolean := coalesce(auth.role(), 'service_role') = 'service_role' and auth.uid() is null;
  v_old int := 0; v_new int; v_used int; l jsonb; v_lim bigint; v_after bigint;
begin
  if v_service or new.status not in ('processing', 'ready') then return new; end if;
  v_new := public.zella_word_count(new.title) + public.zella_word_count(new.question) + public.zella_word_count(new.answer);
  if tg_op = 'UPDATE' and old.status in ('processing', 'ready') then
    v_old := public.zella_word_count(old.title) + public.zella_word_count(old.question) + public.zella_word_count(old.answer);
    -- nothing about the counted words changed (for example the processing state only)
    if (new.title, new.question, new.answer, new.status, new.business_id) is not distinct from (old.title, old.question, old.answer, old.status, old.business_id) then
      return new;
    end if;
  end if;
  -- putting words into the counted set is an approval: an owner, admin or manager only (spec §5.5, §5.6)
  if not public.zella_has_role(new.business_id, array['owner', 'admin', 'manager']) then
    raise exception 'NOT_ALLOWED' using errcode = '42501', hint = 'Only an owner, admin or manager can approve an answer.';
  end if;
  if v_new <= v_old then return new; end if;   -- keeps or lowers the count: always allowed, even over the limit
  -- one approval at a time per business, so two at once can't both pass; the count is read after the lock
  perform pg_advisory_xact_lock(hashtextextended('zella_knowledge_cap:' || new.business_id::text, 0));
  l := public.zella_knowledge_limit(new.business_id);
  v_lim := (l ->> 'limit')::bigint;
  if v_lim is null then return new; end if;
  if l ->> 'source' = 'custom_default' then
    perform public.zella_platform_alert('knowledge_limit_contract_missing', 'Enter a Custom business''s knowledge words',
      'A Custom business is approving knowledge answers with the 50,000 word default. Enter its contract value.',
      'warning', new.business_id, '', '{}'::jsonb);
  end if;
  v_used := public.zella_knowledge_words(new.business_id);
  v_after := v_used - v_old + v_new;
  if v_after > v_lim then
    raise exception 'KNOWLEDGE_LIMIT' using errcode = 'P0001',
      detail = jsonb_build_object('words_after', v_after, 'limit', v_lim, 'plan', l ->> 'plan')::text,
      hint = 'Shorten or archive an answer, or upgrade the plan, then approve it again. Nothing was published.';
  end if;
  return new;
end $function$;
revoke all on function public.zella_knowledge_cap() from public, anon, authenticated;
drop trigger if exists zella_knowledge_zcap_trg on public.knowledge_items;
-- after zella_knowledge_guard_trg (it sets the status) and before zella_knowledge_zcheck_trg (it makes an item ready)
create trigger zella_knowledge_zcap_trg before insert or update on public.knowledge_items
  for each row execute function public.zella_knowledge_cap();

CREATE OR REPLACE FUNCTION public.zella_admin_set_knowledge_words(p_business_id uuid, p_limit integer, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid(); v_owner boolean; v_old integer; p public.business_plans; bnd jsonb; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if v_uid is null then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  -- either of the two Zella Voice owners (D-80) once sql/zella_platform_approvers.sql is applied, else role zella_owner
  if to_regprocedure('public.zella_platform_approver_kind(uuid)') is not null then
    execute 'select public.zella_platform_approver_kind($1) in (''owner'', ''partner'')' into v_owner using v_uid;
  else
    v_owner := public.zella_admin_role() = 'zella_owner';
  end if;
  if not coalesce(v_owner, false) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  if p_limit is not null and (p_limit < 1 or p_limit > 10000000) then raise exception 'BAD_INPUT' using detail = 'limit'; end if;
  if length(v_reason) < 3 or length(v_reason) > 500 then raise exception 'REASON_REQUIRED'; end if;
  select b.knowledge_words_limit into v_old from public.businesses b where b.id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business_id) end;
  if p.tier is distinct from 'custom' then raise exception 'NOT_CUSTOM'; end if;   -- standard plans take the price list's value
  update public.businesses set knowledge_words_limit = p_limit, updated_at = now() where id = p_business_id;
  -- members read their business's audit rows: the reason's words are not stored here (TEN-9)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_uid, 'knowledge.words_limit_set', 'business', p_business_id,
          jsonb_build_object('limit', v_old), jsonb_build_object('limit', p_limit, 'reason_given', true));
  if p_limit is not null then
    perform public.zella_resolve_platform_alerts('knowledge_limit_contract_missing', p_business_id, null, 'Contract value entered');
  end if;
  return jsonb_build_object('business_id', p_business_id, 'limit', p_limit, 'previous', v_old);
end $function$;
revoke all on function public.zella_admin_set_knowledge_words(uuid, integer, text) from public, anon;
grant execute on function public.zella_admin_set_knowledge_words(uuid, integer, text) to authenticated;

commit;
