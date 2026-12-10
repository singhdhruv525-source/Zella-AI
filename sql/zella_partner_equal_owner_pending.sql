-- Zella Voice: two owners with exactly the same platform rights, for the functions that live in files not applied to
-- production yet (owner decision D-80, 4 Dec 2026; the second half of sql/zella_partner_equal_owner.sql, rules ARC-7,
-- SEC-9, DEC-1). Each check written against the zella_owner role asks the one rule instead,
-- zella_platform_is_approver(user): the owner role or the active partner.
--   sql/zella_ai_model_gate.sql: zella_ai_model_choice_add, zella_ai_model_decide (still never the requester:
--     OWN_REQUEST), zella_ai_model_cancel, zella_ai_model_overview (owner).
--   sql/zella_plan_discount_rule.sql: zella_can_approve (either owner approves, or an admin granted approvals.decide),
--     zella_admin_approver_status ('via' owner for both), zella_admin_approver_grant (never granted to an owner), and the
--     daily setup discount limit (zella_plan_discount_limit_trg), which never counts an owner's saves.
--   sql/zella_offers_owner_only.sql: zella_offer_transition. Someone who submitted an offer can't approve it while
--     another owner exists: the other owner now counts the partner too (nobody approves their own request, D-80).
--   sql/zella_business_staff_notes.sql: zella_admin_business_notes (sees every note), zella_admin_business_note_remove.
--   sql/zella_setup_saves.sql: zella_setup_save_authorize. sql/zella_business_email.sql: zella_business_email_actor_can.
--   sql/zella_business_email_mailbox_link.sql: zella_business_email_platform_admin.
--   sql/zella_billing_tab_reads.sql: zella_billing_actor_role says "Zella Voice owner" for either owner.
-- A function whose file isn't applied yet is skipped with a notice (it doesn't exist, or it still is production's
-- version): run this file again after applying that file (docs/admin/DEPLOY_ORDER.md, "Two owners"). Otherwise each
-- function must be its file's version (md5 below, read on the isolated copy) or this file's, or VERSION_MISMATCH and
-- nothing changes. Each original is archived first. Safe to run twice.
-- Needs sql/zella_partner_equal_owner.sql. Verify: tests/partner_equal_owner/pending.sh.
-- Rollback: sql/rollback/zella_partner_equal_owner_pending_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
begin
  if to_regprocedure('public.zella_owner_change_guard()') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_partner_equal_owner.sql first';
  end if;
end $$;

-- signature, its file, the version this file changes, this file's version, and the version that means "its file isn't
-- applied yet" (production's, for a function production already has)
create temporary table peo_pending (sig text primary key, file text not null, before_md5 text not null, after_md5 text not null, unapplied_md5 text) on commit drop;
insert into peo_pending values
  ('public.zella_ai_model_choice_add(uuid,text,text,text)', 'zella_ai_model_gate', 'dbcb8f4231e766cc61336068a8565e76', 'bcfa1e41126d454c10e9565ac665a6db', null),
  ('public.zella_ai_model_decide(uuid,uuid,boolean,text)', 'zella_ai_model_gate', 'a9e5296218c65e32741ea9c76684b4fb', 'c1274e6b6eaed07ebaec08eaf0370bba', null),
  ('public.zella_ai_model_cancel(uuid,uuid)', 'zella_ai_model_gate', 'dcb9fd71e2cd6824574ed012f04085ba', '25ec59f36872573483d1f8cb9fa7c737', null),
  ('public.zella_ai_model_overview(uuid)', 'zella_ai_model_gate', 'f98fd30b664c327880e96277a88ebede', 'd3710986167c8829360d63c7900d9b20', null),
  ('public.zella_can_approve(uuid)', 'zella_plan_discount_rule', '3100aaba49e53f520bec13460dae0038', '75e89b6814242c23a8c191c5b638c94b', null),
  ('public.zella_admin_approver_status()', 'zella_plan_discount_rule', '63a3cce3db9894dd47457fe22d404161', '5d93dd7ef29cd6d702522aacb2294b65', null),
  ('public.zella_admin_approver_grant(uuid,boolean,text)', 'zella_plan_discount_rule', 'b388af9addbfcfeac09137db07120c0a', '622c426a8085ab41848057415fbfe279', null),
  ('public.zella_plan_discount_limit_trg()', 'zella_plan_discount_rule', '8e4cc091469896d4ac3a33b85019d1fe', '87c90ef58bf438b07faeb9217ffcf2b7', null),
  ('public.zella_offer_transition(uuid,text,text)', 'zella_offers_owner_only', '676bf09845fae5af1155a2abf6af79e8', 'a42823a82c616cf0bec3cc7b544c35ac', '87e36efff07d6b1d5118f77034bfc46a'),
  ('public.zella_admin_business_notes(uuid,integer)', 'zella_business_staff_notes', '9c5db2728fdc0f378e82f02fc5395348', 'c244bb4dd2e8755d539bafe2fd618ef7', null),
  ('public.zella_admin_business_note_remove(uuid,text)', 'zella_business_staff_notes', '731b9ef313f6a721f678b9052b65a464', '5a2911608fc1405ea02cd42b5fe12ccc', null),
  ('public.zella_setup_save_authorize(uuid)', 'zella_setup_saves', '98adef2a844c88a9d3b294312d7f7955', 'b2d51cd6db1ad6435647bb7d895ec67d', null),
  ('public.zella_business_email_actor_can(uuid,uuid)', 'zella_business_email', '68a21ec08372af683c9048189406b871', '9acefdcb30676aea856145d94d15ead7', null),
  ('public.zella_business_email_platform_admin(uuid,uuid)', 'zella_business_email_mailbox_link', '6ae555b8484689dcd6ba4558fdbabc22', '4b5e6cbc8b9fe9b57c4a76098121b2a9', null),
  ('public.zella_billing_actor_role(uuid,uuid)', 'zella_billing_tab_reads', '36204062b31908aa0d102b6c41ecdb18', 'ce68198717b1b954fc1d44e02ac9e897', null);

-- which functions are here, and every one checked before any is changed
create temporary table peo_todo (sig text primary key) on commit drop;
do $$
declare k record; m text;
begin
  for k in select * from peo_pending order by file, sig loop
    m := case when to_regprocedure(k.sig) is null then null else md5(pg_get_functiondef(k.sig::regprocedure)) end;
    if m is null or m = k.unapplied_md5 then
      raise notice 'skipped %: sql/%.sql is not applied yet; run this file again after it', k.sig, k.file;
    elsif m = k.after_md5 then
      null;
    elsif m = k.before_md5 then
      insert into peo_todo values (k.sig);
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', k.sig;
    end if;
  end loop;
end $$;

-- replace one exact block of a function found exactly once, only for a function that is here and not changed yet
create or replace function pg_temp.peo_swap(p_sig text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text; k peo_pending;
begin
  if not exists (select 1 from peo_todo where sig = p_sig) then return; end if;
  d := pg_get_functiondef(p_sig::regprocedure);
  select * into k from peo_pending where sig = p_sig;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  select 'zella_partner_equal_owner_pending', p_sig, d, md5(d) where md5(d) = k.before_md5
  on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

-- sql/zella_ai_model_gate.sql
select pg_temp.peo_swap(s,
  $o$  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;$o$,
  $n$  if not coalesce(public.zella_platform_is_approver(p_actor), false) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_partner_equal_owner: either owner */$n$)
  from unnest(array['public.zella_ai_model_choice_add(uuid,text,text,text)', 'public.zella_ai_model_decide(uuid,uuid,boolean,text)']) s;
select pg_temp.peo_swap('public.zella_ai_model_cancel(uuid,uuid)',
  $o$public.zella_actor_role(p_actor) is distinct from 'zella_owner'$o$,
  $n$not coalesce(public.zella_platform_is_approver(p_actor), false) /* zella_partner_equal_owner: either owner */$n$);
select pg_temp.peo_swap('public.zella_ai_model_overview(uuid)',
  $o$declare v_owner boolean := public.zella_actor_role(p_actor) = 'zella_owner';$o$,
  $n$declare v_owner boolean := public.zella_platform_is_approver(p_actor);   -- zella_partner_equal_owner: either owner$n$);

-- sql/zella_plan_discount_rule.sql
select pg_temp.peo_swap('public.zella_can_approve(uuid)',
  $o$    and (pa.role = 'zella_owner' or exists$o$,
  $n$    and (pa.role = 'zella_owner' or public.zella_platform_is_approver(pa.user_id) /* zella_partner_equal_owner */ or exists$n$);
select pg_temp.peo_swap('public.zella_admin_approver_status()',
  $o$when pa.role = 'zella_owner' then 'owner'$o$,
  $n$when pa.role = 'zella_owner' or public.zella_platform_is_approver(pa.user_id) /* zella_partner_equal_owner */ then 'owner'$n$);
select pg_temp.peo_swap('public.zella_admin_approver_grant(uuid,boolean,text)',
  $o$where user_id = p_user_id and is_active and role <> 'zella_owner') then raise exception 'NOT_FOUND'; end if;$o$,
  $n$where user_id = p_user_id and is_active and role <> 'zella_owner')
     or coalesce(public.zella_platform_is_approver(p_user_id), false) /* zella_partner_equal_owner: an owner already approves */ then raise exception 'NOT_FOUND'; end if;$n$);
select pg_temp.peo_swap('public.zella_plan_discount_limit_trg()',
  $o$pa.user_id = new.entered_by and pa.is_active and pa.role = 'zella_owner') then$o$,
  $n$pa.user_id = new.entered_by and pa.is_active and pa.role = 'zella_owner')
     and not coalesce(public.zella_platform_is_approver(new.entered_by), false) /* zella_partner_equal_owner: never an owner's saves */ then$n$);

-- sql/zella_offers_owner_only.sql
select pg_temp.peo_swap('public.zella_offer_transition(uuid,text,text)',
  $o$    select exists (select 1 from public.platform_admins where is_active and role = 'zella_owner' and user_id <> auth.uid()) into v_other_owner;$o$,
  $n$    -- zella_partner_equal_owner: the other owner is the owner role or the partner (D-80: nobody approves their own request)
    select exists (select 1 from public.platform_admins pa where pa.is_active and pa.user_id <> auth.uid()
                    and (pa.role = 'zella_owner' or public.zella_platform_is_approver(pa.user_id))) into v_other_owner;$n$);

-- sql/zella_business_staff_notes.sql
select pg_temp.peo_swap('public.zella_admin_business_notes(uuid,integer)',
  $o$  v_all boolean := public.zella_admin_role() in ('zella_owner', 'super_admin');$o$,
  $n$  v_all boolean := public.zella_admin_role() in ('zella_owner', 'super_admin') or coalesce(public.zella_platform_is_approver(auth.uid()), false);   -- zella_partner_equal_owner$n$);
select pg_temp.peo_swap('public.zella_admin_business_note_remove(uuid,text)',
  $o$public.zella_admin_role() not in ('zella_owner', 'super_admin') then$o$,
  $n$public.zella_admin_role() not in ('zella_owner', 'super_admin')
     and not coalesce(public.zella_platform_is_approver(v_me), false) /* zella_partner_equal_owner */ then$n$);

-- sql/zella_setup_saves.sql, sql/zella_business_email.sql, sql/zella_business_email_mailbox_link.sql
select pg_temp.peo_swap('public.zella_setup_save_authorize(uuid)',
  $o$     or not (v_role in ('zella_owner', 'super_admin')$o$,
  $n$     or not (v_role in ('zella_owner', 'super_admin') or coalesce(public.zella_platform_is_approver(p_actor), false) /* zella_partner_equal_owner */$n$);
select pg_temp.peo_swap('public.zella_business_email_actor_can(uuid,uuid)',
  $o$                  and (pa.role in ('zella_owner', 'super_admin')$o$,
  $n$                  and (pa.role in ('zella_owner', 'super_admin') or public.zella_platform_is_approver(pa.user_id) /* zella_partner_equal_owner */$n$);
select pg_temp.peo_swap('public.zella_business_email_platform_admin(uuid,uuid)',
  $o$                    and (pa.role in ('zella_owner', 'super_admin')$o$,
  $n$                    and (pa.role in ('zella_owner', 'super_admin') or public.zella_platform_is_approver(pa.user_id) /* zella_partner_equal_owner */$n$);

-- sql/zella_billing_tab_reads.sql: one name for both owners on the billing timeline
select pg_temp.peo_swap('public.zella_billing_actor_role(uuid,uuid)',
  $o$    when public.zella_platform_approver_kind(p_user) = 'partner' then 'Partner'
    when public.zella_platform_approver_kind(p_user) = 'owner' then 'Owner of Zella Voice'$o$,
  $n$    when public.zella_platform_is_approver(p_user) then 'Zella Voice owner'   -- zella_partner_equal_owner: either owner$n$);

-- every function that is here is now this file's version
do $$
declare k record;
begin
  for k in select p.* from peo_pending p join peo_todo t using (sig) loop
    if md5(pg_get_functiondef(k.sig::regprocedure)) <> k.after_md5 then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (%)', k.sig, md5(pg_get_functiondef(k.sig::regprocedure));
    end if;
  end loop;
end $$;

commit;
