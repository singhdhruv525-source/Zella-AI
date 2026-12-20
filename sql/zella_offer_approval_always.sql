-- Zella Voice: every offer waits for an approver (owner, 20 Dec 2026: "every discount need approval"; Plans and offers
-- page in the UI Kit; rules REQ-BIL-27, NN-3, DB-12, DB-13).
-- Before: two rules disagreed. billing_discount_policy.approval_above_bp is 0 (every plan discount waits for an
-- approver, sql/zella_plan_discount_rule.sql), but an offer skipped approval unless the offer_rules row
-- approval_thresholds caught it (30% or more off, $100 or more off, more than 200 uses, no use limit, or a Custom
-- price). An offer of 25% off with 100 uses went straight to scheduled when submitted.
-- Now:
--   zella_offer_needs_approval(offers) returns true for every offer, so submitting an offer always moves it to
--     pending_approval, and only an approver (a Zella Voice owner, never the one who submitted it when another owner
--     exists; zella_offer_transition, unchanged) moves it to scheduled.
--   zella_offer_rule_save refuses the approval_thresholds key (RULE_FIXED): the thresholds are no longer a setting.
--     Every other rule saves exactly as before.
--   Drafts saved before this file are marked needs_approval (production has no offers on 20 Dec 2026).
-- The offer_rules row approval_thresholds stays as it is (the page shows it as the fixed rule); nothing else changes.
-- Version guard: each function must be exactly the version this file was written against (production, read 20 Dec
-- 2026) or this file's own (VERSION_MISMATCH otherwise); each replaced one is archived first
-- (zella_function_archive). Safe to run twice. Read committed, under the zella_schema_change lock.
-- Grants: unchanged (CREATE OR REPLACE keeps them).
-- Verify: select md5(pg_get_functiondef('public.zella_offer_needs_approval(offers)'::regprocedure));
--   -> b32eae6d8d47ff490ab3cde8dfb8cf8d
-- Tests: tests/offer_approval_always/run.sh. Rollback: sql/rollback/zella_offer_approval_always_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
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
declare v_need text; v_save text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_offer_needs_approval(offers)') is null or to_regprocedure('public.zella_offer_rule_save(text,boolean,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: an offer approval function is missing';
  end if;
  v_need := md5(pg_get_functiondef('public.zella_offer_needs_approval(offers)'::regprocedure));
  v_save := md5(pg_get_functiondef('public.zella_offer_rule_save(text,boolean,jsonb)'::regprocedure));
  -- both the versions before this file, or both this file's (a rerun): a mixed pair would leave only one original
  -- archived and the rollback unable to restore (CodeAnt on #865)
  if not ((v_need = 'a5e1e55d97759d42e13ebbfeed3da1d6' and v_save = '2f287bffcd6fd0ed38ee2aecd6ebc66b')
       or (v_need = 'b32eae6d8d47ff490ab3cde8dfb8cf8d' and v_save = '723462c2d54d2b2faeb339572f3a5d72')) then
    raise exception 'VERSION_MISMATCH: the offer approval functions are not both the versions this file was written against';
  end if;
end $$;

-- archive the replaced functions (first run only: the archive keeps the originals)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_offer_approval_always', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_offer_needs_approval(offers)', 'public.zella_offer_rule_save(text,boolean,jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) in ('a5e1e55d97759d42e13ebbfeed3da1d6', '2f287bffcd6fd0ed38ee2aecd6ebc66b')
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_offer_needs_approval(o offers)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- owner, 20 Dec 2026: every discount needs an approver, offers included (as billing_discount_policy already says
  -- for plan discounts: approval_above_bp 0). The old thresholds rule (30%, $100, 200 uses) no longer lets an offer skip it.
  return true;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_offer_rule_save(p_key text, p_enabled boolean, p_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old public.offer_rules; v_miss text[] := public.zella_offer_missing(public.zella_offer_rule_requires(p_key)); k text; v jsonb;
begin
  if not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  select * into v_old from public.offer_rules where key = p_key for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  -- owner, 20 Dec 2026: every offer waits for an approver; the approval thresholds are no longer a setting
  if p_key = 'approval_thresholds' then raise exception 'RULE_FIXED'; end if;
  if p_enabled and cardinality(v_miss) > 0 then raise exception 'RULE_UNAVAILABLE'; end if;
  if jsonb_typeof(coalesce(p_config, '{}'::jsonb)) <> 'object' then raise exception 'BAD_CONFIG'; end if;
  for k, v in select * from jsonb_each(coalesce(p_config, '{}'::jsonb)) loop
    if not (v_old.config ? k) then raise exception 'BAD_CONFIG'; end if;
    if k = 'always_types' then
      if jsonb_typeof(v) <> 'array' then raise exception 'BAD_CONFIG'; end if;
    elsif jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric < 0 or (v #>> '{}')::numeric > 100000000 or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric) then
      raise exception 'BAD_CONFIG';
    end if;
  end loop;
  update public.offer_rules set enabled = p_enabled, config = v_old.config || coalesce(p_config, '{}'::jsonb), updated_by = auth.uid(), updated_at = now() where key = p_key;
  insert into public.audit_logs (user_id, action, entity_type, old_data, new_data)
  values (auth.uid(), 'offer_rule.updated', 'offer_rule', jsonb_build_object('key', p_key, 'enabled', v_old.enabled, 'config', v_old.config),
          jsonb_build_object('key', p_key, 'enabled', p_enabled, 'config', v_old.config || coalesce(p_config, '{}'::jsonb)));
  if p_key = 'approval_thresholds' then
    update public.offers o set needs_approval = public.zella_offer_needs_approval(o) where o.status = 'draft';
  end if;
end $function$;

-- drafts saved before this file wait for an approver too
update public.offers o set needs_approval = true where o.status = 'draft' and not o.needs_approval;

do $$ begin
  if md5(pg_get_functiondef('public.zella_offer_needs_approval(offers)'::regprocedure)) <> 'b32eae6d8d47ff490ab3cde8dfb8cf8d'
     or md5(pg_get_functiondef('public.zella_offer_rule_save(text,boolean,jsonb)'::regprocedure)) <> '723462c2d54d2b2faeb339572f3a5d72' then
    raise exception 'VERSION_MISMATCH: the offer approval functions are not this file''s after applying it';
  end if;
end $$;
commit;
