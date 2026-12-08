-- Rollback of sql/zella_platform_approvers.sql: puts the six replaced functions back exactly as
-- sql/zella_admin_access_safety.sql and sql/zella_live_switches.sql wrote them (from zella_function_archive) and removes
-- the new functions. platform_partner, live_switch_approvals and live_switch_stop_asks are kept with every row (a
-- rollback never deletes data; they stay server only, and applying the file again uses them).
-- Refuses (ROLLBACK_DRIFT) while a request to switch on is waiting (the old rule would let one approver apply what
-- now needs the owner and the partner), while an ask to stop is open (nobody would see it), or if any function differs
-- from that file's version. No switch changes. The audit trail stays in audit_logs. Safe to run twice.
-- It undoes a security rule, so it runs only with a Zella Voice owner's approval of this rollback (owner decision D-119,
-- sql/zella_rollback_approvals.sql: owner-provision-business rollback_approve, valid 24 hours, used once, audited as
-- platform.rollback_approved and platform.rollback_run; replaces CodeRabbit PR #242); otherwise ROLLBACK_NOT_APPROVED and
-- nothing changes. The approval is taken after the checks above, whenever any of this rollback's work is left (one of
-- the file's functions, a replaced function not back to the original, or one of its two triggers), so a partial install
-- needs it too, and with nothing left to undo it needs none, so running it again is still safe. The approval check is
-- used only as sql/zella_rollback_approvals.sql made it (md5 of zella_rollback_approval_use and zella_rollback_owner;
-- ROLLBACK_DRIFT otherwise). While the approval is checked, platform_admins and platform_partner are locked (share mode),
-- so an approver who loses the owner or partner place mid run is seen and the rollback refuses. Read committed only
-- (ISOLATION_REQUIRED), under the zella_schema_change lock.
begin;
do $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed (it is %)', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- platform_settings carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record; d text; v_busy boolean; v_work boolean;
  mine constant jsonb := '{
    "public.zella_platform_approver_kind(uuid)": "c6974862cbbea48883ffd19e390c2304",
    "public.zella_platform_is_approver(uuid)": "dc23571b0009c5e5fd7d2ab807370c5b",
    "public.zella_platform_partner_set(uuid,uuid,text)": "de56bfb81c7e6f539e3c28db8c2684fd",
    "public.zella_platform_approvers(uuid)": "2ee94d48d54632aa6f7d64fef2c61c70",
    "public.zella_live_switch_ask_stop(uuid,text,uuid,text)": "914507697240b38311ce36d79dff7266",
    "public.zella_live_switch_stop_dismiss(uuid,uuid,text)": "ffe524c7e10b9f19f59927a08f210794",
    "public.zella_platform_vote_counts(uuid,text,timestamp with time zone)": "65c4fcf103a5cae18c54e2677ba7ef8b",
    "public.zella_platform_partner_named()": "e3d543349a930db930050a6a8371efcb",
    "public.zella_platform_partner_guard()": "e3191875f67a5478244efdfe9dba6275",
    "public.zella_live_switch_direct_off_trg()": "c8a5829b5f66981c3ba005fba890ce64"
  }';
  replaced constant jsonb := '{
    "public.zella_actor_is_approver(uuid)": ["f255e089602bf18745a4d0a2a5deae90", "4a4e3b6de0051cdc1086a097e8162cc2"],
    "public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)": ["97ecd4a86bba3e36992d08098f7d8e04", "e89b14b3cc486389828446775f0a7d92"],
    "public.zella_live_switch_off(uuid,text,uuid,text,text)": ["8244d5d1f3edeb9d5d134761da49ae44", "9b4b56a56de1ded957a81eeaba0dea90"],
    "public.zella_live_switch_request_on(uuid,text,uuid,text)": ["8ade1352b4f6aa5de1577458acc2d44a", "b824d2db878752c0b21849b62680cb49"],
    "public.zella_live_switch_decide(uuid,uuid,boolean,text,text)": ["7460bd96b11a0954306e0df84f77d388", "1625bccb0750bff3bb843a8c94b9d714"],
    "public.zella_live_switches(uuid)": ["3c816a7b46f8f6ded74516cff2f16c92", "c9ffe0b83917c6a3e375c6be5f4cad94"]
  }';
begin
  -- the asks lock before the requests lock, the order a switch off takes them, so the two never deadlock (review 6182355085)
  if to_regclass('public.live_switch_stop_asks') is not null then
    -- the lock asking to stop takes before it reads anything: an ask in flight finishes first (and is seen here), and one
    -- that waits for this rollback finds the file gone and is refused (NOT_INSTALLED)
    execute 'lock table public.live_switch_stop_asks in share row exclusive mode';
    execute 'select exists (select 1 from public.live_switch_stop_asks where status = ''open'')' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: an ask to switch off is open; the owner or the partner switches off or dismisses it first'; end if;
  end if;
  if to_regclass('public.live_switch_requests') is not null then
    execute 'lock table public.live_switch_requests in share row exclusive mode';
    execute 'select exists (select 1 from public.live_switch_requests where status = ''requested'' and expires_at >= now())' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a request to switch on is waiting; decide or cancel it first'; end if;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_platform_approvers.sql', f.sig;
    end if;
  end loop;
  -- owner decision D-119: a Zella Voice owner approved this rollback (used here, once, and audited) whenever any of
  -- its work is left: one of this file's functions, a replaced function not yet back to the original, or one of its
  -- two triggers (never one sentinel function, so a partial install needs the approval too, CodeAnt PR #491). Any
  -- refusal below rolls back its use too (one transaction).
  v_work := exists (select 1 from jsonb_object_keys(mine) k where to_regprocedure(k) is not null)
    or exists (select 1 from jsonb_each(replaced) r where to_regprocedure(r.key) is not null
                 and md5(pg_get_functiondef(to_regprocedure(r.key))) <> r.value ->> 0)
    or exists (select 1 from pg_trigger where not tgisinternal
                 and ((tgname = 'zella_platform_partner_guard' and tgrelid = 'public.platform_admins'::regclass)
                   or (tgname = 'zella_live_switch_direct_off' and tgrelid = 'public.platform_settings'::regclass)));
  if v_work then
    if to_regprocedure('public.zella_rollback_approval_use(text)') is null then
      raise exception 'ROLLBACK_NOT_APPROVED: apply sql/zella_rollback_approvals.sql, then a Zella Voice owner approves this rollback (owner decision D-119). Nothing was changed.';
    end if;
    -- the approval check must be sql/zella_rollback_approvals.sql's own: a replaced function of the same name never
    -- lets this rollback run
    if md5(pg_get_functiondef('public.zella_rollback_approval_use(text)'::regprocedure)) <> 'b28d1dba915e99f66593172dee551935'
       or to_regprocedure('public.zella_rollback_owner(uuid)') is null
       or md5(pg_get_functiondef('public.zella_rollback_owner(uuid)'::regprocedure)) <> '1f8da0f78f63a610dfcf2f8bf419c681' then
      raise exception 'ROLLBACK_DRIFT: the approval check is not sql/zella_rollback_approvals.sql''s version. Nothing was changed.';
    end if;
    -- who is an owner or the partner can't change until this rollback ends: a change in flight finishes first and is
    -- seen by the approval check, so an approver who just lost the role never lets it run (CodeAnt, PR #491)
    lock table public.platform_admins in share mode;
    if to_regclass('public.platform_partner') is not null then execute 'lock table public.platform_partner in share mode'; end if;
    perform public.zella_rollback_approval_use('zella_platform_approvers');
  end if;
  for f in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(replaced) loop
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.before then continue; end if;   -- already the original
    if md5(d) <> f.after then raise exception 'ROLLBACK_DRIFT: % has changed since zella_platform_approvers.sql', f.sig; end if;
    select a.definition into d from public.zella_function_archive a where a.migration = 'zella_platform_approvers' and a.signature = f.sig;
    if d is null or md5(d) <> f.before then raise exception 'ROLLBACK_DRIFT: no archived definition of %', f.sig; end if;
    execute d;
  end loop;
end $$;

drop trigger if exists zella_platform_partner_guard on public.platform_admins;
drop trigger if exists zella_live_switch_direct_off on public.platform_settings;
drop function if exists public.zella_live_switch_direct_off_trg();
drop function if exists public.zella_platform_partner_guard();
drop function if exists public.zella_live_switch_stop_dismiss(uuid, uuid, text);
drop function if exists public.zella_live_switch_ask_stop(uuid, text, uuid, text);
drop function if exists public.zella_platform_approvers(uuid);
drop function if exists public.zella_platform_partner_named();
drop function if exists public.zella_platform_vote_counts(uuid, text, timestamptz);
drop function if exists public.zella_platform_partner_set(uuid, uuid, text);
drop function if exists public.zella_platform_is_approver(uuid);
drop function if exists public.zella_platform_approver_kind(uuid);
delete from public.zella_function_archive where migration = 'zella_platform_approvers';

commit;
