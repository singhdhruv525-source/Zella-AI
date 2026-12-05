-- Zella Voice: two owners with exactly the same platform rights (owner decision D-80 and its follow up, 4 Dec 2026;
-- rules TEN-6, SEC-9, SEC-18, DB-13, ARC-7, DEC-1). The owner and the partner are both Zella Voice owners.
-- Before this file "the owner" meant the zella_owner platform role: about 40 checks let in only that role, so the partner
-- (sql/zella_platform_approvers.sql) could approve but could not, for example, change data retention, release a legal
-- hold, decide an export or a refund, set the purge switch, manage admins or change an offer.
-- One rule (ARC-7): zella_platform_is_approver(user), the owner role or the active partner (sql/zella_platform_approvers.sql).
--   1. The shared checks follow it, so every caller does too: zella_is_zella_owner() (offers, discounts, price lists,
--      plans), zella_admin_can and zella_actor_can (every platform permission: an owner holds them all), and
--      is_platform_admin() (the functions and policies that let in the owner and super admin).
--   2. Checks written against the role itself now ask the rule: zella_retention_policy_set, zella_retention_switch_set,
--      zella_legal_hold_release, zella_recording_legal_set, zella_retention_run_approve (see 3),
--      zella_admin_refund_raise, zella_admin_refund_decide, zella_export_decide, zella_delete_draft_business,
--      zella_setup_voice_apply, zella_claim_admin_alert_email (who gets an admins.manage alert email),
--      zella_admin_access_set, zella_access_request, zella_access_cancel, zella_platform_partner_set.
--   3. Nobody approves their own request (D-80). A purge run (zella_retention_run_approve, owner decision 4 Dec 2026) is
--      approved by one approval from a Zella Voice owner who didn't ask: one owner asks, the other approves; the asker is
--      refused (OWN_REQUEST); an admin who isn't an owner may ask but never approves (OWNER_REQUIRED). This replaces the
--      earlier rule of two approvers, one of them an owner. A run half approved under the earlier rule is approved when an
--      owner who didn't ask approves it now, including someone whose yes is already recorded in either place (a recorded
--      yes never counts by itself; the second place then gets the time of the fresh approval). The approving owner (or whoever runs it) runs it, as before.
--      The other two-person rules already refuse the same person twice and the requester; unchanged here.
--   4. Removing or demoting either owner needs both owners (owner ruling, 4 Dec 2026): deactivating, demoting or
--      deleting an owner, and clearing or replacing the partner, is a request (platform_access_requests kind
--      owner_change, target_role 'deactivate', 'clear_partner' or the new role) that one owner makes and the other
--      confirms. The asker never confirms; the owner it is about may (with two owners, they are the other one); the
--      confirming owner is checked again after the owner removal lock (APPROVER_REQUIRED). Doing it
--      directly is refused: zella_admin_access_set and zella_platform_partner_set answer OWNER_CHANGE_NEEDS_REQUEST, and
--      a direct write by an API role is refused by the trigger zella_owner_change_guard. Naming a partner while none is
--      named stays one owner's action, with a reason and an audit row, as before. Audited: admin.owner_changed.
--   5. Keep an owner (LAST_OWNER): counts both owners. zella_keep_an_owner_trg counts the active owner role accounts and
--      the active partner; a new trigger on platform_partner refuses clearing the partner when no other owner is left.
--      Both take the one lock zella_keep_an_owner_turn takes, before any row, so two removals can't cross.
--   The partner can still never also hold the owner role (PARTNER_IS_OWNER, unchanged), so one person never fills both
--   places of a two-person rule.
-- Who can do what after it: the owner and the partner, each alone, everything the owner role could; together, removing
-- or demoting either of them. Other admins: unchanged. Business roles (TEN-9): unchanged.
-- Needs: production (sql/MANIFEST), sql/zella_admin_access_safety.sql, sql/zella_live_switches.sql and
-- sql/zella_platform_approvers.sql (pull request #240 first). Functions that only exist in files not applied yet are
-- changed by sql/zella_partner_equal_owner_pending.sql.
-- Each changed function must be the version below (md5 read on the isolated copy) or this file's, otherwise
-- VERSION_MISMATCH and nothing changes; each original is archived first (zella_function_archive). Safe to run twice.
-- Verify: tests/partner_equal_owner/run.sh. Rollback: sql/rollback/zella_partner_equal_owner_rollback.sql.
-- Runs only at read committed (ISOLATION_REQUIRED) and takes the schema change lock first, so two schema files never
-- interleave (review 6194759454).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
begin
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regclass('public.platform_partner') is null
     or to_regclass('public.platform_access_requests') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_admin_access_safety.sql, sql/zella_live_switches.sql and sql/zella_platform_approvers.sql first';
  end if;
end $$;

-- every function this file changes: its version before this file, and this file's
create temporary table peo_known (sig text primary key, before_md5 text not null, after_md5 text not null) on commit drop;
insert into peo_known values
  ('public.zella_is_zella_owner()', '7f3545871d9436833f3dcccd72fad142', 'df31734e7f0ee5c53879ddbb0a8fa713'),
  ('public.zella_admin_can(text)', 'def995569553240e618936c0e2e753da', '4f83b60873253279ab837f925db615c9'),
  ('public.zella_actor_can(uuid,text)', '22a35fae85afbe6926c8bda79f4d0a80', 'f36d2545a76d6acf65e9e9a9d63b26c3'),
  ('public.is_platform_admin()', '55b44dea8b9e2cb23a0fc1912ae614d2', '1f56a30714f62d36d1415620d10c5dae'),
  ('public.zella_retention_policy_set(uuid,text,integer,text,text)', 'dd3f7ba07966beb77b57e0354a3ad345', '8113f3a44c4357b9bf8789127d18f9b8'),
  ('public.zella_retention_switch_set(uuid,boolean,text)', 'fce745114b992f3977beae3a74876f46', '845155583060c067cb9db70a9e0d4c99'),
  ('public.zella_legal_hold_release(uuid,uuid,text)', '906697b3714e1fcebe61a7ae74cc49b0', '6fc3760dee1bb9ea16167c24d89924c8'),
  ('public.zella_recording_legal_set(uuid,boolean,text,text)', '83bfdee3e86d2829ba3f68de02a7e7f0', '675ef5b4b57a97652cdf55f2984fb2cb'),
  ('public.zella_retention_run_approve(uuid,uuid,text)', 'eb2ce3685d80968db535e35930b93a93', '6b0af682ea7af7ec0c4535402e8739d1'),
  ('public.zella_admin_refund_decide(uuid,boolean,text)', '99ef0dbd48fd24a1b9ef2aaa553a322f', 'acb1ca38aaabe00fc5a79da20fef93d0'),
  ('public.zella_admin_refund_raise(uuid,bigint,text)', '35634947680c18b9324a029c6490695e', '1664c09e4a02bc209b13a052accd1387'),
  ('public.zella_export_decide(uuid,uuid,boolean,text)', 'd629f795bb5d2cdbfe5f35ae7d3cc153', 'e013809207adebb82884b2632155f9dd'),
  ('public.zella_delete_draft_business(uuid,uuid,text,text)', 'f41314ca882166483c8e1d8f8cbc6bae', 'adf46ff14e17b8c53afd18f9985c4969'),
  ('public.zella_setup_voice_apply(uuid,text,uuid)', 'b2b29c7f4aa337003b0854235e73ce6b', '3d617d472c5f867b8febd2b9c3bc2a77'),
  ('public.zella_claim_admin_alert_email(integer)', 'b73e43f58bbaf3cc2a939b8e142d1fea', '60b4fb93165486abed9b1aca95356308'),
  ('public.zella_keep_an_owner_trg()', '70c818f1d3c5a06094800c067807d32b', '38d0efc82f27cb525c2dd4b9d51033c1'),
  ('public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)', 'e89b14b3cc486389828446775f0a7d92', '126a589f0cecf4c799b51ef718125f9b'),
  ('public.zella_platform_partner_set(uuid,uuid,text)', 'de56bfb81c7e6f539e3c28db8c2684fd', '7e280200a233711894167635282d05e6'),
  ('public.zella_platform_approvers(uuid)', '2ee94d48d54632aa6f7d64fef2c61c70', 'a5f391ab2dd5134195eb767f2b67db1b'),
  ('public.zella_access_request(uuid,text,uuid,text,text[],text)', '0399c5934496373a09f3c3557582c077', '3cfd9cf130318b9606f761c2d57d0d38'),
  ('public.zella_access_decide(uuid,uuid,boolean,text)', 'b3d7d677a5b5018dcf6e9399d29caade', '647a1a15d2b7421d94fa9c639e8ef8f5'),
  ('public.zella_access_cancel(uuid,uuid)', '0d9a183ff690938e2ef1fc8edc9208e5', '74ce107666ba34f46d59ddab9072bcb6'),
  ('public.zella_access_requests(uuid)', '0a96038ccb5755f10e31f805aa0a3adc', 'c612a0edf415f9551cb1ef266913ae7f');

-- every function checked before any is changed
do $$
declare k record; m text;
begin
  for k in select * from peo_known loop
    if to_regprocedure(k.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', k.sig; end if;
    m := md5(pg_get_functiondef(k.sig::regprocedure));
    if m <> k.before_md5 and m <> k.after_md5 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', k.sig; end if;
  end loop;
end $$;

-- replace one exact block of a function, found exactly once; skipped when the function is already this file's version
create or replace function pg_temp.peo_swap(p_sig text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure); k peo_known;
begin
  select * into k from peo_known where sig = p_sig;
  if k.sig is null then raise exception 'VERSION_MISMATCH: % is not listed', p_sig; end if;
  if md5(d) = k.after_md5 then return; end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  select 'zella_partner_equal_owner', p_sig, d, md5(d) where md5(d) = k.before_md5
  on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

-- 1. the shared checks
select pg_temp.peo_swap('public.zella_is_zella_owner()',
  $o$  select exists (select 1 from public.platform_admins where user_id = auth.uid() and is_active and role = 'zella_owner');$o$,
  $n$  select coalesce(public.zella_platform_is_approver(auth.uid()), false);   -- zella_partner_equal_owner: either owner (D-80)$n$);
select pg_temp.peo_swap('public.zella_admin_can(text)',
  $o$    when r = 'zella_owner' then true$o$,
  $n$    when r = 'zella_owner' or public.zella_platform_is_approver(auth.uid()) then true   -- zella_partner_equal_owner: either owner (D-80)$n$);
select pg_temp.peo_swap('public.zella_actor_can(uuid,text)',
  $o$    when r = 'zella_owner' then true$o$,
  $n$    when r = 'zella_owner' or public.zella_platform_is_approver(p_actor) then true   -- zella_partner_equal_owner: either owner (D-80)$n$);
select pg_temp.peo_swap('public.is_platform_admin()',
  $o$          AND pa.role IN ('zella_owner', 'super_admin')$o$,
  $n$          AND (pa.role IN ('zella_owner', 'super_admin') OR public.zella_platform_is_approver(pa.user_id))   -- zella_partner_equal_owner (D-80)$n$);

-- 2. checks written against the role
select pg_temp.peo_swap(s,
  $o$  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;$o$,
  $n$  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_partner_equal_owner: either owner */$n$)
  from unnest(array['public.zella_retention_policy_set(uuid,text,integer,text,text)', 'public.zella_retention_switch_set(uuid,boolean,text)',
                    'public.zella_legal_hold_release(uuid,uuid,text)', 'public.zella_recording_legal_set(uuid,boolean,text,text)']) s;
-- 3. purge runs: never the person who asked; either owner fills the owner's place
select pg_temp.peo_swap('public.zella_retention_run_approve(uuid,uuid,text)',
  $o$  if coalesce(p_actor = any (array_remove(array[r.owner_approved_by, r.second_approved_by], null)), false) then raise exception 'ALREADY_APPROVED'; end if;
  if public.zella_actor_role(p_actor) = 'zella_owner' and r.owner_approved_by is null then
    v_slot := 'owner';
    update public.retention_purge_runs set owner_approved_by = p_actor, owner_approved_at = now(), updated_at = now() where id = r.id returning * into r;
  elsif r.second_approved_by is null then
    v_slot := 'second';
    update public.retention_purge_runs set second_approved_by = p_actor, second_approved_at = now(), updated_at = now() where id = r.id returning * into r;
  else
    raise exception 'OWNER_REQUIRED';
  end if;
  if r.owner_approved_by is not null and r.second_approved_by is not null then
    update public.retention_purge_runs set status = 'approved', updated_at = now() where id = r.id returning * into r;
  end if;$o$,
  $n$  -- zella_partner_equal_owner (owner decision, 4 Dec 2026): one approval from a Zella Voice owner who didn't ask approves
  -- the run. The asker never approves (OWN_REQUEST); an admin who isn't an owner may ask but never approves (OWNER_REQUIRED).
  if r.requested_by = p_actor then raise exception 'OWN_REQUEST'; end if;
  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;
  v_slot := 'owner';
  if r.second_approved_by = p_actor then
    -- review 6194759454: someone who filled the second place under the earlier rule, an owner now; their old yes doesn't
    -- count by itself, so this approval is given afresh, now
    v_slot := 'second_afresh';
    update public.retention_purge_runs set second_approved_at = now(), updated_at = now() where id = r.id returning * into r;
  elsif r.owner_approved_by = p_actor then
    -- review 6194759454: this owner's yes, given under the earlier two-approver rule, is the one approval the run needs
    -- (an owner who didn't ask, checked again just now); confirming it approves the run. Nothing else is recorded again.
    v_slot := 'owner_confirmed';
  elsif r.owner_approved_by is null then
    update public.retention_purge_runs set owner_approved_by = p_actor, owner_approved_at = now(), updated_at = now() where id = r.id returning * into r;
  else   -- a run an owner half approved under the earlier two-approver rule: this owner's yes goes in the second place
    update public.retention_purge_runs set second_approved_by = p_actor, second_approved_at = now(), updated_at = now() where id = r.id returning * into r;
  end if;
  update public.retention_purge_runs set status = 'approved', updated_at = now() where id = r.id returning * into r;$n$);
select pg_temp.peo_swap(s,
  $o$public.zella_admin_role() is distinct from 'zella_owner'$o$,
  $n$not coalesce(public.zella_platform_is_approver(auth.uid()), false) /* zella_partner_equal_owner: either owner */$n$)
  from unnest(array['public.zella_admin_refund_decide(uuid,boolean,text)', 'public.zella_admin_refund_raise(uuid,bigint,text)']) s;
select pg_temp.peo_swap('public.zella_export_decide(uuid,uuid,boolean,text)',
  $o$  if not exists (select 1 from platform_admins where user_id = p_actor and is_active and role = 'zella_owner') then raise exception 'NOT_ALLOWED'; end if;$o$,
  $n$  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'NOT_ALLOWED'; end if;   /* zella_partner_equal_owner: either owner */$n$);
select pg_temp.peo_swap('public.zella_delete_draft_business(uuid,uuid,text,text)',
  $o$  if not exists (select 1 from platform_admins where user_id = p_actor and is_active and role in ('zella_owner', 'super_admin')) then$o$,
  $n$  if not exists (select 1 from platform_admins where user_id = p_actor and is_active and role in ('zella_owner', 'super_admin'))
     and not coalesce(public.zella_platform_is_approver(p_actor), false) then   /* zella_partner_equal_owner: either owner */$n$);
select pg_temp.peo_swap('public.zella_setup_voice_apply(uuid,text,uuid)',
  $o$  if v_role is null or not (v_role in ('zella_owner', 'super_admin')$o$,
  $n$  if v_role is null or not (v_role in ('zella_owner', 'super_admin') or coalesce(public.zella_platform_is_approver(p_actor), false) /* zella_partner_equal_owner */$n$);
select pg_temp.peo_swap('public.zella_claim_admin_alert_email(integer)',
  $o$       and (p.role = 'zella_owner' or (p.role = 'super_admin'$o$,
  $n$       and (p.role = 'zella_owner' or public.zella_platform_is_approver(p.user_id) /* zella_partner_equal_owner */ or (p.role = 'super_admin'$n$);

-- 5. keep an owner: both owners count
select pg_temp.peo_swap('public.zella_keep_an_owner_trg()',
  $o$  -- only when an active owner stops being one
  if not (old.role = 'zella_owner' and coalesce(old.is_active, false)) then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' and new.role = 'zella_owner' and coalesce(new.is_active, false) then return new; end if;
  -- lock every other active owner (waiting for a change in progress), then count those still active owners
  select count(*) into n from (
    select 1 from public.platform_admins
     where role = 'zella_owner' and coalesce(is_active, false) and user_id <> old.user_id
     for update) o;$o$,
  $n$  -- only when an active owner stops being one; an owner is the owner role or the partner (zella_partner_equal_owner)
  if not (coalesce(old.is_active, false) and (old.role = 'zella_owner' or exists (select 1 from public.platform_partner pp where pp.user_id = old.user_id))) then
    return coalesce(new, old);
  end if;
  if tg_op = 'UPDATE' and coalesce(new.is_active, false)
     and (new.role = 'zella_owner' or exists (select 1 from public.platform_partner pp where pp.user_id = new.user_id)) then return new; end if;
  -- lock every other active owner (waiting for a change in progress), then count those still active owners
  select count(*) into n from (
    select 1 from public.platform_admins pa
     where coalesce(pa.is_active, false) and pa.user_id <> old.user_id
       and (pa.role = 'zella_owner' or exists (select 1 from public.platform_partner pp where pp.user_id = pa.user_id))
     for update of pa) o;$n$);

-- 4. an owner stops being one only through a request one owner makes and the other confirms
select pg_temp.peo_swap('public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)',
  $o$  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;$o$,
  $n$  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_partner_equal_owner: either owner */$n$);
select pg_temp.peo_swap('public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)',
  $o$  if a.user_id is null and not v_active then raise exception 'NOT_FOUND'; end if;$o$,
  $n$  if a.user_id is null and not v_active then raise exception 'NOT_FOUND'; end if;
  -- zella_partner_equal_owner: deactivating or demoting an owner needs both owners (an owner_change request)
  if a.user_id is not null and coalesce(public.zella_platform_is_approver(a.user_id), false)
     and (not v_active or (a.role = 'zella_owner' and p_role <> 'zella_owner')) then raise exception 'OWNER_CHANGE_NEEDS_REQUEST'; end if;$n$);
select pg_temp.peo_swap('public.zella_platform_partner_set(uuid,uuid,text)',
  $o$  if public.zella_platform_approver_kind(p_actor) is distinct from 'owner' then raise exception 'OWNER_REQUIRED'; end if;$o$,
  $n$  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_partner_equal_owner: either owner */$n$);
select pg_temp.peo_swap('public.zella_platform_partner_set(uuid,uuid,text)',
  $o$  select * into cur from public.platform_partner;$o$,
  $n$  select * into cur from public.platform_partner;
  -- zella_partner_equal_owner: clearing or replacing a partner who is an owner needs both owners (an owner_change request)
  if cur.user_id is not null and p_user is distinct from cur.user_id and coalesce(public.zella_platform_is_approver(cur.user_id), false) then
    raise exception 'OWNER_CHANGE_NEEDS_REQUEST';
  end if;$n$);
select pg_temp.peo_swap('public.zella_platform_approvers(uuid)',
  $o$'can_set_partner', v_kind = 'owner',$o$,
  $n$'can_set_partner', v_kind is not null and not public.zella_platform_partner_named() /* zella_partner_equal_owner */,$n$);
select pg_temp.peo_swap('public.zella_access_request(uuid,text,uuid,text,text[],text)',
  $o$  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;$o$,
  $n$  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_partner_equal_owner: either owner */$n$);
select pg_temp.peo_swap('public.zella_access_request(uuid,text,uuid,text,text[],text)',
  $o$  elsif p_kind = 'role_permissions' then$o$,
  $n$  elsif p_kind = 'owner_change' then
    -- zella_partner_equal_owner: deactivate an owner, clear the partner, or give the owner role account another role.
    -- One owner asks (about the other or themselves); the other confirms (zella_access_decide).
    select * into t from public.platform_admins where user_id = p_target;
    if t.user_id is null or not coalesce(public.zella_platform_is_approver(t.user_id), false) then raise exception 'NOT_AN_OWNER'; end if;
    if p_role is null or p_role not in ('deactivate', 'clear_partner', 'super_admin', 'platform_operations', 'billing_admin', 'support_admin', 'security_admin', 'read_only_admin')
       or (p_role = 'clear_partner' and not exists (select 1 from public.platform_partner pp where pp.user_id = t.user_id))
       or (p_role not in ('deactivate', 'clear_partner') and t.role <> 'zella_owner') then
      raise exception 'INVALID_OWNER_CHANGE';
    end if;
    update public.platform_access_requests set status = 'expired'
     where kind = 'owner_change' and target_user = p_target and status = 'requested' and expires_at < now();
    if exists (select 1 from public.platform_access_requests where kind = 'owner_change' and target_user = p_target and status = 'requested') then
      raise exception 'REQUEST_OPEN';
    end if;
    insert into public.platform_access_requests (kind, target_user, target_role, reason, requested_by, before_value)
    values ('owner_change', p_target, p_role, v_reason, p_actor, jsonb_build_object('role', t.role, 'is_active', t.is_active,
            'partner', exists (select 1 from public.platform_partner pp where pp.user_id = t.user_id))) returning id into v_id;
    perform public.zella_actor_audit(p_actor, 'admin.access_requested', 'platform_access_request', v_id, null, jsonb_build_object('role', t.role),
      jsonb_build_object('kind', 'owner_change', 'target_user', p_target, 'change', p_role, 'reason', v_reason));
  elsif p_kind = 'role_permissions' then$n$);
select pg_temp.peo_swap('public.zella_access_decide(uuid,uuid,boolean,text)',
  $o$  if r.requested_by = p_actor or r.target_user = p_actor then raise exception 'OWN_REQUEST'; end if;$o$,
  $n$  -- zella_partner_equal_owner: the owner an owner_change is about may confirm it (with two owners, they are the other one)
  if r.requested_by = p_actor or (r.target_user = p_actor and r.kind <> 'owner_change') then raise exception 'OWN_REQUEST'; end if;$n$);
select pg_temp.peo_swap('public.zella_access_decide(uuid,uuid,boolean,text)',
  $o$  if r.kind = 'owner_role' then$o$,
  $n$  if r.kind = 'owner_change' then
    -- zella_partner_equal_owner: the turn every owner removal takes (zella_keep_an_owner_turn) before any row, then the owner
    perform pg_advisory_xact_lock(hashtext('zella_keep_an_owner'));
    -- review 6194759454: the confirming owner again, after the wait (a removal of them may have committed meanwhile)
    if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'APPROVER_REQUIRED'; end if;
    select * into t from public.platform_admins where user_id = r.target_user for update;
    if t.user_id is null or not coalesce(public.zella_platform_is_approver(t.user_id), false) then raise exception 'NOT_AN_OWNER'; end if;
    if r.target_role = 'deactivate' then
      update public.platform_admins set is_active = false where user_id = t.user_id;
    elsif r.target_role = 'clear_partner' then
      delete from public.platform_partner where user_id = t.user_id;
    else
      update public.platform_admins set role = r.target_role where user_id = t.user_id;
    end if;
    perform public.zella_actor_audit(p_actor, 'admin.owner_changed', 'platform_admin', t.user_id, null,
      jsonb_build_object('role', t.role, 'is_active', t.is_active, 'partner', r.before_value -> 'partner'),
      jsonb_build_object('change', r.target_role, 'request', r.id, 'requested_by', r.requested_by, 'reason', v_reason));
  elsif r.kind = 'owner_role' then$n$);
select pg_temp.peo_swap('public.zella_access_cancel(uuid,uuid)',
  $o$public.zella_actor_role(p_actor) is distinct from 'zella_owner'$o$,
  $n$not coalesce(public.zella_platform_is_approver(p_actor), false) /* zella_partner_equal_owner: either owner */$n$);
select pg_temp.peo_swap('public.zella_access_requests(uuid)',
  $o$r.requested_by <> p_actor and r.target_user is distinct from p_actor)$o$,
  $n$r.requested_by <> p_actor and (r.kind = 'owner_change' or r.target_user is distinct from p_actor))$n$);

-- 4. owner_change requests in the table (expand only: the earlier kinds and shapes are unchanged)
alter table public.platform_access_requests drop constraint if exists platform_access_requests_kind_check;
alter table public.platform_access_requests add constraint platform_access_requests_kind_check check (kind in ('owner_role', 'role_permissions', 'owner_change'));
alter table public.platform_access_requests drop constraint if exists platform_access_requests_shape;
alter table public.platform_access_requests add constraint platform_access_requests_shape check (
  (kind = 'owner_role' and target_user is not null and target_role is null and permissions is null)
  or (kind = 'role_permissions' and target_user is null and target_role is not null and permissions is not null)
  or (kind = 'owner_change' and target_user is not null and target_role is not null and permissions is null));

-- 4. a direct write by an API role (an edge function with the server key, or a signed in person) never removes an owner
-- not security definer: current_user must be the caller's role (as in zella_admin_access_guard)
create or replace function public.zella_owner_change_guard()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user not in ('service_role', 'authenticated', 'anon', 'authenticator') then return coalesce(new, old); end if;
  if not (coalesce(old.is_active, false) and (old.role = 'zella_owner' or exists (select 1 from public.platform_partner pp where pp.user_id = old.user_id))) then
    return coalesce(new, old);
  end if;
  if tg_op = 'DELETE' or not coalesce(new.is_active, false) or (old.role = 'zella_owner' and new.role is distinct from 'zella_owner') then
    raise exception 'OWNER_CHANGE_NEEDS_REQUEST: removing or demoting a Zella Voice owner needs both owners (an owner_change request)';
  end if;
  return new;
end $$;
revoke all on function public.zella_owner_change_guard() from public, anon, authenticated;
drop trigger if exists zella_owner_change_guard on public.platform_admins;
create trigger zella_owner_change_guard before update or delete on public.platform_admins
  for each row execute function public.zella_owner_change_guard();

-- 5. clearing the partner when no other owner is left is refused (LAST_OWNER), in the same turn as the admin rows
create or replace function public.zella_keep_an_owner_partner_trg()
returns trigger language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if tg_op = 'UPDATE' and new.user_id = old.user_id then return new; end if;
  if not exists (select 1 from public.platform_admins pa where pa.user_id = old.user_id and coalesce(pa.is_active, false)) then return coalesce(new, old); end if;
  select count(*) into n from (
    select 1 from public.platform_admins pa
     where coalesce(pa.is_active, false) and pa.user_id <> old.user_id
       and (pa.role = 'zella_owner' or (tg_op = 'UPDATE' and pa.user_id = new.user_id))
     for update of pa) o;
  if n = 0 then raise exception 'LAST_OWNER' using hint = 'Zella Voice must keep at least one active owner'; end if;
  return coalesce(new, old);
end $$;
revoke all on function public.zella_keep_an_owner_partner_trg() from public, anon, authenticated;
drop trigger if exists zella_keep_an_owner_partner on public.platform_partner;
create trigger zella_keep_an_owner_partner before update or delete on public.platform_partner
  for each row execute function public.zella_keep_an_owner_partner_trg();
drop trigger if exists zella_keep_an_owner_partner_turn on public.platform_partner;
create trigger zella_keep_an_owner_partner_turn before update or delete on public.platform_partner
  for each statement execute function public.zella_keep_an_owner_turn_trg();

-- every function is now this file's version
do $$
declare k record;
begin
  for k in select * from peo_known loop
    if md5(pg_get_functiondef(k.sig::regprocedure)) <> k.after_md5 then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (%)', k.sig, md5(pg_get_functiondef(k.sig::regprocedure));
    end if;
  end loop;
end $$;

commit;
