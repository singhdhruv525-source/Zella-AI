-- Zella Voice: an industry's launch status and its safety lines, changed from the admin dashboard by a Zella Voice
-- owner (owner, 20 Dec 2026: "Yes, owners only" and "Owners edit, with reason"; Industries page in the UI Kit; rules
-- NN-3, BIZ-8, REQ-IND-09, ARC-2, DB-12, DB-13).
-- Before: industries.launch_state (sql/zella_industry_launch_gate.sql, applied 15 Dec 2026) was changed only by SQL,
-- and industry_configurations.safety_rules (what the AI receptionist must never say or do, read by every call) was
-- neither shown nor changed anywhere in the dashboard.
-- Now, three new functions (server only: the owner-provision-business edge function calls them with the signed in admin
-- as p_actor, after it has checked the sign in, two step sign in, platform role and permission):
--   zella_admin_industry_status_set(p_actor, p_industry_id, p_launch_state, p_expected_launch_state, p_reason,
--     p_legal_review) -> { industry_id, launch_state, previous }
--       a Zella Voice owner only (zella_platform_is_approver: the owner or the partner, D-80), OWNER_REQUIRED otherwise;
--       launch_state not_launched | pilot | launched (INVALID_LAUNCH_STATE); a reason of 10 to 500 characters
--       (REASON_REQUIRED); STALE when the industry's state isn't the one the page showed; a regulated industry moving
--       to pilot or launched needs p_legal_review true (LEGAL_REVIEW_REQUIRED); NOT_FOUND for an unknown industry. The
--       row is locked; one audit row (industry.launch_state_set, old and new state, reason, legal_review) in the same
--       transaction. Setting the state it already has changes nothing and writes no audit row.
--   zella_admin_industry_safety_lines(p_actor, p_industry_id) -> { industry_id, lines, md5, updated_at, regulated,
--     can_edit }
--       any admin with businesses.view (NOT_ALLOWED otherwise); can_edit says whether this admin is an owner. md5 is
--       of the lines as stored (an empty string when none), so the page sends it back on save.
--   zella_admin_industry_safety_lines_save(p_actor, p_industry_id, p_lines, p_expected_md5, p_reason, p_legal_review)
--     -> { industry_id, lines, md5, updated_at }
--       a Zella Voice owner only (OWNER_REQUIRED); lines trimmed, not blank (SAFETY_LINES_EMPTY), at most 4000
--       characters (SAFETY_LINES_TOO_LONG); reason 10 to 500 characters (REASON_REQUIRED); STALE unless the md5 of the
--       lines stored now equals p_expected_md5; a regulated industry needs p_legal_review true (LEGAL_REVIEW_REQUIRED).
--       Writes industry_configurations.safety_rules and updated_at (the row exists for every industry; NOT_FOUND
--       otherwise); one audit row (industry.safety_lines_set) with the lines before and after, the reason and the tick.
--       The same lines as stored change nothing and write no audit row.
-- Changes reach businesses directly, as today (owner, 20 Dec 2026: "Keep direct, with warning"): the next call reads
-- the new safety lines; the launch gate (zella_business_industry_gate) reads the new state at the next business creation
-- or industry change. Existing businesses keep working whatever the state (DB-5).
-- Two step sign in: checked by the edge function before every action (index.ts), as for the other p_actor functions.
-- Grants: execute for service_role only.
-- Version guard: the three functions must be absent or exactly this file's (VERSION_MISMATCH otherwise); needs
-- industries.launch_state and regulated (sql/zella_industry_launch_gate.sql) and zella_platform_is_approver,
-- zella_actor_can and zella_actor_audit. Safe to run twice. Replaces no function and changes no data.
-- Verify: select md5(pg_get_functiondef('public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean)'::regprocedure));
-- Tests: tests/industry_owner_controls/run.sh. Rollback: sql/rollback/zella_industry_owner_controls_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean)": "235745ff1ddc543b0583438671bb92ae",
    "public.zella_admin_industry_safety_lines(uuid,uuid)": "84be2906462891d9fe87303e04474f67",
    "public.zella_admin_industry_safety_lines_save(uuid,uuid,text,text,text,boolean)": "bd092075ca68a154cbb112a7deaef690"
  }';
begin
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regclass('public.industry_configurations') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state')
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'regulated') then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_industry_launch_gate.sql and sql/zella_platform_approvers.sql first)';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_industry_status_set(p_actor uuid, p_industry_id uuid, p_launch_state text,
  p_expected_launch_state text, p_reason text, p_legal_review boolean)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare v_old text; v_regulated boolean; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if p_actor is null or not public.zella_platform_is_approver(p_actor) then raise exception 'OWNER_REQUIRED'; end if;
  if p_launch_state is null or p_launch_state not in ('not_launched', 'pilot', 'launched') then raise exception 'INVALID_LAUNCH_STATE'; end if;
  if length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  select launch_state, regulated into v_old, v_regulated from public.industries where id = p_industry_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if v_old is distinct from p_expected_launch_state then raise exception 'STALE'; end if;
  if v_old = p_launch_state then
    return jsonb_build_object('industry_id', p_industry_id, 'launch_state', v_old, 'previous', v_old, 'changed', false);
  end if;
  if v_regulated and p_launch_state in ('pilot', 'launched') and p_legal_review is not true then raise exception 'LEGAL_REVIEW_REQUIRED'; end if;
  update public.industries set launch_state = p_launch_state where id = p_industry_id;
  perform public.zella_actor_audit(p_actor, 'industry.launch_state_set', 'industry', p_industry_id, null,
    jsonb_build_object('launch_state', v_old),
    jsonb_build_object('launch_state', p_launch_state, 'reason', v_reason, 'legal_review', coalesce(p_legal_review, false), 'regulated', v_regulated));
  return jsonb_build_object('industry_id', p_industry_id, 'launch_state', p_launch_state, 'previous', v_old, 'changed', true);
end $fn$;

create or replace function public.zella_admin_industry_safety_lines(p_actor uuid, p_industry_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare v_lines text; v_at timestamptz; v_regulated boolean;
begin
  if p_actor is null or not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  select i.regulated, c.safety_rules, c.updated_at into v_regulated, v_lines, v_at
    from public.industries i left join public.industry_configurations c on c.industry_id = i.id where i.id = p_industry_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  return jsonb_build_object('industry_id', p_industry_id, 'lines', coalesce(v_lines, ''), 'md5', md5(coalesce(v_lines, '')),
    'updated_at', v_at, 'regulated', coalesce(v_regulated, false), 'can_edit', public.zella_platform_is_approver(p_actor));
end $fn$;

create or replace function public.zella_admin_industry_safety_lines_save(p_actor uuid, p_industry_id uuid, p_lines text,
  p_expected_md5 text, p_reason text, p_legal_review boolean)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare v_old text; v_regulated boolean; v_new text := btrim(coalesce(p_lines, '')); v_reason text := btrim(coalesce(p_reason, ''));
        v_cfg uuid; v_at timestamptz;
begin
  if p_actor is null or not public.zella_platform_is_approver(p_actor) then raise exception 'OWNER_REQUIRED'; end if;
  if v_new = '' then raise exception 'SAFETY_LINES_EMPTY'; end if;
  if length(v_new) > 4000 then raise exception 'SAFETY_LINES_TOO_LONG'; end if;
  if length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  select regulated into v_regulated from public.industries where id = p_industry_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  select id, safety_rules into v_cfg, v_old from public.industry_configurations where industry_id = p_industry_id for update;
  if v_cfg is null then raise exception 'NOT_FOUND'; end if;
  if md5(coalesce(v_old, '')) is distinct from p_expected_md5 then raise exception 'STALE'; end if;
  if v_regulated and p_legal_review is not true then raise exception 'LEGAL_REVIEW_REQUIRED'; end if;
  if coalesce(v_old, '') = v_new then
    return jsonb_build_object('industry_id', p_industry_id, 'lines', v_new, 'md5', md5(v_new), 'changed', false,
      'updated_at', (select updated_at from public.industry_configurations where id = v_cfg));
  end if;
  update public.industry_configurations set safety_rules = v_new, updated_at = now() where id = v_cfg returning updated_at into v_at;
  perform public.zella_actor_audit(p_actor, 'industry.safety_lines_set', 'industry', p_industry_id, null,
    jsonb_build_object('safety_rules', v_old),
    jsonb_build_object('safety_rules', v_new, 'reason', v_reason, 'legal_review', coalesce(p_legal_review, false), 'regulated', v_regulated));
  return jsonb_build_object('industry_id', p_industry_id, 'lines', v_new, 'md5', md5(v_new), 'updated_at', v_at, 'changed', true);
end $fn$;

revoke all on function public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean) from public, anon, authenticated;
revoke all on function public.zella_admin_industry_safety_lines(uuid,uuid) from public, anon, authenticated;
revoke all on function public.zella_admin_industry_safety_lines_save(uuid,uuid,text,text,text,boolean) from public, anon, authenticated;
grant execute on function public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean) to service_role;
grant execute on function public.zella_admin_industry_safety_lines(uuid,uuid) to service_role;
grant execute on function public.zella_admin_industry_safety_lines_save(uuid,uuid,text,text,text,boolean) to service_role;

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean)": "235745ff1ddc543b0583438671bb92ae",
    "public.zella_admin_industry_safety_lines(uuid,uuid)": "84be2906462891d9fe87303e04474f67",
    "public.zella_admin_industry_safety_lines_save(uuid,uuid,text,text,text,boolean)": "bd092075ca68a154cbb112a7deaef690"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % did not end up as this file''s version', f.sig;
    end if;
  end loop;
end $$;
commit;
